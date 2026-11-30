import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/constants/protocol_constants.dart';
import '../models/motion_models.dart';

typedef RemoteTrackingCallback = void Function(EyeTrackingData data);

/// Connects the Flutter app to the PC Node.js Relay Server (server.ts):
/// 1) Subscribe to `/api/eye-tracking/stream` (SSE) to receive Python OpenCV frames.
/// 2) Optionally mirror mobile ML Kit telemetry upstream to `/api/eye-tracking`
///    so the desktop 3D Three.js simulator updates simultaneously.
class RemoteServerSyncService extends ChangeNotifier {
  String _serverUrl = ProtocolConstants.defaultRelayServerUrl;
  bool _isConnected = false;
  bool _mirrorUpstream = false;
  String _statusText = 'غير متصل بسيرفر الحاسوب';
  DateTime? _lastFrameAt;

  http.Client? _sseClient;
  StreamSubscription<String>? _sseSub;
  Timer? _reconnectTimer;
  RemoteTrackingCallback? _onData;
  bool _shouldStayConnected = false;
  DateTime _lastMirrorAt = DateTime.fromMillisecondsSinceEpoch(0);

  String get serverUrl => _serverUrl;
  bool get isConnected => _isConnected;
  bool get mirrorUpstream => _mirrorUpstream;
  String get statusText => _statusText;
  DateTime? get lastFrameAt => _lastFrameAt;

  void setServerUrl(String url) {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (normalized.isNotEmpty) {
      _serverUrl = normalized;
      notifyListeners();
    }
  }

  void setMirrorUpstream(bool enabled) {
    _mirrorUpstream = enabled;
    notifyListeners();
  }

  Future<bool> checkHealth([String? overrideUrl]) async {
    final base = (overrideUrl ?? _serverUrl).trim().replaceAll(RegExp(r'/+$'), '');
    try {
      final resp = await http
          .get(Uri.parse('$base/api/health'))
          .timeout(const Duration(seconds: 2));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> connectStream(RemoteTrackingCallback onData) async {
    _onData = onData;
    _shouldStayConnected = true;
    await _openSse();
  }

  Future<void> _openSse() async {
    _cleanupSse();
    _statusText = 'جاري الاتصال ببث السيرفر ($_serverUrl)...';
    notifyListeners();

    try {
      _sseClient = http.Client();
      final req = http.Request(
        'GET',
        Uri.parse('$_serverUrl/api/eye-tracking/stream'),
      );
      req.headers['Accept'] = 'text/event-stream';
      req.headers['Cache-Control'] = 'no-cache';

      final response = await _sseClient!
          .send(req)
          .timeout(const Duration(seconds: 4));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      _isConnected = true;
      _statusText = 'متصل ببث سيرفر Python OpenCV ✓';
      notifyListeners();

      _sseSub = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            _handleSseLine,
            onError: (_) => _scheduleReconnect('انقطع بث سيرفر الحاسوب — جاري إعادة المحاولة...'),
            onDone: () => _scheduleReconnect('انتهى بث السيرفر — جاري إعادة الاتصال...'),
          );
    } catch (_) {
      _scheduleReconnect('تعذر الاتصال بسيرفر الحاسوب ($_serverUrl)');
    }
  }

  void _handleSseLine(String line) {
    if (!line.startsWith('data:')) return;
    final jsonPart = line.substring(5).trim();
    if (jsonPart.isEmpty) return;

    try {
      final decoded = jsonDecode(jsonPart) as Map<String, dynamic>;
      _lastFrameAt = DateTime.now();
      final data = EyeTrackingData.fromServerJson(decoded);
      _onData?.call(data);
    } catch (_) {
      // Ignore partial or malformed SSE lines
    }
  }

  void _scheduleReconnect(String reason) {
    _cleanupSse();
    _isConnected = false;
    _statusText = reason;
    notifyListeners();

    if (_shouldStayConnected) {
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(const Duration(seconds: 3), () {
        if (_shouldStayConnected) {
          unawaited(_openSse());
        }
      });
    }
  }

  /// Mirror local ML Kit tracking frames upstream to PC Node.js server (max ~20Hz)
  Future<void> mirrorToPcServer(EyeTrackingData data) async {
    if (!_mirrorUpstream) return;
    final now = DateTime.now();
    if (now.difference(_lastMirrorAt).inMilliseconds < 50) return;
    _lastMirrorAt = now;

    try {
      await http
          .post(
            Uri.parse('$_serverUrl/api/eye-tracking'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(data.toServerJson()),
          )
          .timeout(const Duration(milliseconds: 250));
    } catch (_) {}
  }

  void disconnect() {
    _shouldStayConnected = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cleanupSse();
    _isConnected = false;
    _statusText = 'تم قطع الاتصال بسيرفر الحاسوب';
    notifyListeners();
  }

  void _cleanupSse() {
    _sseSub?.cancel();
    _sseSub = null;
    _sseClient?.close();
    _sseClient = null;
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}
