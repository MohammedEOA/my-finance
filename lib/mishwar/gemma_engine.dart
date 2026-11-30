// The on-phone model runner. The light edition (tool/make_lite.sh) swaps this
// file for lite/lib/mishwar/gemma_engine.dart, which has no model library.
import 'dart:async';

import 'package:flutter_gemma/flutter_gemma.dart';

import 'smart.dart' show SmartModel, SmartEngine;

/// Downloading, checking and running the models on the phone.
class GemmaEngine implements SmartEngine {
  final SmartModel model;
  GemmaEngine(this.model);

  static ModelType _type(SmartModel m) => m.kind == 'qwen3' ? ModelType.qwen3 : ModelType.gemmaIt;

  static bool _ready = false;
  static InferenceModel? _loaded;
  static String _loadedId = '';
  static Timer? _idle;
  static int _activeRequests = 0;
  static Future<void>? _idleClose;

  static Future<void> _init() async {
    if (_ready) return;
    await FlutterGemma.initialize();
    _ready = true;
  }

  static Future<bool> installed(SmartModel m) async {
    await _init();
    return FlutterGemma.isModelInstalled(m.filename);
  }

  /// Downloads [m] (once) and makes it the one used; [progress] is 0–100.
  static Future<void> install(SmartModel m, void Function(int) progress) async {
    await _init();
    await FlutterGemma.installModel(
      modelType: _type(m),
      fileType: ModelFileType.litertlm,
    ).fromNetwork(m.url, foreground: true).withProgress(progress).install();
  }

  static Future<void> remove(SmartModel m) async {
    await _idleClose;
    await _init();
    if (_loadedId == m.id) {
      await _loaded?.close();
      _loaded = null;
      _loadedId = '';
    }
    await FlutterGemma.uninstallModel(m.filename);
  }

  Future<InferenceModel> _open() async {
    await _idleClose;
    if (_loaded != null && _loadedId == model.id) return _loaded!;
    await _loaded?.close();
    _loaded = null;
    await _init();
    // Makes it the active one (no download when already there).
    await FlutterGemma.installModel(
      modelType: _type(model),
      fileType: ModelFileType.litertlm,
    ).fromNetwork(model.url).install();
    try {
      _loaded = await FlutterGemma.getActiveModel(
        maxTokens: 1024,
        preferredBackend: model.gpu ? PreferredBackend.gpu : PreferredBackend.cpu,
      );
    } catch (_) {
      _loaded = await FlutterGemma.getActiveModel(maxTokens: 1024, preferredBackend: PreferredBackend.cpu);
    }
    _loadedId = model.id;
    return _loaded!;
  }

  static Future<void> _closeIdleModel() async {
    final model = _loaded;
    _loaded = null;
    _loadedId = '';
    try {
      await model?.close();
    } catch (_) {
      // The plugin may already have freed the native model.
    }
  }

  @override
  Future<String?> ask(String system, String prompt) async {
    _idle?.cancel();
    _activeRequests++;
    try {
      final m = await _open();
      final session = await m.createSession(temperature: 0.1, topK: 1, systemInstruction: system);
      try {
        await session.addQueryChunk(Message.text(text: prompt, isUser: true));
        return await session.getResponse();
      } finally {
        await session.close();
      }
    } finally {
      if (--_activeRequests == 0) {
        _idle = Timer(const Duration(minutes: 2), () {
          _idleClose = _closeIdleModel();
        });
      }
    }
  }
}
