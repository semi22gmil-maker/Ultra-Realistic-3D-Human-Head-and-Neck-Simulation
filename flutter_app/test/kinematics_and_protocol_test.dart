import 'package:flutter_test/flutter_test.dart';
import 'package:smart_wheelchair_3d/models/esp32_config.dart';
import 'package:smart_wheelchair_3d/models/head_mesh_model.dart';
import 'package:smart_wheelchair_3d/models/motion_models.dart';
import 'package:smart_wheelchair_3d/services/esp32_transport_service.dart';
import 'package:smart_wheelchair_3d/services/head_kinematics_controller.dart';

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
}
