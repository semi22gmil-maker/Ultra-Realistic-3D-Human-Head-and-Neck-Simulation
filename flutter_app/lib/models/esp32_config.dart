import '../core/constants/protocol_constants.dart';

enum Esp32TransportType {
  wifiHttp('Wi-Fi HTTP REST (Port 80)'),
  wifiTcp('Wi-Fi TCP فوري (Port 81)'),
  ble('Bluetooth BLE UART'),
  virtual('محاكي افتراضي (Loopback)');

  const Esp32TransportType(this.arLabel);
  final String arLabel;
}

enum PacketProtocol {
  stringKv('string_kv', 'نص مهيكل (CMD:F,L:200,R:200,B:0)'),
  rawChar('raw_char', 'حرف مفرد (F / B / L / R / S)'),
  json('json', 'JSON Payload'),
  binaryHex('binary_hex', 'Hex Binary Frame');

  const PacketProtocol(this.key, this.label);
  final String key;
  final String label;

  static PacketProtocol fromKey(String? key) {
    return PacketProtocol.values.firstWhere(
      (e) => e.key == key,
      orElse: () => PacketProtocol.stringKv,
    );
  }
}

enum MotorDriverType {
  l298n('L298N', 'L298N Dual H-Bridge (2A)'),
  bts7960('BTS7960', 'BTS7960 High-Power (43A)'),
  cytronMdd10a('Cytron_MDD10A', 'Cytron MDD10A (PWM + DIR)'),
  drv8833('DRV8833', 'DRV8833 Low Voltage');

  const MotorDriverType(this.code, this.label);
  final String code;
  final String label;

  static MotorDriverType fromCode(String? code) {
    return MotorDriverType.values.firstWhere(
      (e) => e.code == code,
      orElse: () => MotorDriverType.l298n,
    );
  }
}

class Esp32HardwareConfig {
  const Esp32HardwareConfig({
    this.wifiMode = 'access_point',
    this.wifiSsid = 'ESP32-Wheelchair-WiFi',
    this.wifiPass = '12345678',
    this.wifiIp = ProtocolConstants.defaultEsp32Ip,
    this.wifiHttpPort = ProtocolConstants.defaultEsp32HttpPort,
    this.wifiTcpPort = ProtocolConstants.defaultEsp32TcpPort,
    this.relayServerUrl = ProtocolConstants.defaultRelayServerUrl,
    this.bleDeviceName = ProtocolConstants.defaultBleDeviceName,
    this.bleServiceUuid = ProtocolConstants.nordicUartServiceUuid,
    this.bleTxCharUuid = ProtocolConstants.nordicUartTxCharUuid,
    this.driverType = MotorDriverType.l298n,
    this.pwmFrequency = 5000,
    this.maxSpeedPercent = 82,
    this.minStartingPwm = 60,
    this.pinMotorR_PWM = ProtocolConstants.pinRightEnaPwm,
    this.pinMotorR_DIR1 = ProtocolConstants.pinRightIn1,
    this.pinMotorR_DIR2 = ProtocolConstants.pinRightIn2,
    this.pinMotorL_PWM = ProtocolConstants.pinLeftEnbPwm,
    this.pinMotorL_DIR1 = ProtocolConstants.pinLeftIn3,
    this.pinMotorL_DIR2 = ProtocolConstants.pinLeftIn4,
    this.pinBuzzer = ProtocolConstants.pinBuzzer,
    this.pinEmergency = ProtocolConstants.pinEmergencyButton,
    this.pinMpuSda = ProtocolConstants.pinMpuSda,
    this.pinMpuScl = ProtocolConstants.pinMpuScl,
    this.packetProtocol = PacketProtocol.stringKv,
    this.txRateHz = 15,
    this.autoTransmit = true,
  });

  final String wifiMode; // 'station' or 'access_point'
  final String wifiSsid;
  final String wifiPass;
  final String wifiIp;
  final int wifiHttpPort;
  final int wifiTcpPort;
  final String relayServerUrl;

  final String bleDeviceName;
  final String bleServiceUuid;
  final String bleTxCharUuid;

  final MotorDriverType driverType;
  final int pwmFrequency;
  final int maxSpeedPercent;
  final int minStartingPwm;

  // ignore: non_constant_identifier_names
  final int pinMotorR_PWM;
  // ignore: non_constant_identifier_names
  final int pinMotorR_DIR1;
  // ignore: non_constant_identifier_names
  final int pinMotorR_DIR2;
  // ignore: non_constant_identifier_names
  final int pinMotorL_PWM;
  // ignore: non_constant_identifier_names
  final int pinMotorL_DIR1;
  // ignore: non_constant_identifier_names
  final int pinMotorL_DIR2;
  final int pinBuzzer;
  final int pinEmergency;
  final int pinMpuSda;
  final int pinMpuScl;

