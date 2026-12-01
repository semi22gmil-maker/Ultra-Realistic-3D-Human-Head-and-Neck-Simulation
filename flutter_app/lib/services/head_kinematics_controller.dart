import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../models/motion_models.dart';
import '../models/simulation_config.dart';

class HeadKinematicsController extends ChangeNotifier {
  double _currentPitch = 0.0;
  double _currentRoll = 0.0;
  double _currentYaw = 0.0;

  double _targetPitch = 0.0;
  double _targetRoll = 0.0;
  double _targetYaw = 0.0;

  double _currentGazeX = 0.0;
  double _currentGazeY = 0.0;

  CalibrationOffset _calibration = const CalibrationOffset();
  SimulationConfig _config = const SimulationConfig();
  WheelchairControlMode _controlMode = WheelchairControlMode.fusedHeadEye;
  ControlSource _source = ControlSource.manual;
  EyeTrackingData _latestEyeData = EyeTrackingData.initial();

  WheelchairCommand _effectiveCommand = WheelchairCommand.stop;
  WheelchairCommand _headCommand = WheelchairCommand.stop;
  WheelchairCommand _eyeCommand = WheelchairCommand.stop;
  WheelchairCommand _voiceCommand = WheelchairCommand.stop;

  bool _voiceLatched = false;
  bool _voiceActive = false;
  int _voiceCommandAtMs = 0;
  int _voiceTtlMs = 1600;

  Timer? _autopilotTimer;
  double _autopilotTime = 0.0;

  final List<CommandAuditEntry> _auditLogs = <CommandAuditEntry>[];
  static const int _maxAuditLogs = 40;

  MotionData get motionData => MotionData(
        pitch: _currentPitch,
        roll: _currentRoll,
        yaw: _currentYaw,
        rawPitch: _targetPitch,
        rawRoll: _targetRoll,
        rawYaw: _targetYaw,
        command: _effectiveCommand,
        headCommand: _headCommand,
        eyeCommand: _eyeCommand,
        voiceCommand: voiceCommand,
        voiceActive: _voiceActive,
        controlMode: _controlMode,
        source: _source,
        eyeData: _latestEyeData,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );

  SimulationConfig get config => _config;
  WheelchairControlMode get controlMode => _controlMode;
  ControlSource get source => _source;
  bool get isAutopilotRunning => _autopilotTimer != null;
  double get smoothGazeX => _currentGazeX;
  double get smoothGazeY => _currentGazeY;
  bool get isVoiceCommandActive => _voiceActive;
  int get voiceCommandTtlMs => _voiceTtlMs;

  /// The currently valid spoken command (STOP when expired or never spoken).
  WheelchairCommand get voiceCommand =>
      _voiceActive ? _voiceCommand : WheelchairCommand.stop;

  List<CommandAuditEntry> get auditLogs => List.unmodifiable(_auditLogs);

  /// Registers a freshly recognized spoken command with an automatic
  /// safety expiry ([ttlMs]) so a dropped microphone can never leave the
  /// chair driving on a stale command.
  void setVoiceCommand(
    WheelchairCommand command, {
    int ttlMs = 1600,
    int? timestampMs,
  }) {
    if (_autopilotTimer != null) stopAutopilot();
    _voiceCommand = command;
    _voiceTtlMs = ttlMs.clamp(300, 10000);
    _voiceCommandAtMs = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    _voiceLatched = true;
    _voiceActive = command != WheelchairCommand.stop;
    if (_voiceActive) _source = ControlSource.voice;
    _evaluateCommands();
    notifyListeners();
  }

  /// Immediately drops any spoken command (used on disconnect / E-STOP).
  void clearVoiceCommand() {
    _voiceCommand = WheelchairCommand.stop;
    _voiceLatched = false;
    _voiceActive = false;
    _evaluateCommands();
    notifyListeners();
  }

  void updateConfig(SimulationConfig updated) {
    _config = updated;
    _evaluateCommands();
    notifyListeners();
  }

