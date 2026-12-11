import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants/protocol_constants.dart';
import '../models/esp32_config.dart';
import '../models/motion_models.dart';

class ParsedHardwareTelemetry {
  const ParsedHardwareTelemetry({
    required this.pitch,
    required this.roll,
    required this.yaw,
    required this.command,
    required this.raw,
  });

  final double pitch;
  final double roll;
  final double yaw;
  final WheelchairCommand command;
  final String raw;
}

class Esp32TransportService extends ChangeNotifier {
  static const String _storageKey = 'smart_wheelchair_esp32_config_v2';

  Esp32HardwareConfig _config = const Esp32HardwareConfig();
  Esp32TransportType _transport = Esp32TransportType.wifiHttp;

  bool _connected = false;
  bool _emergencyStop = false;
  bool _remoteEmergency = false;
  String _statusText = 'جاهز للاتصال بمتحكم ESP32';
  int? _lastRssi;

  Socket? _tcpSocket;
  BluetoothDevice? _bleDevice;
  BluetoothCharacteristic? _bleTxChar;
  StreamSubscription<BluetoothConnectionState>? _bleStateSub;
  StreamSubscription<List<ScanResult>>? _bleScanSub;

  List<ScanResult> _discoveredBleDevices = const [];
  bool _isScanningBle = false;

  Timer? _txTimer;
  Timer? _statusPollTimer;
  int _packetIndex = 0;
  int _txPackets = 0;
  int _txErrors = 0;
  String _lastSentPayload = '';
  DateTime _lastSendAt = DateTime.fromMillisecondsSinceEpoch(0);

  MotorDriveState _motorState = MotorDriveState.stopped();
  final List<OutboundPacketLog> _packetLogs = <OutboundPacketLog>[];
  static const int _maxLogs = 100;

  Esp32HardwareConfig get config => _config;
  Esp32TransportType get transport => _transport;
  MotorDriveState get motorState => _motorState;
  bool get isEmergencyStop => _emergencyStop;
  bool get isScanningBle => _isScanningBle;
  List<ScanResult> get discoveredBleDevices => _discoveredBleDevices;
  List<OutboundPacketLog> get packetLogs => List.unmodifiable(_packetLogs);

  Esp32ConnectionStatus get status {
    final effectiveConnected =
        _transport == Esp32TransportType.virtual ? true : _connected;
    String endpoint;
    switch (_transport) {
      case Esp32TransportType.wifiHttp:
        endpoint = 'http://${_config.wifiIp}:${_config.wifiHttpPort}';
        break;
      case Esp32TransportType.wifiTcp:
        endpoint = 'tcp://${_config.wifiIp}:${_config.wifiTcpPort}';
        break;
      case Esp32TransportType.ble:
        endpoint = _bleDevice != null
            ? '${_bleDevice!.platformName.isNotEmpty ? _bleDevice!.platformName : _config.bleDeviceName} (${_bleDevice!.remoteId.str})'
            : 'Bluetooth BLE (غير مقترن)';
        break;
      case Esp32TransportType.virtual:
        endpoint = 'محاكي داخلي (Loopback)';
        break;
    }

    return Esp32ConnectionStatus(
      transport: _transport,
      connected: effectiveConnected,
      statusText: _statusText,
      endpoint: endpoint,
      txPackets: _txPackets,
      txErrors: _txErrors,
      lastRssi: _lastRssi,
      remoteEmergency: _remoteEmergency,
    );
  }

  Future<void> init() async {
    await _loadConfig();
    _restartTxTimer();
  }