  final PacketProtocol packetProtocol;
  final int txRateHz;
  final bool autoTransmit;

  Esp32HardwareConfig copyWith({
    String? wifiMode,
    String? wifiSsid,
    String? wifiPass,
    String? wifiIp,
    int? wifiHttpPort,
    int? wifiTcpPort,
    String? relayServerUrl,
    String? bleDeviceName,
    String? bleServiceUuid,
    String? bleTxCharUuid,
    MotorDriverType? driverType,
    int? pwmFrequency,
    int? maxSpeedPercent,
    int? minStartingPwm,
    int? pinMotorR_PWM,
    int? pinMotorR_DIR1,
    int? pinMotorR_DIR2,
    int? pinMotorL_PWM,
    int? pinMotorL_DIR1,
    int? pinMotorL_DIR2,
    int? pinBuzzer,
    int? pinEmergency,
    int? pinMpuSda,
    int? pinMpuScl,
    PacketProtocol? packetProtocol,
    int? txRateHz,
    bool? autoTransmit,
  }) {
    return Esp32HardwareConfig(
      wifiMode: wifiMode ?? this.wifiMode,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      wifiPass: wifiPass ?? this.wifiPass,
      wifiIp: wifiIp ?? this.wifiIp,
      wifiHttpPort: wifiHttpPort ?? this.wifiHttpPort,
      wifiTcpPort: wifiTcpPort ?? this.wifiTcpPort,
      relayServerUrl: relayServerUrl ?? this.relayServerUrl,
      bleDeviceName: bleDeviceName ?? this.bleDeviceName,
      bleServiceUuid: bleServiceUuid ?? this.bleServiceUuid,
      bleTxCharUuid: bleTxCharUuid ?? this.bleTxCharUuid,
      driverType: driverType ?? this.driverType,
      pwmFrequency: pwmFrequency ?? this.pwmFrequency,
      maxSpeedPercent: maxSpeedPercent ?? this.maxSpeedPercent,
      minStartingPwm: minStartingPwm ?? this.minStartingPwm,
      pinMotorR_PWM: pinMotorR_PWM ?? this.pinMotorR_PWM,
      pinMotorR_DIR1: pinMotorR_DIR1 ?? this.pinMotorR_DIR1,
      pinMotorR_DIR2: pinMotorR_DIR2 ?? this.pinMotorR_DIR2,
      pinMotorL_PWM: pinMotorL_PWM ?? this.pinMotorL_PWM,
      pinMotorL_DIR1: pinMotorL_DIR1 ?? this.pinMotorL_DIR1,
      pinMotorL_DIR2: pinMotorL_DIR2 ?? this.pinMotorL_DIR2,
      pinBuzzer: pinBuzzer ?? this.pinBuzzer,
      pinEmergency: pinEmergency ?? this.pinEmergency,
      pinMpuSda: pinMpuSda ?? this.pinMpuSda,
      pinMpuScl: pinMpuScl ?? this.pinMpuScl,
      packetProtocol: packetProtocol ?? this.packetProtocol,
      txRateHz: txRateHz ?? this.txRateHz,
      autoTransmit: autoTransmit ?? this.autoTransmit,
    );
  }

  Map<String, dynamic> toJson() => {
        'wifiMode': wifiMode,
        'wifiSsid': wifiSsid,
        'wifiPass': wifiPass,
        'wifiIp': wifiIp,
        'wifiHttpPort': wifiHttpPort,
        'wifiTcpPort': wifiTcpPort,
        'relayServerUrl': relayServerUrl,
        'bleDeviceName': bleDeviceName,
        'bleServiceUuid': bleServiceUuid,
        'bleTxCharUuid': bleTxCharUuid,
        'driverType': driverType.code,
        'pwmFrequency': pwmFrequency,
        'maxSpeedPercent': maxSpeedPercent,
        'minStartingPwm': minStartingPwm,
        'pinMotorR_PWM': pinMotorR_PWM,
        'pinMotorR_DIR1': pinMotorR_DIR1,
        'pinMotorR_DIR2': pinMotorR_DIR2,
        'pinMotorL_PWM': pinMotorL_PWM,
        'pinMotorL_DIR1': pinMotorL_DIR1,
        'pinMotorL_DIR2': pinMotorL_DIR2,
        'pinBuzzer': pinBuzzer,
        'pinEmergency': pinEmergency,
        'pinMpuSda': pinMpuSda,
        'pinMpuScl': pinMpuScl,
        'packetProtocol': packetProtocol.key,
        'txRateHz': txRateHz,
        'autoTransmit': autoTransmit,
      };

