enum WheelchairCommand {
  forward('F', 'Forward', 'تقدم للأمام (FORWARD)'),
  backward('B', 'Backward', 'رجوع للخلف (BACKWARD)'),
  left('L', 'Left', 'انعطاف لليسار (LEFT)'),
  right('R', 'Right', 'انعطاف لليمين (RIGHT)'),
  stop('S', 'Stop', 'توقف حيادي (STOP)');

  const WheelchairCommand(this.code, this.enLabel, this.arLabel);

  final String code;
  final String enLabel;
  final String arLabel;

  static WheelchairCommand fromCode(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'F':
      case 'FORWARD':
        return WheelchairCommand.forward;
      case 'B':
      case 'BACKWARD':
        return WheelchairCommand.backward;
      case 'L':
      case 'LEFT':
        return WheelchairCommand.left;
      case 'R':
      case 'RIGHT':
        return WheelchairCommand.right;
      default:
        return WheelchairCommand.stop;
    }
  }
}

enum WheelchairControlMode {
  eyeOnly('eye_only', 'بؤبؤ العين فقط'),
  headOnly('head_only', 'حركة الرأس فقط'),
  fusedHeadEye('fused_head_eye', 'هجين (رأس + عين)'),
  voiceOnly('voice_only', 'الأوامر الصوتية فقط');

  const WheelchairControlMode(this.apiValue, this.arLabel);

  final String apiValue;
  final String arLabel;

  bool get isVoiceDriven => this == WheelchairControlMode.voiceOnly;

  static WheelchairControlMode fromApi(String? value) {
    switch (value) {
      case 'head_only':
        return WheelchairControlMode.headOnly;
      case 'fused_head_eye':
        return WheelchairControlMode.fusedHeadEye;
      case 'voice_only':
        return WheelchairControlMode.voiceOnly;
      case 'eye_only':
      default:
        return WheelchairControlMode.eyeOnly;
    }
  }
}

enum ControlSource {
  manual('التحكم اليدوي'),
  mlKitCamera('كاميرا الهاتف (ML Kit AI)'),
  remotePython('سيرفر بايثون (OpenCV SSE)'),
  autopilot('دورة الاختبار التلقائي'),
  voice('التحكم الصوتي');

  const ControlSource(this.arLabel);
  final String arLabel;
}

enum MotorDirection {
  fwd('FWD', 'أمام ⟳'),
  rev('REV', 'عكسي ⟲'),
  brake('BRAKE', 'فرملة STOP');

  const MotorDirection(this.code, this.arLabel);
  final String code;
  final String arLabel;
}

class EyeTrackingData {
  const EyeTrackingData({
    this.direction = WheelchairCommand.stop,
    this.command = WheelchairCommand.stop,
    this.eyeCommand = WheelchairCommand.stop,
    this.headCommand = WheelchairCommand.stop,
    this.gazeX = 0.0,
    this.gazeY = 0.0,
    this.eyeOpen = true,
    this.eyeOpenness = 100,
    this.headPitch = 0.0,
    this.headRoll = 0.0,
    this.headYaw = 0.0,
    this.controlMode = WheelchairControlMode.eyeOnly,
    this.source = ControlSource.manual,
    required this.timestampMs,
  });

  final WheelchairCommand direction;
  final WheelchairCommand command;
  final WheelchairCommand eyeCommand;
  final WheelchairCommand headCommand;
  final double gazeX; // -1.0 (left) to +1.0 (right)
  final double gazeY; // -1.0 (up/forward) to +1.0 (down/backward)
  final bool eyeOpen;
  final int eyeOpenness; // 0 to 100%
  final double headPitch;
  final double headRoll;
  final double headYaw;
  final WheelchairControlMode controlMode;
  final ControlSource source;
  final int timestampMs;

  factory EyeTrackingData.initial() => EyeTrackingData(
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );

