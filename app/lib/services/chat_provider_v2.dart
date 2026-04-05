import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/message.dart';
import 'native_model_service.dart';
import 'supabase_sync.dart';

enum AppState { loading, ready, thinking, training, error }

class ChatProvider extends ChangeNotifier {
  final NativeModelService _model;
  final SupabaseSync        _sync;

  ChatProvider(this._model, this._sync);

  final List<Message> messages = [];
  AppState state     = AppState.loading;
  String   errorMsg  = '';
  String   modelVer  = '...';
  String   _userId   = '';

  // ── 初始化（加载 native 模型）──────────────────────────────
  Future<void> init() async {
    state = AppState.loading;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      if (!prefs.containsKey('user_id')) {
        await prefs.setString('user_id', const Uuid().v4());
      }
      _userId = prefs.getString('user_id')!;

      // 先尝试从 Supabase 拉最新 lm_head
      await _trySyncFromCloud();

      await _model.initialize();
      final ver = await _sync.getLatestVersion();
      modelVer = ver?['version_tag'] ?? 'local';
      state    = AppState.ready;
    } catch (e) {
      state    = AppState.error;
      errorMsg = '模型加载失败: $e';
    }
    notifyListeners();
  }

  // ── 发消息 ───────────────────────────────────────────────
  Future<void> send(String text) async {
    if (text.trim().isEmpty) return;
    messages.add(Message(sender: Sender.user, text: text.trim()));
    state = AppState.thinking;
    notifyListeners();

    try {
      // native 推理（同步，在 isolate 里跑避免卡 UI）
      final reply = await compute(_runGenerate, _GenArgs(
        service: _model,
        input: text.trim(),
      ));
      messages.add(Message(sender: Sender.ai, text: reply));
      state = AppState.ready;
    } catch (e) {
      state    = AppState.error;
      errorMsg = e.toString();
    }
    notifyListeners();
  }

  // ── 训练（用户纠正 AI 回答）──────────────────────────────
  Future<void> trainWithCorrection({
    required Message aiMsg,
    required String  correctedText,
  }) async {
    final idx = messages.indexOf(aiMsg);
    if (idx <= 0) return;

    String? userInput;
    for (int i = idx - 1; i >= 0; i--) {
      if (messages[i].isUser) { userInput = messages[i].text; break; }
    }
    if (userInput == null) return;

    state = AppState.training;
    notifyListeners();

    try {
      final loss = await compute(_runTrain, _TrainArgs(
        service: _model,
        userInput: userInput,
        corrected: correctedText,
      ));

      aiMsg.text = correctedText;
      aiMsg.loss = loss;

      // 后台上传 delta + 样本
      _uploadContribution(userInput, correctedText);

      state = AppState.ready;
    } catch (e) {
      state    = AppState.error;
      errorMsg = e.toString();
    }
    notifyListeners();
  }

  // ── 云端同步 ─────────────────────────────────────────────
  Future<String> syncFromCloud() async {
    try {
      await _trySyncFromCloud();
      final ver = await _sync.getLatestVersion();
      modelVer = ver?['version_tag'] ?? modelVer;
      notifyListeners();
      return '✅ 已同步最新版本: $modelVer';
    } catch (e) {
      return '❌ 同步失败: $e';
    }
  }

  Future<void> _trySyncFromCloud() async {
    final ver = await _sync.getLatestVersion();
    if (ver == null) return;
    final bytes = await _sync.downloadLmHead(ver['storage_path'] as String);
    if (bytes == null || bytes.isEmpty) return;
    _model.applyDelta(bytes, weight: 1.0); // 直接替换（整个 lm_head）
  }

  Future<void> _uploadContribution(String input, String corrected) async {
    try {
      final delta = _model.getDeltaBytes();
      if (delta.isNotEmpty) {
        await _sync.uploadDelta(
          userId: _userId,
          deltaBytes: delta,
          baseVersion: modelVer,
        );
      }
      await _sync.saveSample(
        userId: _userId,
        inputText: input,
        correctedOutput: corrected,
        baseVersion: modelVer,
      );
    } catch (_) {}
  }

  void clearError() {
    state    = AppState.ready;
    errorMsg = '';
    notifyListeners();
  }
}

// ── compute isolate helpers ──────────────────────────────────
class _GenArgs {
  final NativeModelService service;
  final String input;
  _GenArgs({required this.service, required this.input});
}

String _runGenerate(_GenArgs args) => args.service.generate(args.input);

class _TrainArgs {
  final NativeModelService service;
  final String userInput;
  final String corrected;
  _TrainArgs({required this.service, required this.userInput, required this.corrected});
}

double _runTrain(_TrainArgs args) =>
    args.service.train(args.userInput, args.corrected);
