import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

// ── C 函数签名 ───────────────────────────────────────────────
typedef _LoadNative = Int32 Function(
    Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _LoadDart = int Function(
    Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);

typedef _IsLoadedNative = Int32 Function();
typedef _IsLoadedDart   = int Function();

typedef _GenerateNative = Pointer<Utf8> Function(
    Pointer<Utf8>, Int32, Float, Float);
typedef _GenerateDart = Pointer<Utf8> Function(
    Pointer<Utf8>, int, double, double);

typedef _FreeStringNative = Void Function(Pointer<Utf8>);
typedef _FreeStringDart   = void Function(Pointer<Utf8>);

typedef _TrainNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Float);
typedef _TrainDart   = int Function(Pointer<Utf8>, Pointer<Utf8>, double);

typedef _GetDeltaNative = Int32 Function(Pointer<Uint8>, Int32);
typedef _GetDeltaDart   = int Function(Pointer<Uint8>, int);

typedef _ApplyDeltaNative = Int32 Function(Pointer<Uint8>, Int32, Float);
typedef _ApplyDeltaDart   = int Function(Pointer<Uint8>, int, double);

typedef _SaveLmHeadNative = Int32 Function(Pointer<Utf8>);
typedef _SaveLmHeadDart   = int Function(Pointer<Utf8>);


class NativeModelService {
  late DynamicLibrary _lib;
  late _LoadDart       _load;
  late _IsLoadedDart   _isLoaded;
  late _GenerateDart   _generate;
  late _FreeStringDart _freeString;
  late _TrainDart      _train;
  late _GetDeltaDart   _getDelta;
  late _ApplyDeltaDart _applyDelta;
  late _SaveLmHeadDart _saveLmHead;

  bool _ready = false;
  String _modelDir = '';

  // ── 加载 native 库 ──────────────────────────────────────────
  Future<void> initialize() async {
    _lib = _openLib();

    _load       = _lib.lookupFunction<_LoadNative,      _LoadDart>      ('yincao_load');
    _isLoaded   = _lib.lookupFunction<_IsLoadedNative,  _IsLoadedDart>  ('yincao_is_loaded');
    _generate   = _lib.lookupFunction<_GenerateNative,  _GenerateDart>  ('yincao_generate');
    _freeString = _lib.lookupFunction<_FreeStringNative,_FreeStringDart>('yincao_free_string');
    _train      = _lib.lookupFunction<_TrainNative,     _TrainDart>     ('yincao_train');
    _getDelta   = _lib.lookupFunction<_GetDeltaNative,  _GetDeltaDart>  ('yincao_get_delta');
    _applyDelta = _lib.lookupFunction<_ApplyDeltaNative,_ApplyDeltaDart>('yincao_apply_delta');
    _saveLmHead = _lib.lookupFunction<_SaveLmHeadNative,_SaveLmHeadDart>('yincao_save_lm_head');

    // 把 assets 复制到可写目录
    _modelDir = await _extractAssets();

    final backbone = p.join(_modelDir, 'backbone.onnx');
    final lmHead   = p.join(_modelDir, 'lm_head.bin');
    final vocab    = p.join(_modelDir, 'vocab.json');
    final merges   = p.join(_modelDir, 'merges.txt');

    final r = _load(
      backbone.toNativeUtf8(),
      lmHead.toNativeUtf8(),
      vocab.toNativeUtf8(),
      merges.toNativeUtf8(),
    );
    _ready = r == 1;
    if (!_ready) throw Exception('native model load failed');
  }

  DynamicLibrary _openLib() {
    if (Platform.isAndroid) return DynamicLibrary.open('libyincao_native.so');
    if (Platform.isLinux)   return DynamicLibrary.open('./libyincao_native.so');
    if (Platform.isWindows) return DynamicLibrary.open('yincao_native.dll');
    throw UnsupportedError('不支持的平台');
  }

  // 把 assets 里的模型文件解压到 app 文档目录（首次运行）
  Future<String> _extractAssets() async {
    final dir = await getApplicationDocumentsDirectory();
    final modelDir = p.join(dir.path, 'yincao_model');
    Directory(modelDir).createSync(recursive: true);

    const files = ['backbone.onnx', 'lm_head.bin', 'vocab.json', 'merges.txt'];
    for (final name in files) {
      final dest = File(p.join(modelDir, name));
      if (!dest.existsSync()) {
        final data = await rootBundle.load('assets/$name');
        await dest.writeAsBytes(data.buffer.asUint8List());
      }
    }
    return modelDir;
  }

  bool get isReady => _ready && _isLoaded() == 1;

  // ── 生成回复 ──────────────────────────────────────────────
  String generate(String userInput,
      {int maxTokens = 200, double temperature = 0.85, double topP = 0.92}) {
    final ptr = _generate(
      userInput.toNativeUtf8(),
      maxTokens,
      temperature,
      topP,
    );
    final result = ptr.toDartString();
    _freeString(ptr);
    return result;
  }

  // ── 本地训练 ─────────────────────────────────────────────
  double train(String userInput, String correctedOutput, {double lr = 2e-5}) {
    final loss10k = _train(
      userInput.toNativeUtf8(),
      correctedOutput.toNativeUtf8(),
      lr,
    );
    if (loss10k < 0) throw Exception('training failed');
    // 保存更新后的 lm_head
    _saveLmHead(p.join(_modelDir, 'lm_head.bin').toNativeUtf8());
    return loss10k / 10000.0;
  }

  // ── 获取 delta bytes（用于上传）──────────────────────────
  Uint8List getDeltaBytes() {
    final size = _getDelta(nullptr, 0);
    if (size <= 0) return Uint8List(0);
    final buf = calloc<Uint8>(size);
    try {
      _getDelta(buf, size);
      return Uint8List.fromList(buf.asTypedList(size));
    } finally {
      calloc.free(buf);
    }
  }

  // ── 应用聚合 delta（云端同步）───────────────────────────
  void applyDelta(Uint8List deltaBytes, {double weight = 0.1}) {
    final buf = calloc<Uint8>(deltaBytes.length);
    try {
      buf.asTypedList(deltaBytes.length).setAll(0, deltaBytes);
      _applyDelta(buf, deltaBytes.length, weight);
      _saveLmHead(p.join(_modelDir, 'lm_head.bin').toNativeUtf8());
    } finally {
      calloc.free(buf);
    }
  }
}