  factory EyeTrackingData.fromServerJson(Map<String, dynamic> json) {
    final dir = WheelchairCommand.fromCode(json['direction']?.toString());
    final eyeOpen = json['eyeOpen'] is bool ? json['eyeOpen'] as bool : true;
    final openness = (json['eyeOpenness'] as num?)?.toInt().clamp(0, 100) ??
        (eyeOpen ? 100 : 0);
    final eyeCmd = eyeOpen
        ? WheelchairCommand.fromCode(json['eyeCommand']?.toString() ?? dir.code)
        : WheelchairCommand.stop;
    final headCmd = WheelchairCommand.fromCode(json['headCommand']?.toString());
    final mode = WheelchairControlMode.fromApi(json['controlMode']?.toString());
    final effectiveCmd =
        WheelchairCommand.fromCode(json['command']?.toString() ?? eyeCmd.code);

    return EyeTrackingData(
      direction: dir,
      command: effectiveCmd,
      eyeCommand: eyeCmd,
      headCommand: headCmd,
      gazeX: ((json['gazeX'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
      gazeY: ((json['gazeY'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
      eyeOpen: eyeOpen,
      eyeOpenness: openness,
      headPitch:
          ((json['headPitch'] as num?)?.toDouble() ?? 0.0).clamp(-50.0, 50.0),
      headRoll:
          ((json['headRoll'] as num?)?.toDouble() ?? 0.0).clamp(-45.0, 45.0),
      headYaw:
          ((json['headYaw'] as num?)?.toDouble() ?? 0.0).clamp(-60.0, 60.0),
      controlMode: mode,
      source: ControlSource.remotePython,
      timestampMs: (json['timestamp'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toServerJson() => {
        'direction': direction.enLabel,
        'command': command.code,
        'eyeCommand': eyeCommand.code,
        'headCommand': headCommand.code,
        'gazeX': double.parse(gazeX.toStringAsFixed(3)),
        'gazeY': double.parse(gazeY.toStringAsFixed(3)),
        'eyeOpen': eyeOpen,
        'eyeOpenness': eyeOpenness,
        'headPitch': double.parse(headPitch.toStringAsFixed(2)),
        'headRoll': double.parse(headRoll.toStringAsFixed(2)),
        'headYaw': double.parse(headYaw.toStringAsFixed(2)),
        'controlMode': controlMode.apiValue,
        'timestamp': timestampMs,
      };
}

class MotionData {
  const MotionData({
    this.pitch = 0.0,
    this.roll = 0.0,
    this.yaw = 0.0,
    this.rawPitch = 0.0,
    this.rawRoll = 0.0,
    this.rawYaw = 0.0,
    this.command = WheelchairCommand.stop,
    this.headCommand = WheelchairCommand.stop,
    this.eyeCommand = WheelchairCommand.stop,
    this.voiceCommand = WheelchairCommand.stop,
    this.voiceActive = false,
    this.controlMode = WheelchairControlMode.eyeOnly,
    this.source = ControlSource.manual,
    required this.eyeData,
    required this.timestampMs,
  });

  final double pitch; // + forward/down, - backward/up
  final double roll;  // + right tilt, - left tilt
  final double yaw;   // + turn right, - turn left
  final double rawPitch;
  final double rawRoll;
  final double rawYaw;
  final WheelchairCommand command;
  final WheelchairCommand headCommand;
  final WheelchairCommand eyeCommand;
  final WheelchairCommand voiceCommand;
  final bool voiceActive;
  final WheelchairControlMode controlMode;
  final ControlSource source;
  final EyeTrackingData eyeData;
  final int timestampMs;

  double get pitchMag => pitch.abs();
  double get rollMag => roll.abs();

  factory MotionData.initial() => MotionData(
        eyeData: EyeTrackingData.initial(),
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );
}

class MotorDriveState {
  const MotorDriveState({
    this.command = WheelchairCommand.stop,
    this.leftPwm = 0,
    this.rightPwm = 0,
    this.leftDir = MotorDirection.brake,
    this.rightDir = MotorDirection.brake,
    this.deadmanActive = false,
    this.emergencyStop = false,
    this.safetyReason = '',
    this.speedPercent = 0,
    required this.timestampMs,
  });

  final WheelchairCommand command;
  final int leftPwm;
  final int rightPwm;
  final MotorDirection leftDir;
  final MotorDirection rightDir;
  final bool deadmanActive;
  final bool emergencyStop;
  final String safetyReason;
  final int speedPercent;
  final int timestampMs;

  double get estimatedLeftVolts => (leftPwm / 255.0) * 24.0;
  double get estimatedRightVolts => (rightPwm / 255.0) * 24.0;

  factory MotorDriveState.stopped({
    bool deadmanActive = false,
    bool emergencyStop = false,
    String safetyReason = '',
  }) =>
      MotorDriveState(
        deadmanActive: deadmanActive,
        emergencyStop: emergencyStop,
        safetyReason: safetyReason,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );
}

class CommandAuditEntry {
  const CommandAuditEntry({
    required this.id,
    required this.timestamp,
    required this.command,
    required this.sourceLabel,
    required this.detail,
  });

  final String id;
  final String timestamp;
  final WheelchairCommand command;
  final String sourceLabel;
  final String detail;
}
