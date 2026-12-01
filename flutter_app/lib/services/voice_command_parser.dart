import '../models/motion_models.dart';
import '../models/voice_models.dart';

/// A single phrase → action mapping used by the voice recognizer.
class _VoiceRule {
  const _VoiceRule(
    this.phrase,
    this.action, {
    this.command = WheelchairCommand.stop,
    this.mode,
  });

  final String phrase;
  final VoiceActionType action;
  final WheelchairCommand command;
  final WheelchairControlMode? mode;

  String get normalized => VoiceCommandParser.normalize(phrase);
  int get wordCount => normalized.split(' ').length;
}

class _VoiceMatch {
  const _VoiceMatch(this.rule, this.startIndex);
  final _VoiceRule rule;
  final int startIndex;
}

/// Pure-Dart Arabic + English command parser.
///
/// Deliberately free of any platform dependency so it can be unit-tested and
/// reused by the local simulator without a microphone.
class VoiceCommandParser {
  VoiceCommandParser._();

  /// Arabic diacritics (tashkeel), Quranic marks and superscript alef.
  static final RegExp _diacritics =
      RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]');

  /// Anything that is neither a Latin letter, a digit, an Arabic letter nor a space.
  static final RegExp _nonWord =
      RegExp(r'[^0-9a-z\u0600-\u06FF]+');

  static final RegExp _whitespace = RegExp(r'\s+');

  /// Normalizes Arabic spelling variants so "أمام" / "امام" / "أَمَام" all match,
  /// and lowercases Latin text.
  static String normalize(String input) {
    var s = input.toLowerCase();
    s = s.replaceAll(_diacritics, '');
    s = s.replaceAll('\u0640', ''); // tatweel ـ
    s = s
        .replaceAll('\u200f', '')
        .replaceAll('\u200e', '')
        .replaceAll('\u061c', '');
    s = s
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ٱ', 'ا')
        .replaceAll('ٲ', 'ا')
        .replaceAll('ٳ', 'ا');
    s = s
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ئ', 'ي')
        .replaceAll('ؤ', 'و');
    s = s.replaceAll(_nonWord, ' ');
    s = s.replaceAll(_whitespace, ' ').trim();
    return s;
  }

  static List<String> _tokens(String normalized) =>
      normalized.isEmpty ? const <String>[] : normalized.split(' ');

  static List<_VoiceRule>? _sortedCache;

  static List<_VoiceRule> get _sortedRules {
    final cached = _sortedCache;
    if (cached != null) return cached;
    final list = List<_VoiceRule>.from(_rules);
    list.sort((a, b) => b.wordCount.compareTo(a.wordCount));
    _sortedCache = list;
    return list;
  }

  /// Whether [tokens] contains the contiguous sequence [sequence].
  static int _indexOfSequence(List<String> tokens, List<String> sequence) {
    if (sequence.isEmpty || sequence.length > tokens.length) return -1;
    for (var i = 0; i <= tokens.length - sequence.length; i++) {
      var hit = true;
      for (var j = 0; j < sequence.length; j++) {
        if (tokens[i + j] != sequence[j]) {
          hit = false;
          break;
        }
      }
      if (hit) return i;
    }
    return -1;
  }

  /// Removes a leading/embedded wake word such as «يا كرسي» and returns the
  /// remaining tokens, or `null` when no wake word is present.
  static List<String>? _stripWakeWords(List<String> tokens, List<String> wakeWords) {
    for (final wakeWord in wakeWords) {
      final wakeTokens = _tokens(normalize(wakeWord));
      final at = _indexOfSequence(tokens, wakeTokens);
      if (at >= 0) {
        final rest = <String>[
          ...tokens.sublist(0, at),
          ...tokens.sublist(at + wakeTokens.length),
        ];
        return rest;
      }
    }
    return null;
  }

  /// Parses a raw transcript into a command, or `null` when nothing matched.
  ///
  /// [confidence] below zero means the platform did not report a confidence
  /// value (common for interim results) and is treated as fully trusted.
  static VoiceParseResult? parse(
    String transcript, {
    double confidence = 1.0,
    double minConfidence = 0.45,
    bool requireWakeWord = false,
    List<String> wakeWords = VoiceControlSettings.defaultWakeWords,
  }) {
    final normalized = normalize(transcript);
    if (normalized.isEmpty) return null;

    final effectiveConfidence = confidence < 0 ? 1.0 : confidence;
    if (effectiveConfidence + 1e-9 < minConfidence) return null;

    var tokens = _tokens(normalized);
    final stripped = _stripWakeWords(tokens, wakeWords);
    if (requireWakeWord && stripped == null) return null;
    if (stripped != null) tokens = stripped;
    if (tokens.isEmpty) return null;

    final match = _findMatch(tokens);
    if (match == null) return null;

    // A negated command ("لا توقف") is ambiguous and must never actuate.
    if (match.startIndex > 0) {
      final previous = tokens[match.startIndex - 1];
      if (previous == 'لا' || previous == 'دون' || previous == 'not' || previous == 'no') {
        return null;
      }
    }

    return VoiceParseResult(
      action: match.rule.action,
      command: match.rule.command,
      mode: match.rule.mode,
      matchedPhrase: match.rule.phrase,
      rawTranscript: transcript.trim(),
      normalizedTranscript: tokens.join(' '),
      confidence: effectiveConfidence,
    );
  }

  static _VoiceMatch? _findMatch(List<String> tokens) {
    for (final rule in _sortedRules) {
      final at = _indexOfSequence(tokens, _tokens(rule.normalized));
      if (at >= 0) return _VoiceMatch(rule, at);
    }
    return null;
  }

  /// Readable examples used by the UI quick-test chips.
  static List<String> get quickTestPhrases => const <String>[
        'تقدم للأمام',
        'توقف',
        'يمين',
        'يسار',
        'رجوع للخلف',
        'تصفير',
        'طوارئ',
        'إلغاء الطوارئ',
      ];

  /// Every supported phrase grouped for the on-screen cheat sheet.
  static Map<String, List<String>> get phraseBook => <String, List<String>>{
        'القيادة / Driving': <String>[
          'تقدم للأمام — forward',
          'رجوع للخلف — backward',
          'يمين — right',
          'يسار — left',
          'توقف — stop',
        ],
        'الأمان / Safety': <String>[
          'طوارئ — emergency',
          'إلغاء الطوارئ — cancel emergency',
          'توقف الآن — halt now',
        ],
        'أوامر إضافية / Extras': <String>[
          'تصفير — calibrate',
          'توسيط — reset',
          'أسرع / أبطأ — faster / slower',
          'وضع الصوت — voice mode',
          'وضع العين / الرأس / الهجين',
          'تشغيل تلقائي — autopilot',
        ],
      };

  static final List<_VoiceRule> _rules = <_VoiceRule>[
    // ------------------------------------------------------------ Emergency
    _VoiceRule('إلغاء حالة الطوارئ', VoiceActionType.emergencyClear),
    _VoiceRule('إلغاء الطوارئ', VoiceActionType.emergencyClear),
    _VoiceRule('إنهاء الطوارئ', VoiceActionType.emergencyClear),
    _VoiceRule('إيقاف الطوارئ', VoiceActionType.emergencyStop),
    _VoiceRule('إيقاف طارئ', VoiceActionType.emergencyStop),
    _VoiceRule('حالة طوارئ', VoiceActionType.emergencyStop),
    _VoiceRule('وضع الطوارئ', VoiceActionType.emergencyStop),
    _VoiceRule('فرملة الطوارئ', VoiceActionType.emergencyStop),
    _VoiceRule('طوارئ', VoiceActionType.emergencyStop),
    _VoiceRule('cancel emergency', VoiceActionType.emergencyClear),
    _VoiceRule('clear emergency', VoiceActionType.emergencyClear),
    _VoiceRule('emergency stop', VoiceActionType.emergencyStop),
    _VoiceRule('emergency', VoiceActionType.emergencyStop),

    // ----------------------------------------------------------------- Stop
    _VoiceRule('توقف عن الحركة', VoiceActionType.stop),
    _VoiceRule('توقف الآن', VoiceActionType.stop),
    _VoiceRule('قف الآن', VoiceActionType.stop),
    _VoiceRule('توقف', VoiceActionType.stop),
    _VoiceRule('قف', VoiceActionType.stop),
    _VoiceRule('وقف', VoiceActionType.stop),
    _VoiceRule('ستوب', VoiceActionType.stop),
    _VoiceRule('فرامل', VoiceActionType.stop),
    _VoiceRule('فرملة', VoiceActionType.stop),
    _VoiceRule('بريك', VoiceActionType.stop),
    _VoiceRule('stop', VoiceActionType.stop),
    _VoiceRule('halt', VoiceActionType.stop),
    _VoiceRule('brake', VoiceActionType.stop),

    // -------------------------------------------------------------- Forward
    _VoiceRule('تقدم للأمام', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('إلى الأمام', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('للأمام', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('أمام', VoiceActionType.drive, command: WheelchairCommand.forward),
    _VoiceRule('تقدم', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('انطلق', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('سير', VoiceActionType.drive, command: WheelchairCommand.forward),
    _VoiceRule('تحرك', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('move forward', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('forward', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('ahead', VoiceActionType.drive,
        command: WheelchairCommand.forward),
    _VoiceRule('go', VoiceActionType.drive, command: WheelchairCommand.forward),

    // ------------------------------------------------------------- Backward
    _VoiceRule('ارجع للخلف', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('إلى الخلف', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('للخلف', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('خلف', VoiceActionType.drive, command: WheelchairCommand.backward),
    _VoiceRule('رجوع', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('ارجع', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('تراجع', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('backward', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('reverse', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('go back', VoiceActionType.drive,
        command: WheelchairCommand.backward),
    _VoiceRule('back', VoiceActionType.drive, command: WheelchairCommand.backward),

    // ----------------------------------------------------------------- Left
    _VoiceRule('إلى اليسار', VoiceActionType.drive, command: WheelchairCommand.left),
    _VoiceRule('لليسار', VoiceActionType.drive, command: WheelchairCommand.left),
    _VoiceRule('يسار', VoiceActionType.drive, command: WheelchairCommand.left),
    _VoiceRule('شمال', VoiceActionType.drive, command: WheelchairCommand.left),
    _VoiceRule('turn left', VoiceActionType.drive, command: WheelchairCommand.left),
    _VoiceRule('left', VoiceActionType.drive, command: WheelchairCommand.left),

    // ---------------------------------------------------------------- Right
    _VoiceRule('إلى اليمين', VoiceActionType.drive, command: WheelchairCommand.right),
    _VoiceRule('لليمين', VoiceActionType.drive, command: WheelchairCommand.right),
    _VoiceRule('يمينا', VoiceActionType.drive, command: WheelchairCommand.right),
    _VoiceRule('يمين', VoiceActionType.drive, command: WheelchairCommand.right),
    _VoiceRule('turn right', VoiceActionType.drive,
        command: WheelchairCommand.right),
    _VoiceRule('right', VoiceActionType.drive, command: WheelchairCommand.right),

    // ------------------------------------------------- Calibration / Reset
    _VoiceRule('إعادة المعايرة', VoiceActionType.calibrate),
    _VoiceRule('معايرة', VoiceActionType.calibrate),
    _VoiceRule('تصفير', VoiceActionType.calibrate),
    _VoiceRule('recalibrate', VoiceActionType.calibrate),
    _VoiceRule('calibrate', VoiceActionType.calibrate),
    _VoiceRule('إعادة ضبط', VoiceActionType.reset),
    _VoiceRule('إعادة تعيين', VoiceActionType.reset),
    _VoiceRule('توسيط', VoiceActionType.reset),
    _VoiceRule('ريسيت', VoiceActionType.reset),
    _VoiceRule('neutral', VoiceActionType.reset),
    _VoiceRule('center', VoiceActionType.reset),
    _VoiceRule('reset', VoiceActionType.reset),

    // ---------------------------------------------------------------- Speed
    _VoiceRule('زيادة السرعة', VoiceActionType.speedUp),
    _VoiceRule('سرعة أعلى', VoiceActionType.speedUp),
    _VoiceRule('increase speed', VoiceActionType.speedUp),
    _VoiceRule('speed up', VoiceActionType.speedUp),
    _VoiceRule('أسرع', VoiceActionType.speedUp),
    _VoiceRule('faster', VoiceActionType.speedUp),
    _VoiceRule('تقليل السرعة', VoiceActionType.speedDown),
    _VoiceRule('سرعة أقل', VoiceActionType.speedDown),
    _VoiceRule('decrease speed', VoiceActionType.speedDown),
    _VoiceRule('slow down', VoiceActionType.speedDown),
    _VoiceRule('أبطأ', VoiceActionType.speedDown),
    _VoiceRule('بطيء', VoiceActionType.speedDown),
    _VoiceRule('slower', VoiceActionType.speedDown),

    // ------------------------------------------------------------ Autopilot
    _VoiceRule('القيادة التلقائية', VoiceActionType.autopilotToggle),
    _VoiceRule('تشغيل تلقائي', VoiceActionType.autopilotToggle),
    _VoiceRule('وضع تلقائي', VoiceActionType.autopilotToggle),
    _VoiceRule('autopilot', VoiceActionType.autopilotToggle),

    // ----------------------------------------------------------- Mode switch
    _VoiceRule('الأوامر الصوتية فقط', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.voiceOnly),
    _VoiceRule('التحكم الصوتي', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.voiceOnly),
    _VoiceRule('وضع الصوت', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.voiceOnly),
    _VoiceRule('voice only', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.voiceOnly),
    _VoiceRule('voice mode', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.voiceOnly),
    _VoiceRule('وضع العين', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.eyeOnly),
    _VoiceRule('العين فقط', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.eyeOnly),
    _VoiceRule('eye only', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.eyeOnly),
    _VoiceRule('eye mode', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.eyeOnly),
    _VoiceRule('وضع الرأس', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.headOnly),
    _VoiceRule('الرأس فقط', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.headOnly),
    _VoiceRule('head only', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.headOnly),
    _VoiceRule('head mode', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.headOnly),
    _VoiceRule('الوضع الهجين', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.fusedHeadEye),
    _VoiceRule('وضع هجين', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.fusedHeadEye),
    _VoiceRule('hybrid mode', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.fusedHeadEye),
    _VoiceRule('fused mode', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.fusedHeadEye),
    _VoiceRule('هجين', VoiceActionType.modeSelect,
        mode: WheelchairControlMode.fusedHeadEye),
  ];
}
