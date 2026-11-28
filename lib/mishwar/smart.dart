// Reading an order with a small language model on the phone, with no
// internet once it is downloaded. The rules in parser.dart read first; the
// model only fills what they missed.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_gemma/flutter_gemma.dart';

import 'device.dart' show clockText;
import 'models.dart';
import 'parser.dart';
import 'text.dart' show westernDigits;

/// A model the person can download: «سريع» or «أدق».
class SmartModel {
  final String id;
  final String label;
  final String size;
  final String url;
  final ModelType type;
  final ModelFileType file;
  final PreferredBackend backend;
  const SmartModel(this.id, this.label, this.size, this.url, this.type, this.file, this.backend);

  String get filename => Uri.parse(url).pathSegments.last;
}

const smartModels = [
  SmartModel(
    'fast',
    'سريع',
    '0.6 غيغا',
    'https://huggingface.co/litert-community/Qwen3-0.6B/resolve/main/Qwen3-0.6B.litertlm',
    ModelType.qwen3,
    ModelFileType.litertlm,
    PreferredBackend.cpu,
  ),
  SmartModel(
    'best',
    'أدق',
    '2.4 غيغا',
    'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
    ModelType.gemmaIt,
    ModelFileType.litertlm,
    PreferredBackend.gpu,
  ),
];

SmartModel? smartModelById(String id) => smartModels.where((m) => m.id == id).firstOrNull;

/// Answers a prompt; the real one runs the downloaded model, tests use a fake.
abstract class SmartEngine {
  Future<String?> ask(String system, String prompt);
}