  Future<void> _loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _config = Esp32HardwareConfig.fromJson(decoded);
        notifyListeners();
      }
    } catch (_) {
      // Fall back to default config cleanly
    }
  }

  Future<void> updateConfig(Esp32HardwareConfig next) async {
    _config = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(_config.toJson()));
    } catch (_) {
      // Ignore storage failures in test environments
    }
    _restartTxTimer();
    notifyListeners();
  }

  void setTransport(Esp32TransportType next) {
    if (_transport == next) return;
    disconnect();
    _transport = next;
    _statusText = next == Esp32TransportType.virtual
        ? 'تم تفعيل المحاكي الافتراضي الداخلي ✓'
        : 'تم اختيار قناة: ${next.arLabel}';
    notifyListeners();
  }

  /// Toggle software + hardware Emergency Stop ('E' / 'S')
  Future<void> toggleEmergencyStop() async {
    _emergencyStop = !_emergencyStop;
    if (_emergencyStop) {
      _motorState = MotorDriveState.stopped(
        emergencyStop: true,
        safetyReason: 'تم تفعيل زر الطوارئ E-STOP',
      );
      await _sendImmediateControlChar('E');
      await _sendImmediateControlChar('S');
    } else {
      _motorState = MotorDriveState.stopped();
      await _sendImmediateControlChar('E');
    }
    notifyListeners();
  }

  Future<void> triggerImmediateStop({String reason = 'توقف فوري'}) async {
    _motorState = MotorDriveState.stopped(
      deadmanActive: _motorState.deadmanActive,
      emergencyStop: _emergencyStop,
      safetyReason: reason,
    );
    await transmitCurrentPacket(force: true);
    notifyListeners();
  }

  /// Connect via Wi-Fi HTTP REST (Port 80) or Non-Blocking TCP Socket (Port 81)
  Future<bool> connectWifi({required bool useTcp}) async {
    await disconnect();
    _transport = useTcp ? Esp32TransportType.wifiTcp : Esp32TransportType.wifiHttp;
    final ip = _config.wifiIp.trim();
    if (ip.isEmpty) {
      _statusText = 'يرجى إدخال عنوان IP صالح لـ ESP32';
      notifyListeners();
      return false;
    }

    if (useTcp) {
      if (kIsWeb) {
        _statusText = 'مقابس TCP المباشرة غير مدعومة على الويب؛ استخدم HTTP REST';
        notifyListeners();
        return false;
      }
      _statusText = 'جاري فتح قناة TCP فورية إلى $ip:${_config.wifiTcpPort}...';
      notifyListeners();
      try {
        final socket = await Socket.connect(
          ip,
          _config.wifiTcpPort,
          timeout: const Duration(seconds: 3),
        );
        socket.setOption(SocketOption.tcpNoDelay, true);
        _tcpSocket = socket;
        _connected = true;
        _statusText = 'متصل عبر TCP فوري ($ip:${_config.wifiTcpPort}) ✓';
        socket.listen(
          (_) {},
          onError: (_) => _handleUnexpectedDisconnect('انقطع اتصال TCP مع ESP32'),
          onDone: () => _handleUnexpectedDisconnect('تم إغلاق اتصال TCP من ESP32'),
        );
        _startStatusPoller();
        notifyListeners();
        return true;
      } catch (e) {
        _connected = false;
        _statusText = 'تعذر الاتصال عبر TCP ($ip:${_config.wifiTcpPort})';
        notifyListeners();
        return false;
      }
    } else {
      _statusText = 'جاري فحص ESP32 على http://$ip:${_config.wifiHttpPort}/status ...';
      notifyListeners();
      try {
        final uri = Uri.parse('http://$ip:${_config.wifiHttpPort}/status');
        final resp = await http.get(uri).timeout(const Duration(seconds: 3));
        if (resp.statusCode == 200) {
          _parseStatusJson(resp.body);
          _connected = true;
          _statusText = 'متصل بنجاح عبر Wi-Fi HTTP ($ip) ✓';
          _startStatusPoller();
          notifyListeners();
          return true;
        }
      } catch (_) {
        // Try fallback ping on root /
        try {
          final rootUri = Uri.parse('http://$ip:${_config.wifiHttpPort}/');
          final resp =
              await http.get(rootUri).timeout(const Duration(seconds: 2));
          if (resp.statusCode == 200) {
            _connected = true;
            _statusText = 'متصل بـ ESP32 WebServer ($ip) ✓';
            notifyListeners();
            return true;
          }
        } catch (_) {}
      }
      _connected = false;
      _statusText =
          'تعذر الوصول إلى $ip:${_config.wifiHttpPort} — تأكد من اتصال الهاتف بشبكة ESP32';
      notifyListeners();
      return false;
    }
  }

  /// Scan nearby BLE devices (ESP32 / HM-10)
  Future<void> startBleScan() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      _statusText = 'البلوتوث BLE مدعوم على هواتف Android و iOS';
      notifyListeners();
      return;
    }

    _isScanningBle = true;
    _discoveredBleDevices = const [];
    _statusText = 'جاري البحث عن أجهزة ESP32 عبر البلوتوث...';
    notifyListeners();

    try {
      await _bleScanSub?.cancel();
      _bleScanSub = FlutterBluePlus.scanResults.listen((results) {
        _discoveredBleDevices = results
            .where((r) =>
                r.device.platformName.isNotEmpty ||
                r.advertisementData.advName.isNotEmpty)
            .toList();
        notifyListeners();
      });

      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 6));
    } catch (e) {
      _statusText = 'تعذر تشغيل مسح البلوتوث: تأكد من تفعيل Bluetooth والأذونات';
    } finally {
      _isScanningBle = false;
      notifyListeners();
    }
  }

  Future<void> stopBleScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
    _isScanningBle = false;
    notifyListeners();
  }

  /// Connect to a discovered BLE ESP32 device and find Nordic UART or HM-10 TX characteristic
  Future<bool> connectBleDevice(BluetoothDevice device) async {
    await stopBleScan();
    await disconnect();
    _transport = Esp32TransportType.ble;
    final displayName = device.platformName.isNotEmpty
        ? device.platformName
        : device.remoteId.str;
    _statusText = 'جاري الاقتران بـ $displayName ...';
    notifyListeners();

    try {
      await device.connect(timeout: const Duration(seconds: 8));
      final services = await device.discoverServices();

      BluetoothCharacteristic? foundChar;
      final targetSvc = _config.bleServiceUuid.toLowerCase();
      final targetChar = _config.bleTxCharUuid.toLowerCase();

      for (final svc in services) {
        final svcId = svc.uuid.str.toLowerCase();
        if (svcId == targetSvc ||
            svcId.contains('ffe0') ||
            svcId.contains('6e400001')) {
          for (final ch in svc.characteristics) {
            final chId = ch.uuid.str.toLowerCase();
            if (chId == targetChar ||
                ch.properties.write ||
                ch.properties.writeWithoutResponse) {
              foundChar = ch;
              break;
            }
          }
        }
        if (foundChar != null) break;
      }

      if (foundChar == null) {
        await device.disconnect();
        _statusText = 'لم يتم العثور على قناة UART للكتابة في الجهاز $displayName';
        notifyListeners();
        return false;
      }

      _bleDevice = device;
      _bleTxChar = foundChar;
      _connected = true;
      _statusText = 'متصل عبر Bluetooth BLE ($displayName) ✓';

      _bleStateSub = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected && _connected) {
          _handleUnexpectedDisconnect('انقطع اتصال البلوتوث مع $displayName');
        }
      });

      notifyListeners();
      return true;
    } catch (_) {
      _connected = false;
      _statusText = 'فشل الاقتران عبر البلوتوث مع $displayName';
      notifyListeners();
      return false;
    }
  }

  Future<void> disconnect() async {
    _statusPollTimer?.cancel();
    _statusPollTimer = null;

    if (_tcpSocket != null) {
      try {
        _tcpSocket!.destroy();
      } catch (_) {}
      _tcpSocket = null;
    }

    await _bleStateSub?.cancel();
    _bleStateSub = null;
    if (_bleDevice != null) {
      try {
        await _bleDevice!.disconnect();
      } catch (_) {}
      _bleDevice = null;
      _bleTxChar = null;
    }

    _connected = false;
    _remoteEmergency = false;
    _lastRssi = null;
    _statusText = 'تم قطع الاتصال';
    notifyListeners();
  }

  void _handleUnexpectedDisconnect(String message) {
    _statusPollTimer?.cancel();
    _tcpSocket = null;
    _bleDevice = null;
    _bleTxChar = null;
    _connected = false;
    _statusText = message;
    notifyListeners();
  }

  /// Compute Differential Drive PWM & Safety Brake state from live MotionData
  void updateFromMotion(MotionData motion) {
    // The biometric Deadman brake belongs to gaze/head modes. In voice mode the
    // safety guarantee is the spoken-command TTL, so a closed eye (or an idle
    // camera) must not fight the microphone.
    final isEyeClosed = !motion.eyeData.eyeOpen &&
        motion.controlMode != WheelchairControlMode.headOnly &&
        motion.controlMode != WheelchairControlMode.voiceOnly;
    final safetyEngaged = _emergencyStop || isEyeClosed;

    final safetyReason = _emergencyStop
        ? 'زر الطوارئ E-STOP مفعل'
        : isEyeClosed
            ? 'إغلاق العينين (Deadman Safety Brake)'
            : '';

    final effectiveCmd =
        safetyEngaged ? WheelchairCommand.stop : motion.command;

    final maxPwm = (255.0 * (_config.maxSpeedPercent / 100.0)).round().clamp(40, 255);
    final minPwm = _config.minStartingPwm.clamp(0, maxPwm);

    final pitchRatio = ((motion.pitchMag > 0 ? motion.pitchMag : 15.0) / 25.0)
        .clamp(0.45, 1.0);
    final rollRatio = ((motion.rollMag > 0 ? motion.rollMag : 15.0) / 25.0)
        .clamp(0.45, 1.0);

    int leftPwm = 0;
    int rightPwm = 0;
    MotorDirection leftDir = MotorDirection.brake;
    MotorDirection rightDir = MotorDirection.brake;

    if (!safetyEngaged) {
      switch (effectiveCmd) {
        case WheelchairCommand.forward:
          final pwm = (minPwm + (maxPwm - minPwm) * pitchRatio).round();
          leftPwm = pwm;
          rightPwm = pwm;
          leftDir = MotorDirection.fwd;
          rightDir = MotorDirection.fwd;
          break;
        case WheelchairCommand.backward:
          // Safety reverse cap: 75% of forward speed
          final pwm =
              ((minPwm + (maxPwm - minPwm) * pitchRatio) * 0.75).round();
          leftPwm = pwm;
          rightPwm = pwm;
          leftDir = MotorDirection.rev;
          rightDir = MotorDirection.rev;
          break;
        case WheelchairCommand.left:
          // High-torque differential left turn
          final outer = (minPwm + (maxPwm - minPwm) * rollRatio).round();
          final inner = (outer * 0.65).round();
          leftPwm = inner;
          rightPwm = outer;
          leftDir = MotorDirection.rev;
          rightDir = MotorDirection.fwd;
          break;
        case WheelchairCommand.right:
          // High-torque differential right turn
          final outer = (minPwm + (maxPwm - minPwm) * rollRatio).round();
          final inner = (outer * 0.65).round();
          leftPwm = outer;
          rightPwm = inner;
          leftDir = MotorDirection.fwd;
          rightDir = MotorDirection.rev;
          break;
        case WheelchairCommand.stop:
          leftPwm = 0;
          rightPwm = 0;
          leftDir = MotorDirection.brake;
          rightDir = MotorDirection.brake;
          break;
      }
    }

    final speedPct = (((leftPwm + rightPwm) / (2.0 * 255.0)) * 100.0).round();
    final prevCmd = _motorState.command;
    final prevDeadman = _motorState.deadmanActive;

    _motorState = MotorDriveState(
      command: effectiveCmd,
      leftPwm: leftPwm,
      rightPwm: rightPwm,
      leftDir: leftDir,
      rightDir: rightDir,
      deadmanActive: isEyeClosed,
      emergencyStop: _emergencyStop,
      safetyReason: safetyReason,
      speedPercent: speedPct,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );

    // Transmit immediately on command change or Deadman activation
    if ((prevCmd != effectiveCmd || prevDeadman != isEyeClosed) &&
        status.connected &&
        _config.autoTransmit) {
      unawaited(transmitCurrentPacket(force: true));
    }

    notifyListeners();
  }

  /// Manual motor override D-Pad testing
  Future<void> sendManualOverride(WheelchairCommand cmd) async {
    final synthetic = MotionData(
      pitch: cmd == WheelchairCommand.forward
          ? 22.0
          : cmd == WheelchairCommand.backward
              ? -22.0
              : 0.0,
      roll: cmd == WheelchairCommand.right
          ? 20.0
          : cmd == WheelchairCommand.left
              ? -20.0
              : 0.0,
      command: cmd,
      headCommand: cmd,
      eyeCommand: cmd,
      controlMode: WheelchairControlMode.headOnly,
      source: ControlSource.manual,
      eyeData: EyeTrackingData.initial(),
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    updateFromMotion(synthetic);
    await transmitCurrentPacket(force: true);
  }

  /// Format outbound packet according to selected protocol
  String formatOutboundPayload(
    MotorDriveState state, [
    PacketProtocol? protocol,
  ]) {
    final activeProtocol = protocol ?? _config.packetProtocol;
    final cmd = state.command.code;
    final l = state.leftPwm;
    final r = state.rightPwm;
    final brake = (state.deadmanActive || state.emergencyStop) ? 1 : 0;
    final lSign = state.leftDir == MotorDirection.rev ? '-' : '';
    final rSign = state.rightDir == MotorDirection.rev ? '-' : '';

    switch (activeProtocol) {
      case PacketProtocol.rawChar:
        return cmd;
      case PacketProtocol.stringKv:
        return 'CMD:$cmd,L:$lSign$l,R:$rSign$r,B:$brake\n';
      case PacketProtocol.json:
        return '${jsonEncode({
              'cmd': cmd,
              'l': state.leftDir == MotorDirection.rev ? -l : l,
              'r': state.rightDir == MotorDirection.rev ? -r : r,
              'brake': brake,
              'ts': state.timestampMs ~/ 1000,
            })}\n';
      case PacketProtocol.binaryHex:
        final cmdByte = cmd.codeUnitAt(0);
        final lByte = l & 0xFF;
        final rByte = r & 0xFF;
        final flagByte = (state.leftDir == MotorDirection.rev ? 0x01 : 0x00) |
            (state.rightDir == MotorDirection.rev ? 0x02 : 0x00) |
            (brake == 1 ? 0x04 : 0x00);
        String hex(int v) =>
            '0x${v.toRadixString(16).padLeft(2, '0').toUpperCase()}';
        return '0xAA ${hex(cmdByte)} ${hex(lByte)} ${hex(rByte)} ${hex(flagByte)} 0x55';
    }
  }

  Future<void> _sendImmediateControlChar(String charCode) async {
    if (!status.connected) return;
    try {
      if (_transport == Esp32TransportType.wifiTcp && _tcpSocket != null) {
        _tcpSocket!.write('$charCode\n');
      } else if (_transport == Esp32TransportType.wifiHttp) {
        final uri = Uri.parse(
          'http://${_config.wifiIp}:${_config.wifiHttpPort}/cmd?val=$charCode',
        );
        await http.get(uri).timeout(const Duration(milliseconds: 600));
      } else if (_transport == Esp32TransportType.ble && _bleTxChar != null) {
        await _bleTxChar!.write(
          utf8.encode('$charCode\n'),
          withoutResponse: _bleTxChar!.properties.writeWithoutResponse,
        );
      }
    } catch (_) {
      _txErrors++;
    }
  }

  Future<void> transmitCurrentPacket({bool force = false}) async {
    final payload = formatOutboundPayload(_motorState);
    final now = DateTime.now();

    // Smart deduplication: avoid flooding identical packets faster than heartbeat
    if (!force &&
        payload == _lastSentPayload &&
        now.difference(_lastSendAt).inMilliseconds <
            ProtocolConstants.wifiHeartbeatMs) {
      return;
    }

    _lastSentPayload = payload;
    _lastSendAt = now;

    final sw = Stopwatch()..start();
    _packetIndex++;
    _txPackets++;
    bool ok = true;

    try {
      switch (_transport) {
        case Esp32TransportType.wifiHttp:
          if (_connected) {
            final cmd = _motorState.command.code;
            final uri = Uri.parse(
              'http://${_config.wifiIp}:${_config.wifiHttpPort}/cmd?val=$cmd&l=${_motorState.leftPwm}&r=${_motorState.rightPwm}',
            );
            final resp = await http
                .get(uri)
                .timeout(const Duration(milliseconds: 600));
            ok = resp.statusCode == 200;
          }
          break;

        case Esp32TransportType.wifiTcp:
          if (_connected && _tcpSocket != null) {
            final line = payload.endsWith('\n') ? payload : '$payload\n';
            _tcpSocket!.write(line);
          }
          break;

        case Esp32TransportType.ble:
          if (_connected && _bleTxChar != null) {
            final bytes = utf8.encode(payload);
            await _bleTxChar!.write(
              bytes,
              withoutResponse: _bleTxChar!.properties.writeWithoutResponse,
            );
          }
          break;

        case Esp32TransportType.virtual:
          // Virtual loopback succeeds locally
          break;
      }
    } catch (_) {
      ok = false;
      _txErrors++;
    }

    sw.stop();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}.${now.millisecond.toString().padLeft(3, '0')}';
    _packetLogs.insert(
      0,
      OutboundPacketLog(
        id: 'tx-$_packetIndex-${now.microsecondsSinceEpoch}',
        timestamp: ts,
        packetIndex: _packetIndex,
        payload: payload.trim(),
        transport: _transport,
        bytes: payload.length,
        latencyMs: double.parse((sw.elapsedMicroseconds / 1000.0).toStringAsFixed(1)),
        success: ok,
      ),
    );
    if (_packetLogs.length > _maxLogs) {
      _packetLogs.removeLast();
    }

    notifyListeners();
  }

  void clearLogs() {
    _packetLogs.clear();
    _packetIndex = 0;
    _txPackets = 0;
    _txErrors = 0;
    notifyListeners();
  }

  void _restartTxTimer() {
    _txTimer?.cancel();
    final intervalMs = (1000 / _config.txRateHz.clamp(1, 50)).round();
    _txTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      if (_config.autoTransmit && status.connected) {
        unawaited(transmitCurrentPacket());
      }
    });
  }

  void _startStatusPoller() {
    _statusPollTimer?.cancel();
    _statusPollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!_connected ||
          (_transport != Esp32TransportType.wifiHttp &&
              _transport != Esp32TransportType.wifiTcp)) {
        return;
      }
      try {
        final uri = Uri.parse(
          'http://${_config.wifiIp}:${_config.wifiHttpPort}/status',
        );
        final resp = await http.get(uri).timeout(const Duration(seconds: 2));
        if (resp.statusCode == 200) {
          _parseStatusJson(resp.body);
          notifyListeners();
        }
      } catch (_) {}
    });
  }

  void _parseStatusJson(String body) {
    try {
      final map = jsonDecode(body) as Map<String, dynamic>;
      _remoteEmergency = map['emergency'] == true;
      if (map['rssi'] is num) {
        _lastRssi = (map['rssi'] as num).toInt();
      }
    } catch (_) {}
  }

  /// Parse ESP32/MPU6050 serial/telemetry strings (dP/dR/CMD, Pitch/Roll, JSON)
  static ParsedHardwareTelemetry? parseHardwareLine(String line) {
    final clean = line.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ').trim();
    if (clean.isEmpty) return null;

    // 1. Primary ESP32 format: dP=+18.5 dR=-2.4 | pMag=18.5 rMag=2.4 | CMD='F'
    final dp = RegExp(r'dP\s*[:=]\s*([+-]?\d+(?:\.\d+)?)', caseSensitive: false)
        .firstMatch(clean);
    final dr = RegExp(r'dR\s*[:=]\s*([+-]?\d+(?:\.\d+)?)', caseSensitive: false)
        .firstMatch(clean);
    final cmdMatch =
        RegExp(r'''CMD\s*[:=]\s*['"]?([FBLRS])['"]?''', caseSensitive: false)
            .firstMatch(clean);

    if (dp != null && dr != null) {
      final pitch = double.parse(dp.group(1)!);
      final roll = double.parse(dr.group(1)!);
      final cmd = cmdMatch != null
          ? WheelchairCommand.fromCode(cmdMatch.group(1))
          : _inferCommand(pitch, roll);
      return ParsedHardwareTelemetry(
        pitch: pitch,
        roll: roll,
        yaw: 0.0,
        command: cmd,
        raw: clean,
      );
    }

    // 2. JSON format
    if (clean.startsWith('{') && clean.endsWith('}')) {
      try {
        final json = jsonDecode(clean) as Map<String, dynamic>;
        final pitch = (json['pitch'] as num?)?.toDouble() ??
            (json['dP'] as num?)?.toDouble() ??
            0.0;
        final roll = (json['roll'] as num?)?.toDouble() ??
            (json['dR'] as num?)?.toDouble() ??
            0.0;
        final yaw = (json['yaw'] as num?)?.toDouble() ?? 0.0;
        final cmd = json['cmd'] != null || json['CMD'] != null
            ? WheelchairCommand.fromCode((json['cmd'] ?? json['CMD']).toString())
            : _inferCommand(pitch, roll);
        return ParsedHardwareTelemetry(
          pitch: pitch,
          roll: roll,
          yaw: yaw,
          command: cmd,
          raw: clean,
        );
      } catch (_) {}
    }

    return null;
  }

  static WheelchairCommand _inferCommand(double pitch, double roll) {
    const threshold = 12.0;
    if (pitch >= threshold) return WheelchairCommand.forward;
    if (pitch <= -threshold) return WheelchairCommand.backward;
    if (roll <= -threshold) return WheelchairCommand.left;
    if (roll >= threshold) return WheelchairCommand.right;
    return WheelchairCommand.stop;
  }

  /// Generates clean, complete, non-blocking Arduino C++ sketch matching configured pins
  String generateArduinoCode() {
    final c = _config;
    return '''/*
 * ESP32 Smart Wheelchair — Non-Blocking Wi-Fi & TCP Firmware (Core 3.x)
 * Generated by Smart Wheelchair 3D Flutter App
 * Driver: ${c.driverType.label}
 * Right Motor (ENA=${c.pinMotorR_PWM}, IN1=${c.pinMotorR_DIR1}, IN2=${c.pinMotorR_DIR2})
 * Left  Motor (ENB=${c.pinMotorL_PWM}, IN3=${c.pinMotorL_DIR1}, IN4=${c.pinMotorL_DIR2})
 * Buzzer=D${c.pinBuzzer}, Emergency Button=D${c.pinEmergency}, Status LED=D2
 */

#include <WiFi.h>
#include <WebServer.h>
#include <NetworkClient.h>

const char* WIFI_SSID     = "${c.wifiSsid}";
const char* WIFI_PASSWORD = "${c.wifiPass}";
const char* AP_SSID       = "ESP32-Wheelchair-WiFi";
const char* AP_PASSWORD   = "12345678";

#define PIN_ENA_RIGHT  ${c.pinMotorR_PWM}
#define PIN_IN1_RIGHT  ${c.pinMotorR_DIR1}
#define PIN_IN2_RIGHT  ${c.pinMotorR_DIR2}
#define PIN_ENB_LEFT   ${c.pinMotorL_PWM}
#define PIN_IN3_LEFT   ${c.pinMotorL_DIR1}
#define PIN_IN4_LEFT   ${c.pinMotorL_DIR2}
#define PIN_LED_RED     2
#define PIN_BUZZER      ${c.pinBuzzer}
#define PIN_EMERGENCY   ${c.pinEmergency}

const uint32_t PWM_FREQ       = ${c.pwmFrequency};
const uint8_t  PWM_RESOLUTION = 8;
const int SPEED_MAX           = 255;
const int SPEED_DEFAULT       = ${(255 * c.maxSpeedPercent / 100).round().clamp(100, 255)};
const int SPEED_TURN          = 255;
const int DIR_FWD             = -1;
const int DIR_REV             =  1;
const int LED_DUTY_STANDBY    = 25;

const unsigned long SAFETY_TIMEOUT_MS = 3000;
const unsigned long DEBOUNCE_DELAY_MS = 60;
const size_t MAX_LINE_LEN             = 160;

unsigned long lastCommandTime = 0;
bool isEmergency = false;
char currentCommand = 'S';
int currentLeftPwm = 0;
int currentRightPwm = 0;
int lastButtonReading = HIGH;
int buttonState = HIGH;
unsigned long lastDebounceTime = 0;
unsigned long lastBlinkTime = 0;
bool blinkState = false;

WebServer server(${c.wifiHttpPort});
WiFiServer tcpServer(${c.wifiTcpPort});
NetworkClient activeTcpClient;
String tcpLineBuffer = "";
String serialLineBuffer = "";

void toggleEmergency();

void stopMotors() {
  digitalWrite(PIN_IN1_RIGHT, LOW);
  digitalWrite(PIN_IN2_RIGHT, LOW);
  digitalWrite(PIN_IN3_LEFT, LOW);
  digitalWrite(PIN_IN4_LEFT, LOW);
  ledcWrite(PIN_ENA_RIGHT, 0);
  ledcWrite(PIN_ENB_LEFT, 0);
  currentLeftPwm = 0;
  currentRightPwm = 0;
  currentCommand = 'S';
}

void driveMotors(int leftSpeed, int rightSpeed, int leftDir, int rightDir) {
  if (isEmergency) { stopMotors(); return; }
  leftSpeed  = constrain(leftSpeed, 0, SPEED_MAX);
  rightSpeed = constrain(rightSpeed, 0, SPEED_MAX);

  digitalWrite(PIN_IN1_RIGHT, rightDir > 0 ? HIGH : LOW);
  digitalWrite(PIN_IN2_RIGHT, rightDir < 0 ? HIGH : LOW);
  digitalWrite(PIN_IN3_LEFT,  leftDir  > 0 ? HIGH : LOW);
  digitalWrite(PIN_IN4_LEFT,  leftDir  < 0 ? HIGH : LOW);

  ledcWrite(PIN_ENA_RIGHT, rightSpeed);
  ledcWrite(PIN_ENB_LEFT,  leftSpeed);
  currentLeftPwm  = leftSpeed;
  currentRightPwm = rightSpeed;
  lastCommandTime = millis();
}

void toggleEmergency() {
  isEmergency = !isEmergency;
  stopMotors();
  if (isEmergency) {
    tone(PIN_BUZZER, 2000, 350);
  } else {
    ledcWrite(PIN_LED_RED, LED_DUTY_STANDBY);
    tone(PIN_BUZZER, 1500, 100);
  }
}

void processCommand(char cmd, int customL = -1, int customR = -1) {
  cmd = toupper(cmd);
  if (cmd == 'E') { toggleEmergency(); return; }
  if (isEmergency && cmd != 'S') { stopMotors(); return; }
  bool changed = (cmd != currentCommand);
  currentCommand = cmd;
  lastCommandTime = millis();
  int spdL = (customL > 0) ? constrain(customL, 0, SPEED_MAX) : SPEED_DEFAULT;
  int spdR = (customR > 0) ? constrain(customR, 0, SPEED_MAX) : SPEED_DEFAULT;

  switch (cmd) {
    case 'F': if (changed) tone(PIN_BUZZER, 1200, 40); driveMotors(spdL, spdR, DIR_FWD, DIR_FWD); break;
    case 'B': if (changed) tone(PIN_BUZZER,  800, 60); driveMotors(spdL, spdR, DIR_REV, DIR_REV); break;
    case 'L': if (changed) tone(PIN_BUZZER, 1500, 30); driveMotors(customL > 0 ? spdL : SPEED_TURN, customR > 0 ? spdR : SPEED_TURN, DIR_REV, DIR_FWD); break;
    case 'R': if (changed) tone(PIN_BUZZER, 1500, 30); driveMotors(customL > 0 ? spdL : SPEED_TURN, customR > 0 ? spdR : SPEED_TURN, DIR_FWD, DIR_REV); break;
    default:  stopMotors(); break;
  }
}

void parseIncomingPacket(String payload) {
  payload.trim();
  if (payload.length() == 0) return;
  if (payload.length() == 1) { processCommand(payload.charAt(0)); return; }
  if (payload.startsWith("{")) {
    int bIdx = payload.indexOf("\\"brake\\":");
    if (bIdx >= 0 && payload.substring(bIdx + 8).toInt() == 1) { processCommand('S'); return; }
    int cIdx = payload.indexOf("\\"cmd\\":\\"");
    if (cIdx >= 0 && payload.length() > (unsigned int)(cIdx + 7)) {
      int lIdx = payload.indexOf("\\"l\\":");
      int rIdx = payload.indexOf("\\"r\\":");
      processCommand(payload.charAt(cIdx + 7),
        lIdx >= 0 ? abs(payload.substring(lIdx + 4).toInt()) : -1,
        rIdx >= 0 ? abs(payload.substring(rIdx + 4).toInt()) : -1);
      return;
    }
  }
  int bIdx = payload.indexOf(",B:");
  if (bIdx >= 0 && payload.substring(bIdx + 3).toInt() == 1) { processCommand('S'); return; }
  int cIdx = payload.indexOf("CMD:");
  if (cIdx >= 0 && payload.length() > (unsigned int)(cIdx + 4)) {
    int lIdx = payload.indexOf(",L:");
    int rIdx = payload.indexOf(",R:");
    processCommand(payload.charAt(cIdx + 4),
      lIdx >= 0 ? abs(payload.substring(lIdx + 3).toInt()) : -1,
      rIdx >= 0 ? abs(payload.substring(rIdx + 3).toInt()) : -1);
  }
}

void pollTcpNonBlocking() {
  if (!activeTcpClient || !activeTcpClient.connected()) {
    if (activeTcpClient) { activeTcpClient.stop(); tcpLineBuffer = ""; }
    NetworkClient incoming = tcpServer.accept();
    if (incoming) { activeTcpClient = incoming; tcpLineBuffer = ""; }
    return;
  }
  int budget = 64;
  while (activeTcpClient.available() > 0 && budget-- > 0) {
    char ch = (char)activeTcpClient.read();
    if (ch == '\\n' || ch == '\\r') {
      if (tcpLineBuffer.length() > 0) { parseIncomingPacket(tcpLineBuffer); tcpLineBuffer = ""; }
    } else if (tcpLineBuffer.length() < MAX_LINE_LEN) {
      tcpLineBuffer += ch;
    } else {
      tcpLineBuffer = "";
    }
  }
}

void sendCors() {
  server.sendHeader("Access-Control-Allow-Origin", "*");
  server.sendHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
  server.sendHeader("Access-Control-Allow-Headers", "*");
}

void handleOptions() { sendCors(); server.send(204); }

void handleCmd() {
  if (server.hasArg("val")) {
    String val = server.arg("val");
    int l = server.hasArg("l") ? server.arg("l").toInt() : -1;
    int r = server.hasArg("r") ? server.arg("r").toInt() : -1;
    if (val.length() == 1) processCommand(val.charAt(0), l, r);
    else parseIncomingPacket(val);
  } else if (server.hasArg("plain")) {
    parseIncomingPacket(server.arg("plain"));
  }
  sendCors();
  server.send(200, "application/json",
    "{\\"status\\":\\"ok\\",\\"command\\":\\"" + String(currentCommand) +
    "\\",\\"emergency\\":" + String(isEmergency ? "true" : "false") + "}");
}

void handleStatus() {
  sendCors();
  bool isAp = (WiFi.getMode() == WIFI_AP);
  String ip = isAp ? WiFi.softAPIP().toString() : WiFi.localIP().toString();
  server.send(200, "application/json",
    "{\\"command\\":\\"" + String(currentCommand) +
    "\\",\\"emergency\\":" + String(isEmergency ? "true" : "false") +
    ",\\"left_pwm\\":" + String(currentLeftPwm) +
    ",\\"right_pwm\\":" + String(currentRightPwm) +
    ",\\"rssi\\":" + String(isAp ? 0 : WiFi.RSSI()) +
    ",\\"ip\\":\\"" + ip + "\\"}");
}

void setup() {
  Serial.begin(115200);
  pinMode(PIN_IN1_RIGHT, OUTPUT);
  pinMode(PIN_IN2_RIGHT, OUTPUT);
  pinMode(PIN_IN3_LEFT, OUTPUT);
  pinMode(PIN_IN4_LEFT, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);
  pinMode(PIN_EMERGENCY, INPUT_PULLUP);
  ledcAttach(PIN_ENA_RIGHT, PWM_FREQ, PWM_RESOLUTION);
  ledcAttach(PIN_ENB_LEFT,  PWM_FREQ, PWM_RESOLUTION);
  ledcAttach(PIN_LED_RED,   PWM_FREQ, PWM_RESOLUTION);
  ledcWrite(PIN_LED_RED, LED_DUTY_STANDBY);
  stopMotors();

  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  unsigned long t0 = millis();
  while (millis() - t0 < 8000 && WiFi.status() != WL_CONNECTED) delay(300);
  if (WiFi.status() != WL_CONNECTED) {
    WiFi.mode(WIFI_AP);
    WiFi.softAP(AP_SSID, AP_PASSWORD);
  }
  server.enableCORS(true);
  server.on("/cmd", HTTP_GET, handleCmd);
  server.on("/cmd", HTTP_POST, handleCmd);
  server.on("/cmd", HTTP_OPTIONS, handleOptions);
  server.on("/status", HTTP_GET, handleStatus);
  server.on("/status", HTTP_OPTIONS, handleOptions);
  server.begin();
  tcpServer.begin();
  tcpServer.setNoDelay(true);
}

void loop() {
  unsigned long now = millis();
  server.handleClient();
  pollTcpNonBlocking();
  while (Serial.available() > 0) {
    char ch = (char)Serial.read();
    if (ch == '\\n' || ch == '\\r') {
      if (serialLineBuffer.length() > 0) { parseIncomingPacket(serialLineBuffer); serialLineBuffer = ""; }
    } else if (serialLineBuffer.length() < MAX_LINE_LEN) serialLineBuffer += ch;
  }
  int reading = digitalRead(PIN_EMERGENCY);
  if (reading != lastButtonReading) lastDebounceTime = now;
  if ((now - lastDebounceTime) > DEBOUNCE_DELAY_MS && reading != buttonState) {
    buttonState = reading;
    if (buttonState == LOW) toggleEmergency();
  }
  lastButtonReading = reading;
  if (currentCommand != 'S' && (now - lastCommandTime > SAFETY_TIMEOUT_MS)) stopMotors();
  if (isEmergency && now - lastBlinkTime > 200) {
    lastBlinkTime = now;
    blinkState = !blinkState;
    ledcWrite(PIN_LED_RED, blinkState ? 255 : 0);
    if (blinkState) tone(PIN_BUZZER, 2000, 50);
  }
}
''';
  }

  @override
  void dispose() {
    _txTimer?.cancel();
    _statusPollTimer?.cancel();
    _bleScanSub?.cancel();
    _bleStateSub?.cancel();
    _tcpSocket?.destroy();
    super.dispose();
  }
}
