class ProtocolConstants {
  ProtocolConstants._();

  // Default ESP32 Access Point & Ports
  static const String defaultEsp32Ip = '192.168.4.1';
  static const int defaultEsp32HttpPort = 80;
  static const int defaultEsp32TcpPort = 81;

  // Default PC Node.js Relay Server
  static const String defaultRelayServerUrl = 'http://192.168.1.100:3000';

  // Bluetooth BLE Standard UART UUIDs (Nordic UART + HM-10 Fallback)
  static const String defaultBleDeviceName = 'ESP32-Chair';
  static const String nordicUartServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const String nordicUartTxCharUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const String hm10UartServiceUuid = '0000ffe0-0000-1000-8000-00805f9b34fb';
  static const String hm10UartCharUuid = '0000ffe1-0000-1000-8000-00805f9b34fb';

  // Default L298N Hardware Pinout (ESP32 30-Pin DevKit V1)
  static const int pinRightEnaPwm = 14;
  static const int pinRightIn1 = 27;
  static const int pinRightIn2 = 26;
  static const int pinLeftEnbPwm = 12;
  static const int pinLeftIn3 = 25;
  static const int pinLeftIn4 = 33;
  static const int pinStatusLed = 2;
  static const int pinBuzzer = 4;
  static const int pinEmergencyButton = 32;
  static const int pinMpuSda = 21;
  static const int pinMpuScl = 22;

  // Safety defaults
  static const int esp32SafetyTimeoutMs = 3000;
  static const int deadmanEyeCloseMs = 220;
  static const int wifiHeartbeatMs = 400;
}