/// Downloading, checking and running the models on the phone.
class GemmaEngine implements SmartEngine {
  final SmartModel model;
  GemmaEngine(this.model);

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
      modelType: m.type,
      fileType: m.file,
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
    await FlutterGemma.installModel(modelType: model.type, fileType: model.file).fromNetwork(model.url).install();
    try {
      _loaded = await FlutterGemma.getActiveModel(maxTokens: 1024, preferredBackend: model.backend);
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

const smartSystem =
    'أنت تستخرج بيانات طلب خدمة منزلية (مساج وغيره) من رسالة واتساب عربية. '
    'أجب بكائن JSON واحد فقط بدون أي شرح، بهذه المفاتيح: '
    '"amount": المبلغ بالريال رقماً أو null، '
    '"service": اسم الخدمة كما في الرسالة أو ""، '
    '"hours": مدة الجلسة بالساعات رقماً (ساعة ونص = 1.5) أو null، '
    '"time": وقت الوصول بصيغة 24 ساعة "HH:MM" أو "" (بدون ذكر صباح أو مساء فهو مساءً)، '
    '"district": اسم الحي بدون كلمة حي أو ""، '
    '"address": العنوان التفصيلي أو ""، '
    '"specialists": أسماء المختصين المطلوبين قائمة، '
    '"gender": "female" أو "male" أو ""، '
    '"nationality": الجنسية المطلوبة أو ""، '
    '"prepaid": true إذا ذُكر أن المبلغ مدفوع أو محوّل مسبقاً وإلا false.';

/// The message to read, after examples of messages I corrected and what they really said.
String smartPrompt(String message, {List<ReadExample> examples = const []}) => [
  for (final x in examples) 'مثال صحّحه صاحب الجوال:\nالرسالة:\n${x.message}\n\nJSON: ${jsonEncode(x.answer)}\n\n',
  'الرسالة:\n$message\n\nJSON:',
].join();

/// The JSON object in a model's reply (it may wrap it in text or ```).
Map<String, dynamic>? smartJson(String? reply) {
  if (reply == null) return null;
  final t = reply.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '');
  final a = t.indexOf('{'), b = t.lastIndexOf('}');
  if (a < 0 || b <= a) return null;
  try {
    final j = jsonDecode(t.substring(a, b + 1));
    return j is Map<String, dynamic> ? j : null;
  } catch (_) {
    return null;
  }
}

/// A time with a clock in it («10:30»), not words like «بعد العشاء».
bool _hasClock(String t) => RegExp(r'\d').hasMatch(westernDigits(t));

/// Whether the rules left something the model could fill.
bool smartNeeded(ParsedOrder p) =>
    p.amount == 0 ||
    p.services.trim().isEmpty ||
    p.hours == 0 ||
    (!_hasClock(p.time) && !p.byRoute) ||
    (p.districtId.isEmpty && p.districtGuess.isEmpty && p.loc == null) ||
    p.notes.trim().isNotEmpty;

/// Fills what [p] lacks from the model's answer [j]; never overrides what the
/// rules read. Returns the names of what was filled.
List<String> applySmart(
  ParsedOrder p,
  Map<String, dynamic> j, {
  List<Specialist> specialists = const [],
  List<Service> services = const [],
  List<District> districts = const [],
}) {
  final got = <String>[];
  String str(String k) => (j[k] is String ? j[k] as String : '').trim();
  num? number(String k) {
    final v = j[k];
    if (v is num) return v;
    if (v is String) return num.tryParse(westernDigits(v).replaceAll(RegExp(r'[^\d.]'), ''));
    return null;
  }

  final amount = number('amount');
  if (p.amount == 0 && amount != null && amount >= 10 && amount <= 20000) {
    p.amount = (amount * 100).round();
    got.add('المبلغ');
  }
  final service = str('service');
  if (service.isNotEmpty && (p.services.trim().isEmpty || p.serviceIds.isEmpty)) {
    final n = norm(service);
    final ids = [
      for (final s in services)
        if (norm(s.name).isNotEmpty && n.contains(norm(s.name))) s.id,
    ];
    if (p.services.trim().isEmpty || ids.isNotEmpty) {
      if (p.services.trim().isEmpty) p.services = service;
      p.serviceIds = ids;
      got.add('الخدمة');
    }
  }
  final hours = number('hours');
  if (p.hours == 0 && hours != null && hours > 0 && hours <= 6) {
    p.hours = (hours * 2).round() / 2;
    got.add('المدة');
  }
  final time = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(westernDigits(str('time')));
  if (!_hasClock(p.time) && !p.byRoute && time != null) {
    final h = int.parse(time[1]!), m = int.parse(time[2]!);
    if (h < 24 && m < 60) {
      p.time = clockText(DateTime(2000, 1, 1, h, m));
      got.add('الوقت');
    }
  }
  final district = norm(str('district').replaceFirst(RegExp(r'^حي\s+'), ''));
  if (p.districtId.isEmpty && p.districtGuess.isEmpty && district.isNotEmpty) {
    final d = districts.where((x) => x.names.any((n) => norm(n) == district)).firstOrNull;
    if (d != null) {
      p.districtId = d.id;
    } else {
      p.districtGuess = str('district');
    }
    got.add('الحي');
  }
  final address = str('address');
  if (p.address.isEmpty && address.isNotEmpty && !byRouteRe.hasMatch(norm(address))) {
    p.address = address;
    got.add('العنوان');
  }
  final names = j['specialists'];
  if (p.specIds.isEmpty && names is List) {
    for (final n in names.whereType<String>().map(norm)) {
      final x = specialists.where((s) => s.names.any((a) => norm(a) == n)).firstOrNull;
      if (x != null && !p.specIds.contains(x.id)) p.specIds.add(x.id);
    }
    if (p.specIds.isNotEmpty) got.add('المختص');
  }
  final gender = str('gender');
  if (p.male == null && (gender == 'male' || gender == 'female')) p.male = gender == 'male';
  final nationality = str('nationality');
  if (p.nationality.isEmpty && nationality.isNotEmpty) p.nationality = nationality;
  if (!p.prepaid && j['prepaid'] == true) {
    p.prepaid = true;
    got.add('مدفوع مسبقاً');
  }
  return got;
}
