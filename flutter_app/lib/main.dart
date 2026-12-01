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
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.bgCanvas,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final esp32Service = Esp32TransportService();
  await esp32Service.init();

  // Loads saved voice preferences only — the microphone permission dialog is
  // deferred until the user actually taps the voice button.
  final voiceService = VoiceCommandService();
  await voiceService.init();

  runApp(
    SmartWheelchairApp(
      esp32Service: esp32Service,
      voiceService: voiceService,
    ),
  );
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
