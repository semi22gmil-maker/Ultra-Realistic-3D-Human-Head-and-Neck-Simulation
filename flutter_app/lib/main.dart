import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'core/theme/app_theme.dart';
import 'screens/dashboard_screen.dart';
import 'services/esp32_transport_service.dart';
import 'services/head_kinematics_controller.dart';
import 'services/mlkit_eye_head_tracker.dart';
import 'services/remote_server_sync_service.dart';
import 'services/voice_command_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Older Android builds (API 29 / Android 10 and below) can stall on a
  // platform channel while a plugin warms up. A single un-bounded `await`
  // here leaves the user on a black screen with no way out, which is exactly
  // what "the app opens then dies" looks like. Every bootstrap step below is
  // therefore time-bounded and error-tolerant: the HUD always paints.
  ErrorWidget.builder = (details) => _BootErrorPanel(
        message: details.exceptionAsString(),
      );

  try {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]).timeout(const Duration(seconds: 3));
  } catch (_) {
    // Orientation locks are cosmetic; never block startup on them.
  }

  try {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: AppColors.bgCanvas,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  } catch (_) {
    // Ignore overlay styling failures on old ROMs.
  }

  final esp32Service = Esp32TransportService();
  final voiceService = VoiceCommandService();

  // Loads saved Wi-Fi/voice preferences only — the microphone permission
  // dialog is deferred until the user actually taps the voice button.
  try {
    await Future.wait<void>([
      esp32Service.init().timeout(const Duration(seconds: 5)),
      voiceService.init().timeout(const Duration(seconds: 5)),
    ]);
  } catch (_) {
    // Both services already fall back to safe defaults internally.
  }

  runApp(
    SmartWheelchairApp(
      esp32Service: esp32Service,
      voiceService: voiceService,
    ),
  );
}

/// Minimal, font-independent failure surface.
///
/// In release builds Flutter renders a grey box on a build-time exception,
/// which tells the user nothing. This panel keeps the Arabic wording, shows the
/// raw error so it can be screenshotted and reported, and never depends on the
/// app theme (it may fail before the theme is installed).
class _BootErrorPanel extends StatelessWidget {
  const _BootErrorPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        color: const Color(0xFF070B14),
        padding: const EdgeInsets.all(24),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'تعذّر عرض هذه الشاشة',
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF22D3EE),
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'صوّر هذه الشاشة وأرسلها لتشخيص المشكلة.',
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
                ),
                const SizedBox(height: 20),
                SelectableText(
                  message,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SmartWheelchairApp extends StatelessWidget {
  const SmartWheelchairApp({
    super.key,
    required this.esp32Service,
    required this.voiceService,
  });

  final Esp32TransportService esp32Service;
  final VoiceCommandService voiceService;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<HeadKinematicsController>(
          create: (_) => HeadKinematicsController(),
        ),
        ChangeNotifierProvider<Esp32TransportService>.value(
          value: esp32Service,
        ),
        ChangeNotifierProvider<MlKitEyeHeadTracker>(
          create: (_) => MlKitEyeHeadTracker(),
        ),
        ChangeNotifierProvider<RemoteServerSyncService>(
          create: (_) => RemoteServerSyncService(),
        ),
        ChangeNotifierProvider<VoiceCommandService>.value(
          value: voiceService,
        ),
      ],
      child: MaterialApp(
        title: 'المحاكي الذكي للكرسي المتحرك 3D',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        builder: (context, child) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: const DashboardScreen(),
      ),
    );
  }
}