  factory Esp32HardwareConfig.fromJson(Map<String, dynamic> json) {
    return Esp32HardwareConfig(
      wifiMode: (json['wifiMode'] as String?) ?? 'access_point',
      wifiSsid: (json['wifiSsid'] as String?) ?? 'ESP32-Wheelchair-WiFi',
      wifiPass: (json['wifiPass'] as String?) ?? '12345678',
      wifiIp: (json['wifiIp'] as String?) ?? ProtocolConstants.defaultEsp32Ip,
      wifiHttpPort:
          (json['wifiHttpPort'] as num?)?.toInt() ?? ProtocolConstants.defaultEsp32HttpPort,
      wifiTcpPort:
          (json['wifiTcpPort'] as num?)?.toInt() ?? ProtocolConstants.defaultEsp32TcpPort,
      relayServerUrl:
          (json['relayServerUrl'] as String?) ?? ProtocolConstants.defaultRelayServerUrl,
      bleDeviceName:
          (json['bleDeviceName'] as String?) ?? ProtocolConstants.defaultBleDeviceName,
      bleServiceUuid:
          (json['bleServiceUuid'] as String?) ?? ProtocolConstants.nordicUartServiceUuid,
      bleTxCharUuid:
          (json['bleTxCharUuid'] as String?) ?? ProtocolConstants.nordicUartTxCharUuid,
      driverType: MotorDriverType.fromCode(json['driverType'] as String?),
      pwmFrequency: (json['pwmFrequency'] as num?)?.toInt() ?? 5000,
      maxSpeedPercent: (json['maxSpeedPercent'] as num?)?.toInt() ?? 82,
      minStartingPwm: (json['minStartingPwm'] as num?)?.toInt() ?? 60,
      pinMotorR_PWM:
          (json['pinMotorR_PWM'] as num?)?.toInt() ?? ProtocolConstants.pinRightEnaPwm,
      pinMotorR_DIR1:
          (json['pinMotorR_DIR1'] as num?)?.toInt() ?? ProtocolConstants.pinRightIn1,
      pinMotorR_DIR2:
          (json['pinMotorR_DIR2'] as num?)?.toInt() ?? ProtocolConstants.pinRightIn2,
      pinMotorL_PWM:
          (json['pinMotorL_PWM'] as num?)?.toInt() ?? ProtocolConstants.pinLeftEnbPwm,
      pinMotorL_DIR1:
          (json['pinMotorL_DIR1'] as num?)?.toInt() ?? ProtocolConstants.pinLeftIn3,
      pinMotorL_DIR2:
          (json['pinMotorL_DIR2'] as num?)?.toInt() ?? ProtocolConstants.pinLeftIn4,
      pinBuzzer: (json['pinBuzzer'] as num?)?.toInt() ?? ProtocolConstants.pinBuzzer,
      pinEmergency:
          (json['pinEmergency'] as num?)?.toInt() ?? ProtocolConstants.pinEmergencyButton,
      pinMpuSda: (json['pinMpuSda'] as num?)?.toInt() ?? ProtocolConstants.pinMpuSda,
      pinMpuScl: (json['pinMpuScl'] as num?)?.toInt() ?? ProtocolConstants.pinMpuScl,
      packetProtocol: PacketProtocol.fromKey(json['packetProtocol'] as String?),
      txRateHz: (json['txRateHz'] as num?)?.toInt() ?? 15,
      autoTransmit: (json['autoTransmit'] as bool?) ?? true,
    );
  }
}

class OutboundPacketLog {
  const OutboundPacketLog({
    required this.id,
    required this.timestamp,
    required this.packetIndex,
    required this.payload,
    required this.transport,
    required this.bytes,
    required this.latencyMs,
    this.success = true,
  });

  final String id;
  final String timestamp;
  final int packetIndex;
  final String payload;
  final Esp32TransportType transport;
  final int bytes;
  final double latencyMs;
  final bool success;
}

class Esp32ConnectionStatus {
  const Esp32ConnectionStatus({
    required this.transport,
    required this.connected,
    required this.statusText,
    required this.endpoint,
    required this.txPackets,
    required this.txErrors,
    this.lastRssi,
    this.remoteEmergency = false,
  });

  final Esp32TransportType transport;
  final bool connected;
  final String statusText;
  final String endpoint;
  final int txPackets;
  final int txErrors;
  final int? lastRssi;
  final bool remoteEmergency;
}
