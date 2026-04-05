import 'package:flutter/foundation.dart';
import '../models/message.dart';
import '../services/api_service.dart';

enum AppState { idle, loading, error }

class ChatProvider extends ChangeNotifier {
  final ApiService _api;

  ChatProvider(this._api);

  final List<Message> messages = [];
  AppState state = AppState.idle;
  String errorMsg = '';
  String modelVersion = '...';
  bool serverReady = false;

  // ── 初始化 ──────────────────────────────────
  Future<void> init() async {
    try {
      final status = await _api.status();
      serverReady = status['loaded'] as bool;
      modelVersion = status['version'] as String;
      notifyListeners();
    } catch (_) {
      serverReady = false;
      notifyListeners();
    }
  }

  // ── 发送消息 ─────────────────────────────────
  Future<void> send(String text) async {
    if (text.trim().isEmpty) return;

    final userMsg = Message(sender: Sender.user, text: text.trim());
    messages.add(userMsg);
    state = AppState.loading;
    notifyListeners();

    try {
      final reply = await _api.chat(text.trim());
      messages.add(Message(sender: Sender.ai, text: reply));
      state = AppState.idle;
    } catch (e) {
      state = AppState.error;
      errorMsg = e.toString();
    }
    notifyListeners();
  }

  // ── 训练（用户编辑AI回答后触发）──────────────
  Future<void> trainWithCorrection({
    required Message aiMsg,
    required String correctedText,
  }) async {
    // 找到对应的用户问题
    final idx = messages.indexOf(aiMsg);
    if (idx <= 0) return;

    // 找上一条用户消息
    String? userInput;
    for (int i = idx - 1; i >= 0; i--) {
      if (messages[i].isUser) {
        userInput = messages[i].text;
        break;
      }
    }
    if (userInput == null) return;

    state = AppState.loading;
    notifyListeners();

    try {
      final result = await _api.train(
        userInput: userInput,
        correctedOutput: correctedText,
      );

      // 更新气泡显示修正后的文字
      aiMsg.text = correctedText;
      aiMsg.loss = (result['loss'] as num?)?.toDouble();

      state = AppState.idle;
    } catch (e) {
      state = AppState.error;
      errorMsg = e.toString();
    }
    notifyListeners();
  }

  // ── 同步云端模型 ─────────────────────────────
  Future<String> syncCloud() async {
    try {
      final res = await _api.syncFromCloud();
      modelVersion = res['version'] ?? modelVersion;
      notifyListeners();
      return res['message'] ?? '完成';
    } catch (e) {
      return '同步失败: $e';
    }
  }

  void clearError() {
    state = AppState.idle;
    errorMsg = '';
    notifyListeners();
  }
}
