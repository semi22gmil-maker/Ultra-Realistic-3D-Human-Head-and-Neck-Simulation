import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../models/motion_models.dart';
import '../models/voice_models.dart';
import '../services/esp32_transport_service.dart';
import '../services/head_kinematics_controller.dart';
import '../services/mlkit_eye_head_tracker.dart';
import '../services/remote_server_sync_service.dart';
import '../services/voice_command_service.dart';
import '../widgets/camera_pip_overlay.dart';
import '../widgets/control_dock_sheet.dart';
import '../widgets/head_3d_viewport.dart';
import 'esp32_config_screen.dart';
import 'blackbox_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _fps = 60;
  int _meshTriangles = 0;

  late final HeadKinematicsController _headController;
  late final Esp32TransportService _esp32Service;
  late final VoiceCommandService _voiceService;

  @override
  void initState() {
    super.initState();
    _headController = context.read<HeadKinematicsController>();
    _esp32Service = context.read<Esp32TransportService>();
    _voiceService = context.read<VoiceCommandService>();
    _headController.addListener(_syncMotionToEsp32);
    _voiceService.onCommand = _applyVoiceCommand;
  }

  void _syncMotionToEsp32() {
    _esp32Service.updateFromMotion(_headController.motionData);
  }

  /// Routes a decoded spoken command into the kinematics / ESP32 controllers.
  void _applyVoiceCommand(VoiceParseResult result) {
    final ttl = _voiceService.settings.commandTtlMs;
    switch (result.action) {
      case VoiceActionType.drive:
      case VoiceActionType.stop:
        _headController.setVoiceCommand(result.command, ttlMs: ttl);
        break;
      case VoiceActionType.emergencyStop:
        _headController.setVoiceCommand(WheelchairCommand.stop, ttlMs: ttl);
        if (!_esp32Service.isEmergencyStop) {
          unawaited(_esp32Service.toggleEmergencyStop());
        }
        break;
      case VoiceActionType.emergencyClear:
        if (_esp32Service.isEmergencyStop) {
          unawaited(_esp32Service.toggleEmergencyStop());
        }
        break;
      case VoiceActionType.calibrate:
        _headController.calibrateZero();
        break;
      case VoiceActionType.reset:
        _headController.resetToNeutral();
        break;
      case VoiceActionType.speedUp:
        final faster =
            ((_esp32Service.config.maxSpeedPercent + 10).clamp(20, 100)).toInt();
        unawaited(
          _esp32Service.updateConfig(
            _esp32Service.config.copyWith(maxSpeedPercent: faster),
          ),
        );
        break;
      case VoiceActionType.speedDown:
        final slower =
            ((_esp32Service.config.maxSpeedPercent - 10).clamp(20, 100)).toInt();
        unawaited(
          _esp32Service.updateConfig(
            _esp32Service.config.copyWith(maxSpeedPercent: slower),
          ),
        );
        break;
      case VoiceActionType.modeSelect:
        final mode = result.mode;
        if (mode != null) _headController.setControlMode(mode);
        break;
      case VoiceActionType.autopilotToggle:
        _headController.toggleAutopilot();
        break;
    }
  }

  Future<void> _startOnDeviceCamera() async {
    final mlkit = context.read<MlKitEyeHeadTracker>();
    final remote = context.read<RemoteServerSyncService>();
    if (remote.isConnected) {
      remote.disconnect();
    }
    final ok = await mlkit.start((EyeTrackingData data) {
      _headController.ingestTrackingData(data);
      unawaited(remote.mirrorToPcServer(data));
    });
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mlkit.statusMessage)),
      );
    }
  }

  Future<void> _connectRemoteServer() async {
    final mlkit = context.read<MlKitEyeHeadTracker>();
    final remote = context.read<RemoteServerSyncService>();
    if (mlkit.isRunning) {
      await mlkit.stop();
    }
    await remote.connectStream((EyeTrackingData data) {
      _headController.ingestTrackingData(data);
    });
  }

  void _openEsp32Config() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const Esp32ConfigScreen(),
      ),
    );
  }

  @override
  void dispose() {
    _headController.removeListener(_syncMotionToEsp32);
    if (_voiceService.onCommand == _applyVoiceCommand) {
      _voiceService.onCommand = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;

        return Scaffold(
          backgroundColor: AppColors.bgCanvas,
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'blackbox-open',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => BlackboxScreen(host: context.read<Esp32TransportService>().config.wifiIp),
            )),
            icon: const Icon(Icons.receipt_long),
            label: const Text('الصندوق الأسود'),
          ),
          body: isWide
              ? Row(
                  children: [
                    // Left/Main 3D Viewport HUD
                    Expanded(child: _buildViewportStack(isWide: true)),
                    // Right Docked Glassmorphic Control Panel
                    Container(
                      width: 390,
                      decoration: const BoxDecoration(
                        color: AppColors.bgPanel,
                        border: Border(
                          right: BorderSide(color: AppColors.borderSubtle),
                        ),
                      ),
                      child: SafeArea(
                        child: ControlDockPanel(
                          onStartCamera: _startOnDeviceCamera,
                          onConnectRemoteServer: _connectRemoteServer,
                        ),
                      ),
                    ),
                  ],
                )
              : Stack(
                  children: [
                    _buildViewportStack(isWide: false),
                    DraggableScrollableSheet(
                      initialChildSize: 0.30,
                      minChildSize: 0.12,
                      maxChildSize: 0.78,
                      snap: true,
                      snapSizes: const [0.12, 0.34, 0.75],
                      builder: (context, scrollController) {
                        return Container(
                          decoration: BoxDecoration(
                            color: AppColors.bgPanel.withAlpha(245),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(22),
                            ),
                            border: const Border(
                              top: BorderSide(color: AppColors.borderStrong),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withAlpha(166),
                                blurRadius: 24,
                                offset: const Offset(0, -6),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              const SizedBox(height: 8),
                              Container(
                                width: 42,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: AppColors.borderStrong,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              Expanded(
                                child: ControlDockPanel(
                                  scrollController: scrollController,
                                  onStartCamera: _startOnDeviceCamera,
                                  onConnectRemoteServer: _connectRemoteServer,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildViewportStack({required bool isWide}) {
    final head = context.watch<HeadKinematicsController>();
    final esp = context.watch<Esp32TransportService>();
    final mlkit = context.watch<MlKitEyeHeadTracker>();
    final voice = context.watch<VoiceCommandService>();
    final motion = head.motionData;
    final motor = esp.motorState;
    final espStatus = esp.status;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Native 60 FPS 3D Anatomical Head & Neck Viewport
        Head3DViewport(
          onFpsChanged: (fps) {
            if (mounted && fps != _fps) setState(() => _fps = fps);
          },
          onModelLoaded: (model) {
            if (mounted) setState(() => _meshTriangles = model.triangleCount);
          },
        ),

        // 2. Floating Top Biometric Status Bar
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.bgPanel.withAlpha(219),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.cyan.withAlpha(36),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.cyan.withAlpha(102),
                        ),
                      ),
                      child: const Icon(
                        Icons.accessible_forward_rounded,
                        color: AppColors.cyan,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'المحاكي الذكي للكرسي المتحرك 3D',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Row(
                            children: [
                              Text(
                                '${motion.source.arLabel} • $_fps FPS',
                                style: AppTheme.mono(
                                  size: 10,
                                  color: AppColors.cyan,
                                ),
                              ),
                              if (_meshTriangles > 0) ...[
                                Text(
                                  ' • $_meshTriangles△',
                                  style: AppTheme.mono(
                                    size: 10,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Quick Camera Button
                    _TopActionIcon(
                      icon: mlkit.isRunning
                          ? Icons.videocam_rounded
                          : Icons.videocam_outlined,
                      active: mlkit.isRunning,
                      activeColor: AppColors.emerald,
                      tooltip: 'تشغيل / إيقاف تتبع كاميرا الهاتف',
                      onTap: () async {
                        if (mlkit.isRunning) {
                          await mlkit.stop();
                        } else {
                          await _startOnDeviceCamera();
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                    // Quick Voice-Control Button
                    _TopActionIcon(
                      icon: voice.isListening
                          ? Icons.mic_rounded
                          : Icons.mic_none_rounded,
                      active: voice.isListening,
                      activeColor: AppColors.amber,
                      tooltip: 'تشغيل / إيقاف التحكم الصوتي',
                      onTap: () => unawaited(voice.toggleListening()),
                    ),
                    const SizedBox(width: 6),
                    // Quick ESP32 Settings & Status Pill
                    InkWell(
                      onTap: _openEsp32Config,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: espStatus.connected
                              ? AppColors.emerald.withAlpha(41)
                              : AppColors.bgElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: espStatus.connected
                                ? AppColors.emerald
                                : AppColors.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.memory_rounded,
                              size: 16,
                              color: espStatus.connected
                                  ? AppColors.emerald
                                  : AppColors.cyan,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'ESP32',
                              style: AppTheme.mono(
                                size: 11,
                                weight: FontWeight.w800,
                                color: espStatus.connected
                                    ? AppColors.emerald
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // 3. Floating PiP Camera Preview (top-right under HUD bar)
        const Positioned(
          top: 82,
          right: 14,
          child: CameraPipOverlay(),
        ),

        // 4. Floating Command & E-STOP Safety Bar
        Positioned(
          left: 14,
          right: 14,
          bottom: isWide ? 22 : MediaQuery.of(context).size.height * 0.32,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Always-accessible Emergency Stop (E-STOP) Button
              Material(
                color: esp.isEmergencyStop
                    ? AppColors.red
                    : AppColors.bgPanel.withAlpha(235),
                borderRadius: BorderRadius.circular(16),
                elevation: 8,
                child: InkWell(
                  onTap: esp.toggleEmergencyStop,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.red,
                        width: esp.isEmergencyStop ? 2.2 : 1.4,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 20,
                          color: esp.isEmergencyStop
                              ? Colors.white
                              : AppColors.red,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          esp.isEmergencyStop ? 'إلغاء الطوارئ' : 'طوارئ',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: esp.isEmergencyStop
                                ? Colors.white
                                : AppColors.red,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 10),

              // Live Command Status Pill
              Expanded(
                child: _LiveCommandPill(motion: motion, motor: motor),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopActionIcon extends StatelessWidget {
  const _TopActionIcon({
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final Color activeColor;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: active
                ? activeColor.withAlpha(46)
                : AppColors.bgElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? activeColor : AppColors.borderSubtle,
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: active ? activeColor : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _LiveCommandPill extends StatelessWidget {
  const _LiveCommandPill({
    required this.motion,
    required this.motor,
  });

  final MotionData motion;
  final MotorDriveState motor;

  @override
  Widget build(BuildContext context) {
    final isDanger = motor.emergencyStop || motor.deadmanActive;
    final accent = isDanger
        ? AppColors.red
        : motor.command == WheelchairCommand.stop
            ? AppColors.textSecondary
            : motor.command == WheelchairCommand.forward
                ? AppColors.emerald
                : motor.command == WheelchairCommand.backward
                    ? AppColors.amber
                    : AppColors.cyan;

    final title = motor.emergencyStop
        ? 'حالة طوارئ E-STOP — المحركات متوقفة'
        : motor.deadmanActive
            ? 'فرملة أمان — إغلاق العينين'
            : '${motor.command.arLabel} (${motor.command.code})';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.bgPanel.withAlpha(224),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withAlpha(140)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withAlpha(41),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              motor.command.code,
              style: AppTheme.mono(
                size: 16,
                weight: FontWeight.w900,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: isDanger ? AppColors.red : AppColors.textPrimary,
                  ),
                ),
                Text(
                  'L:${motor.leftPwm} • R:${motor.rightPwm} PWM  |  ${motion.controlMode.arLabel}',
                  style: AppTheme.mono(
                    size: 10,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