  void setControlMode(WheelchairControlMode mode) {
    if (_controlMode == mode) return;
    _controlMode = mode;
    if ((mode == WheelchairControlMode.eyeOnly ||
            mode == WheelchairControlMode.voiceOnly) &&
        (_source == ControlSource.mlKitCamera ||
            _source == ControlSource.remotePython)) {
      _targetPitch = 0.0;
      _targetRoll = 0.0;
      _targetYaw = 0.0;
    }
    _evaluateCommands();
    notifyListeners();
  }

  /// Manual head slider control
  void setManualHead({double? pitch, double? roll, double? yaw}) {
    if (_autopilotTimer != null) stopAutopilot();
    _source = ControlSource.manual;
    if (pitch != null) _targetPitch = pitch;
    if (roll != null) _targetRoll = roll;
    if (yaw != null) _targetYaw = yaw;
    _evaluateCommands();
    notifyListeners();
  }

  /// Manual eye gaze test pad (independent from head angles)
  void setManualEyeGaze(
    WheelchairCommand direction, {
    double? gazeX,
    double? gazeY,
    bool eyeOpen = true,
    int? eyeOpenness,
  }) {
    double gx = gazeX ?? 0.0;
    double gy = gazeY ?? 0.0;

    if (gazeX == null && gazeY == null) {
      switch (direction) {
        case WheelchairCommand.forward:
          gy = -0.85;
          break;
        case WheelchairCommand.backward:
          gy = 0.85;
          break;
        case WheelchairCommand.left:
          gx = -0.85;
          break;
        case WheelchairCommand.right:
          gx = 0.85;
          break;
        case WheelchairCommand.stop:
          gx = 0.0;
          gy = 0.0;
          break;
      }
    }

    final resolvedCmd = eyeOpen ? direction : WheelchairCommand.stop;
    _latestEyeData = EyeTrackingData(
      direction: resolvedCmd,
      command: resolvedCmd,
      eyeCommand: resolvedCmd,
      headCommand: _headCommand,
      gazeX: gx.clamp(-1.0, 1.0),
      gazeY: gy.clamp(-1.0, 1.0),
      eyeOpen: eyeOpen,
      eyeOpenness: eyeOpenness ?? (eyeOpen ? 100 : 0),
      headPitch: _currentPitch,
      headRoll: _currentRoll,
      headYaw: _currentYaw,
      controlMode: _controlMode,
      source: ControlSource.manual,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );

    _evaluateCommands();
    notifyListeners();
  }

  /// Ingest live tracking sample from On-Device ML Kit Camera or Remote Python SSE
  void ingestTrackingData(EyeTrackingData data) {
    if (_autopilotTimer != null) stopAutopilot();

    _latestEyeData = data;
    _source = data.source;

    // In eyeOnly mode, keep the 3D head centered so eye gaze is 100% isolated
    if (_controlMode != WheelchairControlMode.eyeOnly) {
      final calPitch = data.headPitch - _calibration.pitchOffset;
      final calRoll = data.headRoll - _calibration.rollOffset;
      final calYaw = data.headYaw - _calibration.yawOffset;

      _targetPitch = calPitch * _config.sensitivity;
      _targetRoll = calRoll * _config.sensitivity;
      _targetYaw = calYaw * _config.sensitivity;
    } else {
      _targetPitch = 0.0;
      _targetRoll = 0.0;
      _targetYaw = 0.0;
    }

    _evaluateCommands();
    notifyListeners();
  }

  /// Calibrate current posture as neutral 0° reference
  void calibrateZero() {
    _calibration = CalibrationOffset(
      pitchOffset: _calibration.pitchOffset + _targetPitch,
      rollOffset: _calibration.rollOffset + _targetRoll,
      yawOffset: _calibration.yawOffset + _targetYaw,
    );
    _targetPitch = 0.0;
    _targetRoll = 0.0;
    _targetYaw = 0.0;
    _currentPitch = 0.0;
    _currentRoll = 0.0;
    _currentYaw = 0.0;
    _evaluateCommands();
    notifyListeners();
  }

