import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../models/voice_models.dart';
import 'voice_command_parser.dart';

/// On-device speech recognition bridge for hands-free wheelchair control.
///
/// Safety model:
///  * Drive commands are only valid for [VoiceControlSettings.commandTtlMs];
///    afterwards the kinematics controller falls back to STOP automatically.
///  * Spoken «توقف» / «طوارئ» always override every other control mode.
///  * Repeated identical results are de-duplicated to avoid packet flooding.
class VoiceCommandService extends ChangeNotifier {
  static const String _storageKey = 'smart_wheelchair_voice_settings_v1';
  static const Duration _dedupeWindow = Duration(milliseconds: 800);

  final SpeechToText _speech = SpeechToText();

  VoiceControlSettings _settings = const VoiceControlSettings();
  bool _engineReady = false;
  bool _listening = false;
  bool _userStopped = true;
  bool _disposed = false;
  String _transcript = '';
  String _statusText = 'جاهز — اضغط زر الميكروفون للبدء';
  String _errorText = '';
  String? _resolvedLocaleId;

  VoiceParseResult? _lastResult;
  String _lastDispatchKey = '';
  DateTime _lastDispatchAt = DateTime.fromMillisecondsSinceEpoch(0);

  int _acceptedCount = 0;
  int _rejectedCount = 0;
  List<VoiceEvent> _events = <VoiceEvent>[];

  Timer? _restartTimer;

  /// Set by the dashboard to route decoded commands into the controllers.
  ValueChanged<VoiceParseResult>? onCommand;

  VoiceControlSettings get settings => _settings;
  bool get isListening => _listening;
  bool get isEngineReady => _engineReady;
  bool get isSupported => _engineReady || _listening;
  String get transcript => _transcript;
  String get statusText => _statusText;
  String get errorText => _errorText;
  String? get resolvedLocaleId => _resolvedLocaleId;
  VoiceParseResult? get lastResult => _lastResult;
  int get acceptedCount => _acceptedCount;
  int get rejectedCount => _rejectedCount;
  List<VoiceEvent> get events => List<VoiceEvent>.unmodifiable(_events);

  /// Loads persisted preferences. Deliberately does **not** touch the speech
  /// engine so the microphone permission dialog only appears on first use.
  Future<void> init() async {
    await _loadSettings();
    _safeNotify();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _settings = VoiceControlSettings.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {
      _settings = const VoiceControlSettings();
    }
  }

