import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../models/motion_models.dart';
import '../services/esp32_transport_service.dart';
import '../services/head_kinematics_controller.dart';
import '../services/mlkit_eye_head_tracker.dart';
import '../services/remote_server_sync_service.dart';
import 'telemetry_radar_widget.dart';
import 'voice_control_panel.dart';

class ControlDockPanel extends StatefulWidget {
  const ControlDockPanel({
    super.key,
    required this.onStartCamera,
    required this.onConnectRemoteServer,
    this.scrollController,
  });

  final Future<void> Function() onStartCamera;
  final Future<void> Function() onConnectRemoteServer;
  final ScrollController? scrollController;

  @override
  State<ControlDockPanel> createState() => _ControlDockPanelState();
}

class _ControlDockPanelState extends State<ControlDockPanel> {
  int _selectedTab = 0;
  late final TextEditingController _serverUrlCtrl;

  @override
  void initState() {
    super.initState();
    final remote = context.read<RemoteServerSyncService>();
    _serverUrlCtrl = TextEditingController(text: remote.serverUrl);
  }

  @override
  void dispose() {
    _serverUrlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Top segmented tab switcher (scrolls horizontally on narrow phones)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _TabChip(
                  label: 'القيادة',
                  icon: Icons.gamepad_rounded,
                  selected: _selectedTab == 0,
                  onTap: () => setState(() => _selectedTab = 0),
                ),
                const SizedBox(width: 6),
                _TabChip(
                  label: 'القياس',
                  icon: Icons.radar_rounded,
                  selected: _selectedTab == 1,
                  onTap: () => setState(() => _selectedTab = 1),
                ),
                const SizedBox(width: 6),
                _TabChip(
                  label: 'التتبع',
                  icon: Icons.visibility_rounded,
                  selected: _selectedTab == 2,
                  onTap: () => setState(() => _selectedTab = 2),
                ),
                const SizedBox(width: 6),
                _TabChip(
                  label: 'الصوت',
                  icon: Icons.mic_rounded,
                  selected: _selectedTab == 3,
                  onTap: () => setState(() => _selectedTab = 3),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            controller: widget.scrollController,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              if (_selectedTab == 0) _buildControlTab(context),
              if (_selectedTab == 1) _buildTelemetryTab(context),
              if (_selectedTab == 2) _buildTrackingSourcesTab(context),
              if (_selectedTab == 3) const VoiceControlPanel(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildControlTab(BuildContext context) {
    final head = context.watch<HeadKinematicsController>();
    final motion = head.motionData;
    final config = head.config;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Control Mode Arbitration Selector
        const _SectionLabel(title: 'وضع التحكيم والقيادة (Control Mode)'),
        const SizedBox(height: 6),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: WheelchairControlMode.values.map((mode) {
              final active = head.controlMode == mode;
              return Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: InkWell(
                  onTap: () => head.setControlMode(mode),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 112,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: active
                          ? AppColors.cyan.withAlpha(46)
                          : AppColors.bgSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: active ? AppColors.cyan : AppColors.borderSubtle,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      mode.arLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: active ? AppColors.cyan : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),

        const SizedBox(height: 14),

        // 2. Eye Gaze Test D-Pad + Deadman Blink Toggle
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const _SectionLabel(title: 'اختبار بؤبؤ العين وفرملة الرمش'),
            InkWell(
              onTap: () => head.setManualEyeGaze(
                motion.eyeData.eyeOpen
                    ? WheelchairCommand.stop
                    : motion.eyeCommand,
                eyeOpen: !motion.eyeData.eyeOpen,
              ),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: motion.eyeData.eyeOpen
                      ? AppColors.emerald.withAlpha(38)
                      : AppColors.red.withAlpha(51),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: motion.eyeData.eyeOpen
                        ? AppColors.emerald
                        : AppColors.red,
                  ),
                ),
                child: Text(
                  motion.eyeData.eyeOpen ? 'العين مفتوحة' : 'مغلقة (فرملة)',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: motion.eyeData.eyeOpen
                        ? AppColors.emerald
                        : AppColors.red,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _EyeGazeDpad(
          activeCommand: motion.eyeCommand,
          onSelect: (cmd) => head.setManualEyeGaze(cmd, eyeOpen: true),
        ),

        const SizedBox(height: 14),

        // 3. Head Manual Kinematics Sliders
        const _SectionLabel(title: 'التحكم اليدوي بزوايا الرأس (درجة)'),
        const SizedBox(height: 6),
        _AngleSliderRow(
          label: 'الميل الأمامي Pitch (+أمام / -خلف)',
          value: motion.pitch,
          min: config.pitchMin,
          max: config.pitchMax,
          color: AppColors.cyan,
          onChanged: (v) => head.setManualHead(pitch: v),
        ),
        _AngleSliderRow(
          label: 'الميل الجانبي Roll (-يسار / +يمين)',
          value: motion.roll,
          min: config.rollMin,
          max: config.rollMax,
          color: AppColors.emerald,
          onChanged: (v) => head.setManualHead(roll: v),
        ),
        _AngleSliderRow(
          label: 'الالتفاف Yaw',
          value: motion.yaw,
          min: config.yawMin,
          max: config.yawMax,
          color: AppColors.indigo,
          onChanged: (v) => head.setManualHead(yaw: v),
        ),

        const SizedBox(height: 10),

        // 4. Quick Action Bar (Calibrate, Reset, Autopilot)
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: head.calibrateZero,
                icon: const Icon(Icons.my_location_rounded, size: 16),
                label: const Text('تصفير', style: TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: head.resetToNeutral,
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('توسيط', style: TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: FilledButton.icon(
                onPressed: head.toggleAutopilot,
                style: FilledButton.styleFrom(
                  backgroundColor: head.isAutopilotRunning
                      ? AppColors.amber
                      : AppColors.cyan,
                ),
                icon: Icon(
                  head.isAutopilotRunning
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 16,
                ),
                label: Text(
                  head.isAutopilotRunning ? 'إيقاف' : 'تجريبي',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        // 5. Simulation Parameters & Visual Options
        const _SectionLabel(title: 'إعدادات الحركة والعرض الثلاثي الأبعاد'),
        const SizedBox(height: 6),
        _ParamSliderRow(
          label: 'عتبة الأمر (Threshold)',
          value: config.threshold,
          min: 5,
          max: 25,
          suffix: '°',
          onChanged: (v) => head.updateConfig(config.copyWith(threshold: v)),
        ),
        _ParamSliderRow(
          label: 'التنعيم (Smoothing)',
          value: config.smoothing,
          min: 0.04,
          max: 0.35,
          decimals: 2,
          onChanged: (v) => head.updateConfig(config.copyWith(smoothing: v)),
        ),
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'إظهار أشعة تتبع النظر (Gaze Rays)',
            style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
          ),
          value: config.showGazeRays,
          onChanged: (v) => head.updateConfig(config.copyWith(showGazeRays: v)),
        ),
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'حلقات معايرة الأرضية (Floor Reticle)',
            style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
          ),
          value: config.showFloorReticle,
          onChanged: (v) =>
              head.updateConfig(config.copyWith(showFloorReticle: v)),
        ),
      ],
    );
  }

  Widget _buildTelemetryTab(BuildContext context) {
    final head = context.watch<HeadKinematicsController>();
    final esp = context.watch<Esp32TransportService>();
    final motion = head.motionData;
    final motor = esp.motorState;
    final payload = esp.formatOutboundPayload(motor).trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Radar + Readouts Card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.bgSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            children: [
              PostureGazeRadar(
                motion: motion,
                threshold: head.config.threshold,
                size: 136,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TelemetryMetricRow(
                      label: 'Pitch (أمام/خلف)',
                      value: '${motion.pitch.toStringAsFixed(1)}°',
                      color: AppColors.cyan,
                    ),
                    _TelemetryMetricRow(
                      label: 'Roll (يمين/يسار)',
                      value: '${motion.roll.toStringAsFixed(1)}°',
                      color: AppColors.emerald,
                    ),
                    _TelemetryMetricRow(
                      label: 'Yaw (التفاف)',
                      value: '${motion.yaw.toStringAsFixed(1)}°',
                      color: AppColors.indigo,
                    ),
                    const Divider(height: 14),
                    _TelemetryMetricRow(
                      label: 'انفتاح العين',
                      value: '${motion.eyeData.eyeOpenness}%',
                      color: motion.eyeData.eyeOpen
                          ? AppColors.emerald
                          : AppColors.red,
                    ),
                    _TelemetryMetricRow(
                      label: 'أمر العين / الرأس',
                      value: '${motion.eyeCommand.code} / ${motion.headCommand.code}',
                      color: AppColors.textPrimary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Accurate Right & Left Motor PWM Cards (consistent with Chair_WiFi_Full.ino!)
        Row(
          children: [
            Expanded(
              child: MotorPwmGaugeCard(
                title: 'المحرك الأيمن',
                pinLabel:
                    'ENA:D${esp.config.pinMotorR_PWM} | IN1:${esp.config.pinMotorR_DIR1} IN2:${esp.config.pinMotorR_DIR2}',
                pwm: motor.rightPwm,
                direction: motor.rightDir,
                accentColor: AppColors.cyan,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: MotorPwmGaugeCard(
                title: 'المحرك الأيسر',
                pinLabel:
                    'ENB:D${esp.config.pinMotorL_PWM} | IN3:${esp.config.pinMotorL_DIR1} IN4:${esp.config.pinMotorL_DIR2}',
                pwm: motor.leftPwm,
                direction: motor.leftDir,
                accentColor: AppColors.indigo,
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Live Outbound Packet Preview
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.bgCanvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'الحزمة المرسلة لـ ESP32 (${esp.config.packetProtocol.label})',
                style: const TextStyle(
                  fontSize: 10,
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                payload,
                textDirection: TextDirection.ltr,
                style: AppTheme.mono(
                  size: 12,
                  weight: FontWeight.w700,
                  color: AppColors.emerald,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        const _SectionLabel(title: 'سجل الأوامر الحي (Audit Log)'),
        const SizedBox(height: 6),

        if (head.auditLogs.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'لا توجد أوامر مسجلة بعد — حرّك العين أو الرأس للبدء.',
              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          )
        else
          ...head.auditLogs.take(8).map(
                (entry) => Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.bgSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _cmdColor(entry.command).withAlpha(46),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          entry.command.code,
                          style: AppTheme.mono(
                            size: 12,
                            weight: FontWeight.w800,
                            color: _cmdColor(entry.command),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.command.arLabel,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              entry.detail,
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        entry.timestamp,
                        style: AppTheme.mono(
                          size: 10,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ],
    );
  }

  Widget _buildTrackingSourcesTab(BuildContext context) {
    final mlkit = context.watch<MlKitEyeHeadTracker>();
    final remote = context.watch<RemoteServerSyncService>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Card 1: On-Device Google ML Kit Camera
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.bgSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: mlkit.isRunning ? AppColors.emerald : AppColors.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.face_retouching_natural_rounded,
                    color: mlkit.isRunning ? AppColors.emerald : AppColors.cyan,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'تتبع مباشر بكاميرا الهاتف (Google ML Kit)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                mlkit.statusMessage,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        if (mlkit.isRunning) {
                          await mlkit.stop();
                        } else {
                          await widget.onStartCamera();
                        }
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            mlkit.isRunning ? AppColors.red : AppColors.emerald,
                      ),
                      icon: Icon(
                        mlkit.isRunning
                            ? Icons.videocam_off_rounded
                            : Icons.videocam_rounded,
                        size: 18,
                      ),
                      label: Text(
                        mlkit.isRunning ? 'إيقاف الكاميرا' : 'تشغيل كاميرا الهاتف',
                      ),
                    ),
                  ),
                  if (mlkit.isRunning) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: mlkit.calibrate,
                      child: const Text('معايرة'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Card 2: Remote PC Server (Node.js + Python OpenCV SSE)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.bgSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color:
                  remote.isConnected ? AppColors.cyan : AppColors.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.dns_rounded,
                    color: remote.isConnected
                        ? AppColors.cyan
                        : AppColors.textSecondary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'المزامنة مع سيرفر الحاسوب (Python / Node.js)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                remote.statusText,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _serverUrlCtrl,
                textDirection: TextDirection.ltr,
                style: AppTheme.mono(size: 12, color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'عنوان سيرفر Node.js على الشبكة',
                  hintText: 'http://192.168.1.100:3000',
                ),
                onChanged: remote.setServerUrl,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        remote.setServerUrl(_serverUrlCtrl.text);
                        if (remote.isConnected) {
                          remote.disconnect();
                        } else {
                          await widget.onConnectRemoteServer();
                        }
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: remote.isConnected
                            ? AppColors.red
                            : AppColors.cyan,
                      ),
                      icon: Icon(
                        remote.isConnected
                            ? Icons.link_off_rounded
                            : Icons.sync_rounded,
                        size: 18,
                      ),
                      label: Text(
                        remote.isConnected
                            ? 'قطع اتصال السيرفر'
                            : 'استقبال بث Python SSE',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'بث حركة الهاتف للمحاكي الثلاثي على الحاسوب',
                  style: TextStyle(fontSize: 11, color: AppColors.textPrimary),
                ),
                subtitle: const Text(
                  'يرسل تتبع ML Kit من الهاتف إلى POST /api/eye-tracking',
                  style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                ),
                value: remote.mirrorUpstream,
                onChanged: remote.setMirrorUpstream,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _cmdColor(WheelchairCommand cmd) {
    switch (cmd) {
      case WheelchairCommand.forward:
        return AppColors.emerald;
      case WheelchairCommand.backward:
        return AppColors.amber;
      case WheelchairCommand.left:
      case WheelchairCommand.right:
        return AppColors.cyan;
      case WheelchairCommand.stop:
        return AppColors.red;
    }
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 86,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.cyan.withAlpha(46)
                : AppColors.bgSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.cyan : AppColors.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? AppColors.cyan : AppColors.textMuted,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.cyan : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _EyeGazeDpad extends StatelessWidget {
  const _EyeGazeDpad({
    required this.activeCommand,
    required this.onSelect,
  });

  final WheelchairCommand activeCommand;
  final ValueChanged<WheelchairCommand> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.bgSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        children: [
          _dpadBtn(WheelchairCommand.forward, Icons.keyboard_arrow_up_rounded, 'أمام F'),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _dpadBtn(WheelchairCommand.right, Icons.keyboard_arrow_right_rounded, 'يمين R'),
              const SizedBox(width: 8),
              _dpadBtn(WheelchairCommand.stop, Icons.stop_rounded, 'توقف S', isStop: true),
              const SizedBox(width: 8),
              _dpadBtn(WheelchairCommand.left, Icons.keyboard_arrow_left_rounded, 'يسار L'),
            ],
          ),
          const SizedBox(height: 6),
          _dpadBtn(WheelchairCommand.backward, Icons.keyboard_arrow_down_rounded, 'خلف B'),
        ],
      ),
    );
  }

  Widget _dpadBtn(
    WheelchairCommand cmd,
    IconData icon,
    String label, {
    bool isStop = false,
  }) {
    final active = activeCommand == cmd;
    final color = isStop ? AppColors.red : AppColors.cyan;
    return InkWell(
      onTap: () => onSelect(cmd),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 82,
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: active ? color.withAlpha(56) : AppColors.bgElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? color : AppColors.borderSubtle),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: active ? color : AppColors.textPrimary),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: active ? color : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AngleSliderRow extends StatelessWidget {
  const _AngleSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.color,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final Color color;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 11, color: AppColors.textSecondary)),
            Text(
              '${value.toStringAsFixed(1)}°',
              style: AppTheme.mono(
                  size: 11, weight: FontWeight.w700, color: color),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            activeTrackColor: color,
            thumbColor: color,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _ParamSliderRow extends StatelessWidget {
  const _ParamSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.suffix = '',
    this.decimals = 0,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String suffix;
  final int decimals;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            activeColor: AppColors.cyan,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '${value.toStringAsFixed(decimals)}$suffix',
            textAlign: TextAlign.end,
            style: AppTheme.mono(size: 11, color: AppColors.cyan),
          ),
        ),
      ],
    );
  }
}

class _TelemetryMetricRow extends StatelessWidget {
  const _TelemetryMetricRow({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
          Text(
            value,
            style: AppTheme.mono(size: 11, weight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}
