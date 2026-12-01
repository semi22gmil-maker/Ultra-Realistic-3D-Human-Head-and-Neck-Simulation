import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_wheelchair_3d/models/esp32_config.dart';
import 'package:smart_wheelchair_3d/models/head_mesh_model.dart';
import 'package:smart_wheelchair_3d/models/motion_models.dart';
import 'package:smart_wheelchair_3d/services/esp32_transport_service.dart';
import 'package:smart_wheelchair_3d/services/head_kinematics_controller.dart';
import 'package:smart_wheelchair_3d/models/voice_models.dart';
import 'package:smart_wheelchair_3d/services/mlkit_eye_head_tracker.dart';
import 'package:smart_wheelchair_3d/services/voice_command_parser.dart';

void main() {
  group('HeadKinematicsController — Unified Sign Convention & Arbitration', () {
    test('+Pitch produces Forward (F) and -Pitch produces Backward (B) in head_only mode', () {
      final ctrl = HeadKinematicsController();
      ctrl.setControlMode(WheelchairControlMode.headOnly);

      ctrl.setManualHead(pitch: 20.0, roll: 0.0);
      for (int i = 0; i < 60; i++) {
        ctrl.stepAnimation(0.016);
      }
      expect(ctrl.motionData.headCommand, WheelchairCommand.forward);
      expect(ctrl.motionData.command, WheelchairCommand.forward);

      ctrl.setManualHead(pitch: -20.0, roll: 0.0);
      for (int i = 0; i < 60; i++) {
        ctrl.stepAnimation(0.016);
      }
      expect(ctrl.motionData.headCommand, WheelchairCommand.backward);
      expect(ctrl.motionData.command, WheelchairCommand.backward);

      ctrl.dispose();
    });

    test('+Roll produces Right (R) and -Roll produces Left (L)', () {
      final ctrl = HeadKinematicsController();
      ctrl.setControlMode(WheelchairControlMode.headOnly);

      ctrl.setManualHead(pitch: 0.0, roll: 20.0);
      for (int i = 0; i < 60; i++) {
        ctrl.stepAnimation(0.016);
      }
      expect(ctrl.motionData.command, WheelchairCommand.right);

      ctrl.setManualHead(pitch: 0.0, roll: -20.0);
      for (int i = 0; i < 60; i++) {
        ctrl.stepAnimation(0.016);
      }
      expect(ctrl.motionData.command, WheelchairCommand.left);

      ctrl.dispose();
    });

    test('Deadman Brake halts chair when eyes close in eye_only and fused modes', () {
      final ctrl = HeadKinematicsController();
      ctrl.setControlMode(WheelchairControlMode.fusedHeadEye);

      // Head tilting forward + eyes open -> Forward
      ctrl.setManualHead(pitch: 22.0, roll: 0.0);
      for (int i = 0; i < 60; i++) {
        ctrl.stepAnimation(0.016);
      }
      expect(ctrl.motionData.command, WheelchairCommand.forward);

      // Eyes close -> immediate STOP despite head pitch!
      ctrl.setManualEyeGaze(WheelchairCommand.forward, eyeOpen: false);
      expect(ctrl.motionData.command, WheelchairCommand.stop);

      ctrl.dispose();
    });
  });

  group('Esp32TransportService — Differential PWM, Protocols & Parser', () {
    test('Computes differential drive PWM and respects E-STOP', () async {
      final esp = Esp32TransportService();

      await esp.sendManualOverride(WheelchairCommand.forward);
      expect(esp.motorState.command, WheelchairCommand.forward);
      expect(esp.motorState.leftPwm, greaterThan(0));
      expect(esp.motorState.leftPwm, equals(esp.motorState.rightPwm));
      expect(esp.motorState.leftDir, MotorDirection.fwd);
      expect(esp.motorState.rightDir, MotorDirection.fwd);

      await esp.sendManualOverride(WheelchairCommand.right);
      expect(esp.motorState.leftDir, MotorDirection.fwd);
      expect(esp.motorState.rightDir, MotorDirection.rev);
      expect(esp.motorState.leftPwm, greaterThan(esp.motorState.rightPwm));

      await esp.toggleEmergencyStop();
      expect(esp.isEmergencyStop, isTrue);
      expect(esp.motorState.leftPwm, 0);
      expect(esp.motorState.rightPwm, 0);
      expect(esp.motorState.command, WheelchairCommand.stop);

      esp.dispose();
    });

    test('Serializes packets accurately across all 4 protocols', () {
      final esp = Esp32TransportService();
      const state = MotorDriveState(
        command: WheelchairCommand.forward,
        leftPwm: 200,
        rightPwm: 200,
        leftDir: MotorDirection.fwd,
        rightDir: MotorDirection.fwd,
        deadmanActive: false,
        emergencyStop: false,
        safetyReason: '',
        speedPercent: 78,
        timestampMs: 1700000000000,
      );

      expect(
        esp.formatOutboundPayload(state, PacketProtocol.rawChar),
        'F',
      );
      expect(
        esp.formatOutboundPayload(state, PacketProtocol.stringKv),
        'CMD:F,L:200,R:200,B:0\n',
      );
      expect(
        esp.formatOutboundPayload(state, PacketProtocol.json),
        contains('"cmd":"F"'),
      );
      expect(
        esp.formatOutboundPayload(state, PacketProtocol.binaryHex),
        startsWith('0xAA 0x46 0xC8 0xC8 0x00 0x55'),
      );

      esp.dispose();
    });

    test('Parses ESP32 dP/dR/CMD telemetry and JSON strings', () {
      final parsed1 = Esp32TransportService.parseHardwareLine(
        "dP=+18.5 dR=-2.4 | pMag=18.5 rMag=2.4 | CMD='F'",
      );
      expect(parsed1, isNotNull);
      expect(parsed1!.pitch, closeTo(18.5, 0.01));
      expect(parsed1.roll, closeTo(-2.4, 0.01));
      expect(parsed1.command, WheelchairCommand.forward);

      final parsed2 = Esp32TransportService.parseHardwareLine(
        '{"pitch": -16.0, "roll": 1.2, "cmd": "B"}',
      );
      expect(parsed2, isNotNull);
      expect(parsed2!.command, WheelchairCommand.backward);
    });

    test('Generated Arduino sketch has aligned GPIO pins and non-blocking TCP', () {
      final esp = Esp32TransportService();
      final code = esp.generateArduinoCode();
      expect(code, contains('#define PIN_ENA_RIGHT  14'));
      expect(code, contains('#define PIN_ENB_LEFT   12'));
      expect(code, contains('pollTcpNonBlocking()'));
      expect(code, contains('ledcAttach('));
      esp.dispose();
    });
  });

  group('HeadMeshModel — Procedural Fallback Integrity', () {
    test('Procedural anatomical mesh produces valid vertices and triangles', () {
      final mesh = HeadMeshModel.proceduralFallback();
      expect(mesh.vertexCount, greaterThan(100));
      expect(mesh.triangleCount, greaterThan(100));
      expect(mesh.maxDim, greaterThan(1.0));
      for (int i = 0; i < mesh.triangles.length; i++) {
        expect(mesh.triangles[i], inInclusiveRange(0, mesh.vertexCount - 1));
      }
    });
  });

  group('MlKitEyeHeadTracker — Android YUV_420_888 to NV21 & Rotation', () {
    test('Converts padded 3-plane YUV_420_888 into tightly packed NV21', () {
      // 4x2 image with padded yRowStride = 6 and semi-planar uvPixelStride = 2
      final yBytes = Uint8List.fromList([
        10, 20, 30, 40, 0, 0, // row 0 + 2 padding bytes
        50, 60, 70, 80, 0, 0, // row 1 + 2 padding bytes
      ]);
      final uBytes = Uint8List.fromList([100, 99, 110, 99]); // stride=2 -> U=[100, 110]
      final vBytes = Uint8List.fromList([200, 88, 210, 88]); // stride=2 -> V=[200, 210]

      final nv21 = MlKitEyeHeadTracker.convertYuv420PlanesToNv21(
        width: 4,
        height: 2,
        yBytes: yBytes,
        yRowStride: 6,
        yPixelStride: 1,
        uBytes: uBytes,
        uRowStride: 4,
        uPixelStride: 2,
        vBytes: vBytes,
        vRowStride: 4,
        vPixelStride: 2,
      );

      // Total NV21 = 4*2 Y + (4/2)*(2/2)*2 VU = 8 + 4 = 12 bytes
      expect(nv21.length, 12);
      expect(nv21.sublist(0, 8), [10, 20, 30, 40, 50, 60, 70, 80]);
      // Interleaved V, U pairs
      expect(nv21.sublist(8, 12), [200, 100, 210, 110]);
    });

    test('Maps upright ML Kit coordinates back to sensor coordinates accurately', () {
      // Sensor 640x480 rotated 270° CW (front Android camera portrait)
      expect(
        MlKitEyeHeadTracker.unrotateToSensor(0, 0, 640, 480, 270),
        (639, 0),
      );
      expect(
        MlKitEyeHeadTracker.unrotateToSensor(0, 639, 640, 480, 270),
        (0, 0),
      );
      expect(
        MlKitEyeHeadTracker.unrotateToSensor(479, 639, 640, 480, 270),
        (0, 479),
      );
      // 90° CW
      expect(
        MlKitEyeHeadTracker.unrotateToSensor(0, 0, 640, 480, 90),
        (0, 479),
      );
    });

    test('Default fusedHeadEye mode moves 3D head and eye gaze immediately', () {
      final ctrl = HeadKinematicsController();
      expect(ctrl.controlMode, WheelchairControlMode.fusedHeadEye);

      ctrl.ingestTrackingData(
        EyeTrackingData(
          direction: WheelchairCommand.right,
          command: WheelchairCommand.right,
          eyeCommand: WheelchairCommand.right,
          headCommand: WheelchairCommand.forward,
          gazeX: 0.75,
          gazeY: -0.1,
          eyeOpen: true,
          eyeOpenness: 92,
          headPitch: 18.0,
          headRoll: 8.0,
          headYaw: 15.0,
          source: ControlSource.mlKitCamera,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      for (int i = 0; i < 40; i++) {
        ctrl.stepAnimation(0.016);
      }

      expect(ctrl.motionData.pitch, greaterThan(10.0));
      expect(ctrl.smoothGazeX, greaterThan(0.5));
      expect(ctrl.motionData.command, WheelchairCommand.right);
      ctrl.dispose();
    });

    test('Android R8 proguard-rules.pro preserves ML Kit ComponentRegistrars', () {
      final file = File('android/app/proguard-rules.pro');
      expect(file.existsSync(), isTrue);
      final rules = file.readAsStringSync();
      expect(rules, contains('com.google.firebase.components.ComponentRegistrar'));
      expect(rules, contains('public <init>();'));
      expect(rules, contains('-keep class com.google.mlkit.**'));
      expect(rules, contains('-keep class com.google.android.gms.internal.mlkit_vision_face'));
      expect(rules, contains('-keep class com.google_mlkit_commons.**'));
      expect(rules, contains('-keep class com.google_mlkit_face_detection.**'));
    });
  });

  group('VoiceCommandParser — Arabic & English phrase matching', () {
    test('Arabic drive commands map to the correct wheelchair commands', () {
      expect(
        VoiceCommandParser.parse('تقدم للأمام')?.command,
        WheelchairCommand.forward,
      );
      expect(
        VoiceCommandParser.parse('إلى الأمام')?.command,
        WheelchairCommand.forward,
      );
      expect(
        VoiceCommandParser.parse('رجوع للخلف')?.command,
        WheelchairCommand.backward,
      );
      expect(
        VoiceCommandParser.parse('يسار')?.command,
        WheelchairCommand.left,
      );
      expect(
        VoiceCommandParser.parse('يمين')?.command,
        WheelchairCommand.right,
      );
      expect(
        VoiceCommandParser.parse('توقف')?.action,
        VoiceActionType.stop,
      );
    });

    test('Diacritics, tatweel and alef/haa variants are normalized away', () {
      expect(VoiceCommandParser.normalize('أَمَام'), 'امام');
      expect(VoiceCommandParser.normalize('تـقـدم'), 'تقدم');
      expect(VoiceCommandParser.normalize('معايرة'), 'معايره');
      expect(
        VoiceCommandParser.parse('أَمَام')?.command,
        WheelchairCommand.forward,
      );
    });

    test('English drive commands work with the en_US locale', () {
      expect(
        VoiceCommandParser.parse('go forward')?.command,
        WheelchairCommand.forward,
      );
      expect(
        VoiceCommandParser.parse('stop')?.action,
        VoiceActionType.stop,
      );
      expect(
        VoiceCommandParser.parse('turn left')?.command,
        WheelchairCommand.left,
      );
      expect(
        VoiceCommandParser.parse('backward')?.command,
        WheelchairCommand.backward,
      );
    });

    test('Emergency commands beat plain stop and cancel is distinct', () {
      expect(
        VoiceCommandParser.parse('طوارئ')?.action,
        VoiceActionType.emergencyStop,
      );
      expect(
        VoiceCommandParser.parse('إلغاء الطوارئ')?.action,
        VoiceActionType.emergencyClear,
      );
      expect(
        VoiceCommandParser.parse('emergency')?.action,
        VoiceActionType.emergencyStop,
      );
    });

    test('Calibration, reset, speed and mode-switch phrases are supported', () {
      expect(
        VoiceCommandParser.parse('تصفير')?.action,
        VoiceActionType.calibrate,
      );
      expect(
        VoiceCommandParser.parse('توسيط')?.action,
        VoiceActionType.reset,
      );
      expect(
        VoiceCommandParser.parse('أسرع')?.action,
        VoiceActionType.speedUp,
      );
      expect(
        VoiceCommandParser.parse('أبطأ')?.action,
        VoiceActionType.speedDown,
      );
      expect(
        VoiceCommandParser.parse('وضع الصوت')?.mode,
        WheelchairControlMode.voiceOnly,
      );
      expect(
        VoiceCommandParser.parse('الوضع الهجين')?.mode,
        WheelchairControlMode.fusedHeadEye,
      );
    });

    test('Low confidence, wake-word gating and negation never actuate', () {
      expect(
        VoiceCommandParser.parse('تقدم', confidence: 0.2, minConfidence: 0.45),
        isNull,
      );
      // -1 means the platform reported no confidence at all.
      expect(
        VoiceCommandParser.parse('تقدم', confidence: -1)?.command,
        WheelchairCommand.forward,
      );
      expect(
        VoiceCommandParser.parse('تقدم', requireWakeWord: true),
        isNull,
      );
      expect(
        VoiceCommandParser.parse('يا كرسي تقدم', requireWakeWord: true)?.command,
        WheelchairCommand.forward,
      );
      expect(VoiceCommandParser.parse('لا توقف'), isNull);
      expect(VoiceCommandParser.parse('الطقس جميل اليوم'), isNull);
    });
  });

  group('Voice control — kinematics arbitration & safety timeout', () {
    test('voice_only mode drives the chair and expires after the TTL', () {
      final ctrl = HeadKinematicsController();
      ctrl.setControlMode(WheelchairControlMode.voiceOnly);
      final now = DateTime.now().millisecondsSinceEpoch;

      ctrl.setVoiceCommand(
        WheelchairCommand.forward,
        ttlMs: 1500,
        timestampMs: now,
      );
      expect(ctrl.motionData.command, WheelchairCommand.forward);
      expect(ctrl.motionData.voiceActive, isTrue);
      expect(ctrl.motionData.source, ControlSource.voice);

      ctrl.stepAnimation(0.016);
      expect(ctrl.motionData.command, WheelchairCommand.forward);

      // Simulate a dropped microphone: the command is older than its TTL.
      ctrl.setVoiceCommand(
        WheelchairCommand.forward,
        ttlMs: 1500,
        timestampMs: now - 5000,
      );
      expect(ctrl.motionData.command, WheelchairCommand.stop);
      expect(ctrl.motionData.voiceActive, isFalse);

      ctrl.dispose();
    });

    test('spoken stop overrides eye/head control, drive does not hijack it', () {
      final ctrl = HeadKinematicsController();
      ctrl.setControlMode(WheelchairControlMode.fusedHeadEye);
      ctrl.setManualHead(pitch: 22.0, roll: 0.0);
      for (int i = 0; i < 60; i++) {
        ctrl.stepAnimation(0.016);
      }
      expect(ctrl.motionData.command, WheelchairCommand.forward);

      final now = DateTime.now().millisecondsSinceEpoch;
      ctrl.setVoiceCommand(
        WheelchairCommand.stop,
        ttlMs: 1500,
        timestampMs: now,
      );
      expect(ctrl.motionData.command, WheelchairCommand.stop);

      ctrl.setVoiceCommand(
        WheelchairCommand.left,
        ttlMs: 1500,
        timestampMs: now,
      );
      expect(ctrl.motionData.command, isNot(WheelchairCommand.left));

      ctrl.dispose();
    });

    test('voice_only mode is parsed from the API value', () {
      expect(
        WheelchairControlMode.fromApi('voice_only'),
        WheelchairControlMode.voiceOnly,
      );
    });

    test('VoiceControlSettings survives a JSON round-trip', () {
      const settings = VoiceControlSettings(
        language: VoiceLanguage.english,
        continuousListening: false,
        requireWakeWord: true,
        minConfidence: 0.62,
        commandTtlMs: 2200,
        onDeviceOnly: true,
      );
      final restored = VoiceControlSettings.fromJson(settings.toJson());
      expect(restored.language, VoiceLanguage.english);
      expect(restored.continuousListening, isFalse);
      expect(restored.requireWakeWord, isTrue);
      expect(restored.minConfidence, closeTo(0.62, 0.001));
      expect(restored.commandTtlMs, 2200);
      expect(restored.onDeviceOnly, isTrue);
      expect(restored.wakeWords, VoiceControlSettings.defaultWakeWords);
    });

    test('Android & iOS declare the microphone / speech permissions', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android.permission.RECORD_AUDIO'));
      expect(manifest, contains('android.speech.RecognitionService'));

      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('NSSpeechRecognitionUsageDescription'));
      expect(plist, contains('NSMicrophoneUsageDescription'));

      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('speech_to_text'));
    });
  });

}