  /// Reset calibration, head angles, and eye gaze to neutral center
  void resetToNeutral() {
    stopAutopilot();
    _calibration = const CalibrationOffset();
    _targetPitch = 0.0;
    _targetRoll = 0.0;
    _targetYaw = 0.0;
    _currentPitch = 0.0;
    _currentRoll = 0.0;
    _currentYaw = 0.0;
    _currentGazeX = 0.0;
    _currentGazeY = 0.0;
    _source = ControlSource.manual;
    _voiceCommand = WheelchairCommand.stop;
    _voiceLatched = false;
    _voiceActive = false;
    _latestEyeData = EyeTrackingData.initial();
    _evaluateCommands();
    notifyListeners();
  }

  void toggleAutopilot() {
    if (isAutopilotRunning) {
      stopAutopilot();
    } else {
      startAutopilot();
    }
  }

  void startAutopilot() {
    stopAutopilot();
    _source = ControlSource.autopilot;
    _autopilotTime = 0.0;
    _autopilotTimer = Timer.periodic(const Duration(milliseconds: 25), (_) {
      _autopilotTime += 0.035;
      final t = _autopilotTime;
      _targetPitch = math.sin(t * 0.9) * 22.0;
      _targetRoll = math.cos(t * 0.7) * 16.0;
      _targetYaw = math.sin(t * 0.45) * 28.0;

      final gx = math.sin(t * 1.1) * 0.75;
      final gy = math.cos(t * 0.8) * 0.65;
      WheelchairCommand eyeDir = WheelchairCommand.stop;
      if (gx.abs() > 0.35 || gy.abs() > 0.35) {
        if (gx.abs() >= gy.abs()) {
          eyeDir = gx > 0 ? WheelchairCommand.right : WheelchairCommand.left;
        } else {
          eyeDir = gy < 0 ? WheelchairCommand.forward : WheelchairCommand.backward;
        }
      }

      _latestEyeData = EyeTrackingData(
        direction: eyeDir,
        command: eyeDir,
        eyeCommand: eyeDir,
        headCommand: _headCommand,
        gazeX: gx,
        gazeY: gy,
        eyeOpen: true,
        eyeOpenness: 95,
        headPitch: _targetPitch,
        headRoll: _targetRoll,
        headYaw: _targetYaw,
        controlMode: _controlMode,
        source: ControlSource.autopilot,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );
      _evaluateCommands();
      notifyListeners();
    });
    notifyListeners();
  }

  void stopAutopilot() {
    _autopilotTimer?.cancel();
    _autopilotTimer = null;
    if (_source == ControlSource.autopilot) {
      _source = ControlSource.manual;
    }
    notifyListeners();
  }

  /// Advance smooth kinematics each animation frame (deltaSeconds ~ 0.016s)
  bool stepAnimation(double deltaSeconds) {
    final dt = deltaSeconds.clamp(0.001, 0.1);
    final clampedPitch = _targetPitch.clamp(_config.pitchMin, _config.pitchMax);
    final clampedRoll = _targetRoll.clamp(_config.rollMin, _config.rollMax);
    final clampedYaw = _targetYaw.clamp(_config.yawMin, _config.yawMax);

    final factor = 1.0 - math.exp(-_config.smoothing * 40.0 * dt);
    final eyeFactor = (dt * 20.0).clamp(0.0, 0.95);

    final prevPitch = _currentPitch;
    final prevRoll = _currentRoll;
    final prevYaw = _currentYaw;
    final prevGx = _currentGazeX;
    final prevGy = _currentGazeY;

    _currentPitch += (clampedPitch - _currentPitch) * factor;
    _currentRoll += (clampedRoll - _currentRoll) * factor;
    _currentYaw += (clampedYaw - _currentYaw) * factor;
    _currentGazeX += (_latestEyeData.gazeX - _currentGazeX) * eyeFactor;
    _currentGazeY += (_latestEyeData.gazeY - _currentGazeY) * eyeFactor;

    final moved = (_currentPitch - prevPitch).abs() > 0.01 ||
        (_currentRoll - prevRoll).abs() > 0.01 ||
        (_currentYaw - prevYaw).abs() > 0.01 ||
        (_currentGazeX - prevGx).abs() > 0.002 ||
        (_currentGazeY - prevGy).abs() > 0.002;

    final prevCmd = _effectiveCommand;
    _evaluateCommands();

    if (moved || prevCmd != _effectiveCommand) {
      notifyListeners();
      return true;
    }
    return false;
  }

