import 'motion_models.dart';

/// Languages supported by the on-device / online speech recognition engine.
enum VoiceLanguage {
  arabic('ar_SA', 'العربية', 'AR'),
  english('en_US', 'English', 'EN');

  const VoiceLanguage(this.localeId, this.label, this.badge);

  final String localeId;
  final String label;
  final String badge;

  static VoiceLanguage fromName(String? name) {
    for (final lang in VoiceLanguage.values) {
      if (lang.name == name) return lang;
    }
    return VoiceLanguage.arabic;
  }
}

/// What a recognized phrase should do — decoded purely from the transcript.
enum VoiceActionType {
  drive('حرف قيادة'),
  stop('توقف'),
  emergencyStop('طوارئ'),
  emergencyClear('إلغاء الطوارئ'),
  calibrate('تصفير'),
  reset('توسيط'),
  speedUp('زيادة السرعة'),
  speedDown('تقليل السرعة'),
  modeSelect('تغيير الوضع'),
  autopilotToggle('القيادة التلقائية');

  const VoiceActionType(this.arLabel);
  final String arLabel;

  bool get isSafety =>
      this == VoiceActionType.stop ||
      this == VoiceActionType.emergencyStop ||
      this == VoiceActionType.emergencyClear;
}

/// A successfully matched voice command with full traceability.
class VoiceParseResult {
  const VoiceParseResult({
    required this.action,
    this.command = WheelchairCommand.stop,
    this.mode,
    required this.matchedPhrase,
    required this.rawTranscript,
    required this.normalizedTranscript,
    required this.confidence,
  });

  final VoiceActionType action;
  final WheelchairCommand command;
  final WheelchairControlMode? mode;
  final String matchedPhrase;
  final String rawTranscript;
  final String normalizedTranscript;
  final double confidence;

  bool get isSafety => action.isSafety;

  String get summary {
    switch (action) {
      case VoiceActionType.drive:
        return 'قيادة: ${command.arLabel}';
      case VoiceActionType.stop:
        return 'توقف فوري (S)';
      case VoiceActionType.emergencyStop:
        return 'تفعيل الطوارئ (E-STOP)';
      case VoiceActionType.emergencyClear:
        return 'إلغاء حالة الطوارئ';
      case VoiceActionType.calibrate:
        return 'تصفير الوضع المرجعي';
      case VoiceActionType.reset:
        return 'توسيط وإعادة الضبط';
      case VoiceActionType.speedUp:
        return 'زيادة السرعة القصوى';
      case VoiceActionType.speedDown:
        return 'تقليل السرعة القصوى';
      case VoiceActionType.modeSelect:
        return 'الوضع: ${mode?.arLabel ?? ''}';
      case VoiceActionType.autopilotToggle:
        return 'تبديل القيادة التلقائية';
    }
  }
}

/// Persisted voice-control preferences.
class VoiceControlSettings {
  const VoiceControlSettings({
    this.language = VoiceLanguage.arabic,
    this.continuousListening = true,
    this.requireWakeWord = false,
    this.wakeWords = defaultWakeWords,
    this.minConfidence = 0.45,
    this.commandTtlMs = 1600,
    this.onDeviceOnly = false,
  });

  static const List<String> defaultWakeWords = <String>[
    'يا كرسي',
    'كرسي',
    'wheelchair',
    'chair',
  ];

  final VoiceLanguage language;
  final bool continuousListening;
  final bool requireWakeWord;
  final List<String> wakeWords;
  final double minConfidence;

  /// How long a spoken drive command stays valid before the safety timeout
  /// automatically returns the chair to STOP.
  final int commandTtlMs;

  /// Prefer fully offline recognition (`onDevice: true`).
  final bool onDeviceOnly;

  String get wakeWordLabel => wakeWords.isEmpty ? '' : wakeWords.first;

  VoiceControlSettings copyWith({
    VoiceLanguage? language,
    bool? continuousListening,
    bool? requireWakeWord,
    List<String>? wakeWords,
    double? minConfidence,
    int? commandTtlMs,
    bool? onDeviceOnly,
  }) {
    return VoiceControlSettings(
      language: language ?? this.language,
      continuousListening: continuousListening ?? this.continuousListening,
      requireWakeWord: requireWakeWord ?? this.requireWakeWord,
      wakeWords: wakeWords ?? this.wakeWords,
      minConfidence: minConfidence ?? this.minConfidence,
      commandTtlMs: commandTtlMs ?? this.commandTtlMs,
      onDeviceOnly: onDeviceOnly ?? this.onDeviceOnly,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'language': language.name,
        'continuousListening': continuousListening,
        'requireWakeWord': requireWakeWord,
        'wakeWords': wakeWords,
        'minConfidence': minConfidence,
        'commandTtlMs': commandTtlMs,
        'onDeviceOnly': onDeviceOnly,
      };

  factory VoiceControlSettings.fromJson(Map<String, dynamic> json) {
    const fallback = VoiceControlSettings();
    final rawWake = json['wakeWords'];
    return VoiceControlSettings(
      language: VoiceLanguage.fromName(json['language']?.toString()),
      continuousListening: json['continuousListening'] is bool
          ? json['continuousListening'] as bool
          : fallback.continuousListening,
      requireWakeWord: json['requireWakeWord'] is bool
          ? json['requireWakeWord'] as bool
          : fallback.requireWakeWord,
      wakeWords: rawWake is List
          ? rawWake.map((e) => e.toString()).toList(growable: false)
          : fallback.wakeWords,
      minConfidence: (json['minConfidence'] as num?)?.toDouble().clamp(0.0, 1.0) ??
          fallback.minConfidence,
      commandTtlMs:
          (json['commandTtlMs'] as num?)?.toInt().clamp(400, 5000) ??
              fallback.commandTtlMs,
      onDeviceOnly: json['onDeviceOnly'] is bool
          ? json['onDeviceOnly'] as bool
          : fallback.onDeviceOnly,
    );
  }
}

/// One entry in the on-screen voice audit log.
class VoiceEvent {
  const VoiceEvent({
    required this.id,
    required this.timestamp,
    required this.rawTranscript,
    required this.matchedPhrase,
    required this.label,
    required this.accepted,
    required this.reason,
    required this.confidence,
  });

  final String id;
  final String timestamp;
  final String rawTranscript;
  final String matchedPhrase;
  final String label;
  final bool accepted;
  final String reason;
  final double confidence;
}
