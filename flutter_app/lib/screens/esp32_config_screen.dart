import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../models/esp32_config.dart';
import '../models/motion_models.dart';
import '../services/esp32_transport_service.dart';
import '../widgets/telemetry_radar_widget.dart';

class Esp32ConfigScreen extends StatefulWidget {
  const Esp32ConfigScreen({super.key});

  @override
  State<Esp32ConfigScreen> createState() => _Esp32ConfigScreenState();
}

class _Esp32ConfigScreenState extends State<Esp32ConfigScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final TextEditingController _ipCtrl;
  late final TextEditingController _httpPortCtrl;
  late final TextEditingController _tcpPortCtrl;
  late final TextEditingController _ssidCtrl;
  late final TextEditingController _passCtrl;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    final cfg = context.read<Esp32TransportService>().config;
    _ipCtrl = TextEditingController(text: cfg.wifiIp);
    _httpPortCtrl = TextEditingController(text: '${cfg.wifiHttpPort}');
    _tcpPortCtrl = TextEditingController(text: '${cfg.wifiTcpPort}');
    _ssidCtrl = TextEditingController(text: cfg.wifiSsid);
    _passCtrl = TextEditingController(text: cfg.wifiPass);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _ipCtrl.dispose();
    _httpPortCtrl.dispose();
    _tcpPortCtrl.dispose();
    _ssidCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveNetworkFields(Esp32TransportService esp) async {
    await esp.updateConfig(
      esp.config.copyWith(
        wifiIp: _ipCtrl.text.trim().isEmpty ? '192.168.4.1' : _ipCtrl.text.trim(),
        wifiHttpPort: int.tryParse(_httpPortCtrl.text.trim()) ?? 80,
        wifiTcpPort: int.tryParse(_tcpPortCtrl.text.trim()) ?? 81,
        wifiSsid: _ssidCtrl.text.trim(),
        wifiPass: _passCtrl.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final esp = context.watch<Esp32TransportService>();
    final status = esp.status;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إعدادات متحكم ESP32 والبث المباشر'),
          actions: [
            Container(
              margin: const EdgeInsets.only(left: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: status.connected
                    ? AppColors.emerald.withAlpha(41)
                    : AppColors.bgElevated,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: status.connected
                      ? AppColors.emerald
                      : AppColors.borderSubtle,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: status.connected
                          ? AppColors.emerald
                          : AppColors.textMuted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    status.connected ? 'متصل' : 'غير متصل',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: status.connected
                          ? AppColors.emerald
                          : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            indicatorColor: AppColors.cyan,
            labelColor: AppColors.cyan,
            unselectedLabelColor: AppColors.textMuted,
            tabs: const [
              Tab(icon: Icon(Icons.wifi_rounded, size: 18), text: 'الاتصال'),
              Tab(icon: Icon(Icons.memory_rounded, size: 18), text: 'الدبابيس'),
              Tab(icon: Icon(Icons.terminal_rounded, size: 18), text: 'الحزم'),
              Tab(icon: Icon(Icons.code_rounded, size: 18), text: 'كود Arduino'),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildConnectionTab(context, esp),
            _buildPinsAndMotorTab(context, esp),
            _buildPacketMonitorTab(context, esp),
            _buildArduinoCodeTab(context, esp),
          ],
        ),
      ),
    );
  }

  Widget _buildConnectionTab(BuildContext context, Esp32TransportService esp) {
    final status = esp.status;
    final motor = esp.motorState;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Live Status Banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.bgSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color:
                  status.connected ? AppColors.emerald : AppColors.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    status.connected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: status.connected
                        ? AppColors.emerald
                        : AppColors.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      status.statusText,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'المسار: ${status.endpoint}  |  حزم مرسلة: ${status.txPackets}  |  أخطاء: ${status.txErrors}',
                style: AppTheme.mono(size: 11, color: AppColors.textSecondary),
              ),
              if (status.lastRssi != null && status.lastRssi != 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'قوة إشارة Wi-Fi: ${status.lastRssi} dBm',
                    style: AppTheme.mono(size: 11, color: AppColors.cyan),
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 16),
        const Text(
          'اختر قناة الاتصال مع ESP32',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: Esp32TransportType.values.map((t) {
            final selected = esp.transport == t;
            return ChoiceChip(
              selected: selected,
              selectedColor: AppColors.cyan.withAlpha(56),
              label: Text(t.arLabel),
              onSelected: (_) => esp.setTransport(t),
            );
          }).toList(),
        ),

        const SizedBox(height: 16),

        // Wi-Fi HTTP / TCP Form
        if (esp.transport == Esp32TransportType.wifiHttp ||
            esp.transport == Esp32TransportType.wifiTcp) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'إعدادات شبكة ESP32 (AP افتراضي: 192.168.4.1)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _ipCtrl,
                    textDirection: TextDirection.ltr,
                    style: AppTheme.mono(size: 13),
                    decoration: const InputDecoration(
                      labelText: 'عنوان IP لمتحكم ESP32',
                      hintText: '192.168.4.1',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _httpPortCtrl,
                          keyboardType: TextInputType.number,
                          textDirection: TextDirection.ltr,
                          style: AppTheme.mono(size: 13),
                          decoration: const InputDecoration(
                            labelText: 'منفذ HTTP (افتراضي 80)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _tcpPortCtrl,
                          keyboardType: TextInputType.number,
                          textDirection: TextDirection.ltr,
                          style: AppTheme.mono(size: 13),
                          decoration: const InputDecoration(
                            labelText: 'منفذ TCP (افتراضي 81)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            await _saveNetworkFields(esp);
                            await esp.connectWifi(
                              useTcp: esp.transport == Esp32TransportType.wifiTcp,
                            );
                          },
                          icon: const Icon(Icons.link_rounded),
                          label: Text(
                            esp.transport == Esp32TransportType.wifiTcp
                                ? 'اتصال فوري TCP (81)'
                                : 'اتصال Wi-Fi HTTP (80)',
                          ),
                        ),
                      ),
                      if (status.connected) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: esp.disconnect,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.red,
                            side: const BorderSide(color: AppColors.red),
                          ),
                          child: const Text('قطع'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],

        // Bluetooth BLE Scanner Card
        if (esp.transport == Esp32TransportType.ble) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'البحث عن أجهزة ESP32 Bluetooth BLE',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      FilledButton.icon(
                        onPressed: esp.isScanningBle
                            ? esp.stopBleScan
                            : esp.startBleScan,
                        icon: Icon(
                          esp.isScanningBle
                              ? Icons.stop_rounded
                              : Icons.bluetooth_searching_rounded,
                          size: 16,
                        ),
                        label: Text(esp.isScanningBle ? 'إيقاف' : 'مسح'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (esp.discoveredBleDevices.isEmpty)
                    const Text(
                      'اضغط "مسح" للبحث عن أجهزة ESP32 UART / HM-10 القريبة.',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    )
                  else
                    ...esp.discoveredBleDevices.map(
                      (r) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.bluetooth_rounded,
                            color: AppColors.cyan),
                        title: Text(
                          r.device.platformName.isNotEmpty
                              ? r.device.platformName
                              : r.advertisementData.advName,
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          '${r.device.remoteId.str} • RSSI ${r.rssi} dBm',
                          style: AppTheme.mono(
                              size: 10, color: AppColors.textMuted),
                        ),
                        trailing: ElevatedButton(
                          onPressed: () => esp.connectBleDevice(r.device),
                          child: const Text('اقتران'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 16),

        // Hardware Override Motor Test Pad
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'اختبار المحركات المباشر (Hardware Override)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: MotorPwmGaugeCard(
                        title: 'المحرك الأيمن',
                        pinLabel: 'ENA: D${esp.config.pinMotorR_PWM}',
                        pwm: motor.rightPwm,
                        direction: motor.rightDir,
                        accentColor: AppColors.cyan,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: MotorPwmGaugeCard(
                        title: 'المحرك الأيسر',
                        pinLabel: 'ENB: D${esp.config.pinMotorL_PWM}',
                        pwm: motor.leftPwm,
                        direction: motor.leftDir,
                        accentColor: AppColors.indigo,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _testCmdButton(esp, WheelchairCommand.forward, 'أمام F'),
                    _testCmdButton(esp, WheelchairCommand.backward, 'خلف B'),
                    _testCmdButton(esp, WheelchairCommand.right, 'يمين R'),
                    _testCmdButton(esp, WheelchairCommand.left, 'يسار L'),
                    _testCmdButton(
                      esp,
                      WheelchairCommand.stop,
                      'توقف S',
                      color: AppColors.red,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _testCmdButton(
    Esp32TransportService esp,
    WheelchairCommand cmd,
    String label, {
    Color color = AppColors.cyan,
  }) {
    return OutlinedButton(
      onPressed: () => esp.sendManualOverride(cmd),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withAlpha(140)),
      ),
      child: Text(label),
    );
  }

  Widget _buildPinsAndMotorTab(
    BuildContext context,
    Esp32TransportService esp,
  ) {
    final c = esp.config;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'بروتوكول الحزم وسرعة البث',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'صيغة الحزمة'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<PacketProtocol>(
                      value: c.packetProtocol,
                      isExpanded: true,
                      isDense: true,
                      dropdownColor: AppColors.bgElevated,
                      items: PacketProtocol.values
                          .map((p) =>
                              DropdownMenuItem(value: p, child: Text(p.label)))
                          .toList(),
                      onChanged: (p) {
                        if (p != null) {
                          esp.updateConfig(c.copyWith(packetProtocol: p));
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                InputDecorator(
                  decoration:
                      const InputDecoration(labelText: 'درايفر المحركات'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<MotorDriverType>(
                      value: c.driverType,
                      isExpanded: true,
                      isDense: true,
                      dropdownColor: AppColors.bgElevated,
                      items: MotorDriverType.values
                          .map((d) =>
                              DropdownMenuItem(value: d, child: Text(d.label)))
                          .toList(),
                      onChanged: (d) {
                        if (d != null) {
                          esp.updateConfig(c.copyWith(driverType: d));
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'السرعة القصوى المسموحة: ${c.maxSpeedPercent}%  |  أدنى PWM للإقلاع: ${c.minStartingPwm}',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                Slider(
                  value: c.maxSpeedPercent.toDouble(),
                  min: 30,
                  max: 100,
                  divisions: 14,
                  activeColor: AppColors.cyan,
                  onChanged: (v) =>
                      esp.updateConfig(c.copyWith(maxSpeedPercent: v.round())),
                ),
                Slider(
                  value: c.minStartingPwm.toDouble(),
                  min: 0,
                  max: 180,
                  divisions: 18,
                  activeColor: AppColors.indigo,
                  onChanged: (v) =>
                      esp.updateConfig(c.copyWith(minStartingPwm: v.round())),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('البث التلقائي المستمر عند الاتصال'),
                  value: c.autoTransmit,
                  onChanged: (v) =>
                      esp.updateConfig(c.copyWith(autoTransmit: v)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'خريطة دبابيس ESP32 المطابقة لكود Chair_WiFi_Full.ino',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                _pinInfoRow('المحرك الأيمن (ENA / PWM)', 'GPIO D${c.pinMotorR_PWM}'),
                _pinInfoRow('المحرك الأيمن (IN1 / IN2)',
                    'GPIO D${c.pinMotorR_DIR1} , D${c.pinMotorR_DIR2}'),
                const Divider(),
                _pinInfoRow('المحرك الأيسر (ENB / PWM)', 'GPIO D${c.pinMotorL_PWM}'),
                _pinInfoRow('المحرك الأيسر (IN3 / IN4)',
                    'GPIO D${c.pinMotorL_DIR1} , D${c.pinMotorL_DIR2}'),
                const Divider(),
                _pinInfoRow('زر الطوارئ الفيزيائي (E-STOP)', 'GPIO D${c.pinEmergency} (INPUT_PULLUP)'),
                _pinInfoRow('الجرس التنبيهي (Buzzer)', 'GPIO D${c.pinBuzzer}'),
                _pinInfoRow('مصباح الحالة (LED)', 'GPIO D2 (10% PWM)'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _pinInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text(value,
              style: AppTheme.mono(
                  size: 12, weight: FontWeight.w700, color: AppColors.cyan)),
        ],
      ),
    );
  }

  Widget _buildPacketMonitorTab(
    BuildContext context,
    Esp32TransportService esp,
  ) {
    final logs = esp.packetLogs;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'سجل الحزم الصادرة (${logs.length})',
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              TextButton.icon(
                onPressed: esp.clearLogs,
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('مسح السجل'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: logs.isEmpty
              ? const Center(
                  child: Text(
                    'لا توجد حزم مرسلة بعد — اتصل بـ ESP32 أو فعّل المحاكي الافتراضي.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: logs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, idx) {
                    final log = logs[idx];
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.bgSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: log.success
                              ? AppColors.borderSubtle
                              : AppColors.red.withAlpha(128),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '#${log.packetIndex} • ${log.transport.arLabel}',
                                style: AppTheme.mono(
                                  size: 10,
                                  weight: FontWeight.w700,
                                  color: AppColors.cyan,
                                ),
                              ),
                              Text(
                                '${log.timestamp} • ${log.latencyMs}ms • ${log.bytes}B',
                                style: AppTheme.mono(
                                  size: 10,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            log.payload,
                            textDirection: TextDirection.ltr,
                            style: AppTheme.mono(
                              size: 12,
                              color: log.success
                                  ? AppColors.emerald
                                  : AppColors.red,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildArduinoCodeTab(BuildContext context, Esp32TransportService esp) {
    final code = esp.generateArduinoCode();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ssidCtrl,
                  decoration: const InputDecoration(labelText: 'اسم شبكة Wi-Fi'),
                  onChanged: (_) => _saveNetworkFields(esp),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _passCtrl,
                  decoration: const InputDecoration(labelText: 'كلمة المرور'),
                  onChanged: (_) => _saveNetworkFields(esp),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('تم نسخ كود Arduino C++ بالكامل ✓'),
                    ),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('نسخ'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.bgCanvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                code,
                textDirection: TextDirection.ltr,
                style: AppTheme.mono(size: 11, color: AppColors.emerald),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