  Future<void> updateSettings(VoiceControlSettings next) async {
    final languageChanged = next.language != _settings.language;
    _settings = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(next.toJson()));
    } catch (_) {
      // Storage failures must never break chair control.
    }
    _safeNotify();
    if (languageChanged && _listening) {
      await _restartListening();
    }
  }

  Future<bool> _ensureEngine() async {
    if (_engineReady) return true;
    try {
      _engineReady = await _speech.initialize(
        onError: _onSpeechError,
        onStatus: _onSpeechStatus,
        debugLogging: false,
      );
    } catch (e) {
      _engineReady = false;
      _errorText = 'فشل تهيئة محرك الصوت: $e';
    }

    if (!_engineReady) {
      _errorText = _errorText.isEmpty
          ? 'تعذر تشغيل التعرف على الصوت — امنح إذن الميكروفون من إعدادات التطبيق'
          : _errorText;
      _statusText = 'محرك الصوت غير متاح';
      _safeNotify();
      return false;
    }

    _resolvedLocaleId = await _resolveLocale();
    _statusText = _resolvedLocaleId == null
        ? 'المحرك جاهز — سيتم استخدام لغة النظام'
        : 'المحرك جاهز (${_resolvedLocaleId!})';
    _safeNotify();
    return true;
  }

  /// Picks the closest installed recognition locale to the chosen language.
  Future<String?> _resolveLocale() async {
    try {
      final locales = await _speech.locales();
      if (locales.isEmpty) return null;
      final target =
          _settings.language.localeId.toLowerCase().replaceAll('-', '_');
      for (final locale in locales) {
        if (locale.localeId.toLowerCase().replaceAll('-', '_') == target) {
          return locale.localeId;
        }
      }
      final languageCode = target.split('_').first;
      for (final locale in locales) {
        if (locale.localeId.toLowerCase().startsWith(languageCode)) {
          return locale.localeId;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> startListening() async {
    final ready = await _ensureEngine();
    if (!ready || _disposed) return false;

    _restartTimer?.cancel();
    _userStopped = false;

    try {
      await _speech.listen(
        onResult: _handleResult,
        localeId: _resolvedLocaleId ?? _settings.language.localeId,
        listenFor: const Duration(minutes: 30),
        pauseFor: const Duration(seconds: 8),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          onDevice: _settings.onDeviceOnly,
          listenMode: ListenMode.dictation,
          cancelOnError: false,
        ),
      );
      _listening = true;
      _errorText = '';
      _statusText = _settings.requireWakeWord
          ? 'يستمع… قل «${_settings.wakeWordLabel}» ثم الأمر'
          : 'يستمع الآن… قل «تقدم» أو «توقف»';
    } catch (e) {
      _listening = false;
      _errorText = 'تعذر بدء الاستماع: $e';
      _statusText = 'فشل بدء الاستماع';
    }
    _safeNotify();
    return _listening;
  }

  Future<void> stopListening() async {
    _userStopped = true;
    _restartTimer?.cancel();
    _restartTimer = null;
    try {
      await _speech.stop();
    } catch (_) {}
    _listening = false;
    _statusText = 'تم إيقاف الاستماع الصوتي';
    _safeNotify();
  }

  Future<void> toggleListening() async {
    if (_listening) {
      await stopListening();
    } else {
      await startListening();
    }
  }

  Future<void> _restartListening() async {
    try {
      await _speech.cancel();
    } catch (_) {}
    _listening = false;
    await startListening();
  }

  void _handleResult(SpeechRecognitionResult result) {
    final words = result.recognizedWords.trim();
    if (words.isNotEmpty) _transcript = words;

    final parsed = VoiceCommandParser.parse(
      words,
      confidence: result.confidence,
      minConfidence: _settings.minConfidence,
      requireWakeWord: _settings.requireWakeWord,
      wakeWords: _settings.wakeWords,
    );

    if (parsed != null) {
      // Interim results may only actuate safety commands; drive commands wait
      // for the finalized transcript so partial words cannot steer the chair.
      if (result.finalResult || parsed.isSafety) {
        _dispatch(parsed, reason: result.finalResult ? 'أمر صوتي' : 'أمر أمان فوري');
      }
    } else if (result.finalResult && words.isNotEmpty) {
      _rejectedCount++;
      _addEvent(
        rawTranscript: words,
        matchedPhrase: '—',
        label: 'لم يتم التعرف على أمر',
        accepted: false,
        reason: 'اللفظ غير مطابق لقائمة الأوامر',
        confidence: result.confidence < 0 ? 0 : result.confidence,
      );
    }

    _safeNotify();
  }

  void _dispatch(VoiceParseResult result, {String reason = 'أمر صوتي'}) {
    final key =
        '${result.action.name}:${result.command.name}:${result.mode?.name ?? ''}';
    final now = DateTime.now();
    if (key == _lastDispatchKey && now.difference(_lastDispatchAt) < _dedupeWindow) {
      return;
    }
    _lastDispatchKey = key;
    _lastDispatchAt = now;

    _lastResult = result;
    _acceptedCount++;
    _addEvent(
      rawTranscript: result.rawTranscript,
      matchedPhrase: result.matchedPhrase,
      label: result.summary,
      accepted: true,
      reason: reason,
      confidence: result.confidence,
    );
    onCommand?.call(result);
    _safeNotify();
  }

  /// Manual test path — runs a phrase through the parser without a microphone.
  VoiceParseResult? simulatePhrase(String text) {
    _transcript = text;
    final parsed = VoiceCommandParser.parse(
      text,
      confidence: 1.0,
      minConfidence: 0.0,
      wakeWords: _settings.wakeWords,
    );
    if (parsed == null) {
      _rejectedCount++;
      _addEvent(
        rawTranscript: text,
        matchedPhrase: '—',
        label: 'لفظ غير معروف',
        accepted: false,
        reason: 'اختبار يدوي',
        confidence: 1.0,
      );
      _safeNotify();
      return null;
    }
    _dispatch(parsed, reason: 'اختبار يدوي');
    return parsed;
  }

  void _addEvent({
    required String rawTranscript,
    required String matchedPhrase,
    required String label,
    required bool accepted,
    required String reason,
    required double confidence,
  }) {
    final now = DateTime.now();
    final stamp = '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    _events = <VoiceEvent>[
      VoiceEvent(
        id: '${now.microsecondsSinceEpoch}',
        timestamp: stamp,
        rawTranscript: rawTranscript,
        matchedPhrase: matchedPhrase,
        label: label,
        accepted: accepted,
        reason: reason,
        confidence: confidence,
      ),
      ..._events,
    ];
    if (_events.length > 30) {
      _events = _events.sublist(0, 30);
    }
  }

  void clearEvents() {
    _events = <VoiceEvent>[];
    _acceptedCount = 0;
    _rejectedCount = 0;
    _lastResult = null;
    _safeNotify();
  }

  void _onSpeechError(SpeechRecognitionError error) {
    _listening = false;
    _errorText = error.errorMsg;
    switch (error.errorMsg) {
      case 'error_no_match':
        _statusText = 'لم يتم التعرف على كلام واضح';
        break;
      case 'error_network':
        _statusText = 'خدمة التعرف على الصوت غير متصلة بالشبكة';
        break;
      case 'error_audio':
      case 'error_busy':
        _statusText = 'الميكروفون مشغول — أعد المحاولة';
        break;
      default:
        _statusText = error.permanent
            ? 'خطأ دائم في محرك الصوت: ${error.errorMsg}'
            : 'خطأ مؤقت: ${error.errorMsg}';
    }
    if (!error.permanent && !_userStopped && _settings.continuousListening) {
      _scheduleRestart();
    }
    _safeNotify();
  }

  void _onSpeechStatus(String status) {
    final wasListening = _listening;
    if (status == 'listening') {
      _listening = true;
      _statusText = 'يستمع الآن…';
    } else if (status == 'notListening' || status == 'done') {
      _listening = false;
      if (!_userStopped && _settings.continuousListening) {
        _statusText = 'إعادة تشغيل الاستماع…';
        _scheduleRestart();
      } else if (_userStopped) {
        _statusText = 'تم إيقاف الاستماع الصوتي';
      }
    }
    if (wasListening != _listening) _safeNotify();
  }

  void _scheduleRestart() {
    _restartTimer?.cancel();
    _restartTimer = Timer(const Duration(milliseconds: 600), () {
      if (_disposed || _userStopped || _listening) return;
      if (!_settings.continuousListening) return;
      unawaited(startListening());
    });
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _restartTimer?.cancel();
    try {
      unawaited(_speech.cancel());
    } catch (_) {}
    super.dispose();
  }
}

/// Helper used by the UI to describe the safety timeout.
String describeVoiceTtl(int ttlMs) => '${(ttlMs / 1000).toStringAsFixed(1)} ث';

/// Convenience mapping for the command shown in the status pill.
String voiceCommandCode(VoiceParseResult? result) {
  if (result == null) return '—';
  switch (result.action) {
    case VoiceActionType.drive:
    case VoiceActionType.stop:
      return result.command.code;
    case VoiceActionType.emergencyStop:
      return 'E';
    case VoiceActionType.emergencyClear:
      return 'CE';
    default:
      return result.action.name.toUpperCase();
  }
}