  void _evaluateCommands() {
    final prevEffective = _effectiveCommand;

    // 0. Expire stale spoken commands (safety timeout, never latch forever)
    if (_voiceLatched) {
      final ageMs = DateTime.now().millisecondsSinceEpoch - _voiceCommandAtMs;
      final fresh = ageMs >= 0 && ageMs <= _voiceTtlMs;
      _voiceActive = fresh && _voiceCommand != WheelchairCommand.stop;
      if (!fresh) _voiceLatched = false;
    } else {
      _voiceActive = false;
    }
    final vCmd = _voiceActive ? _voiceCommand : WheelchairCommand.stop;

    // 1. Evaluate independent Head Command (+Pitch = Forward, +Roll = Right)
    final p = _currentPitch;
    final r = _currentRoll;
    final thresh = _config.threshold;
    final deadband = _config.deadband;

    WheelchairCommand hCmd = WheelchairCommand.stop;
    if (p.abs() > deadband || r.abs() > deadband) {
      if (p.abs() >= r.abs()) {
        if (p >= thresh) {
          hCmd = WheelchairCommand.forward;
        } else if (p <= -thresh) {
          hCmd = WheelchairCommand.backward;
        }
      } else {
        if (r <= -thresh) {
          hCmd = WheelchairCommand.left;
        } else if (r >= thresh) {
          hCmd = WheelchairCommand.right;
        }
      }
    }
    _headCommand = hCmd;

    // 2. Evaluate independent Eye Command with Biometric Deadman Brake
    final eCmd = _latestEyeData.eyeOpen
        ? _latestEyeData.eyeCommand
        : WheelchairCommand.stop;
    _eyeCommand = eCmd;

    // 3. Arbitrate Effective Wheelchair Command according to Control Mode
    WheelchairCommand base = WheelchairCommand.stop;
    switch (_controlMode) {
      case WheelchairControlMode.eyeOnly:
        base = eCmd;
        break;
      case WheelchairControlMode.headOnly:
        base = hCmd;
        break;
      case WheelchairControlMode.fusedHeadEye:
        if (!_latestEyeData.eyeOpen) {
          base = WheelchairCommand.stop;
        } else {
          base = eCmd != WheelchairCommand.stop ? eCmd : hCmd;
        }
        break;
      case WheelchairControlMode.voiceOnly:
        base = vCmd;
        break;
    }

    // 4. A spoken STOP / E-STOP always overrides every other control mode.
    if (_controlMode != WheelchairControlMode.voiceOnly &&
        _voiceLatched &&
        _voiceCommand == WheelchairCommand.stop) {
      base = WheelchairCommand.stop;
    }

    _effectiveCommand = base;

    if (_effectiveCommand != prevEffective) {
      _appendAuditEntry();
    }
  }

  void _appendAuditEntry() {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    _auditLogs.insert(
      0,
      CommandAuditEntry(
        id: '${now.microsecondsSinceEpoch}',
        timestamp: ts,
        command: _effectiveCommand,
        sourceLabel: _controlMode.arLabel,
        detail:
            'العين:${_eyeCommand.code} | الرأس:P=${_currentPitch.toStringAsFixed(1)}° (${_headCommand.code})'
            '${_voiceActive ? ' | صوت:${_voiceCommand.code}' : ''}',
      ),
    );
    if (_auditLogs.length > _maxAuditLogs) {
      _auditLogs.removeLast();
    }
  }

  @override
  void dispose() {
    _autopilotTimer?.cancel();
    super.dispose();
  }
}
