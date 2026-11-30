import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../services/mlkit_eye_head_tracker.dart';

class CameraPipOverlay extends StatelessWidget {
  const CameraPipOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final tracker = context.watch<MlKitEyeHeadTracker>();
    if (!tracker.isRunning) return const SizedBox.shrink();

    final cam = tracker.cameraController;
    final hasPreview = cam != null && cam.value.isInitialized;

    return Container(
      width: 144,
      decoration: BoxDecoration(
        color: AppColors.bgPanel.withAlpha(235),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tracker.isDeadmanActive
              ? AppColors.red
              : tracker.faceDetected
                  ? AppColors.emerald
                  : AppColors.amber,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(166),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14.5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Live front camera frame
            SizedBox(
              height: 112,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasPreview)
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: cam.value.previewSize?.height ?? 144,
                        height: cam.value.previewSize?.width ?? 112,
                        child: CameraPreview(cam),
                      ),
                    )
                  else
                    const Center(
                      child: Icon(
                        Icons.videocam_rounded,
                        color: AppColors.textMuted,
                        size: 28,
                      ),
                    ),
                  // Top telemetry chip
                  Positioned(
                    top: 6,
                    right: 6,
                    left: 6,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(173),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${tracker.fps} FPS',
                            style: AppTheme.mono(
                              size: 9,
                              weight: FontWeight.w700,
                              color: AppColors.cyan,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (tracker.isDeadmanActive
                                    ? AppColors.red
                                    : tracker.faceDetected
                                        ? AppColors.emerald
                                        : AppColors.amber)
                                .withAlpha(217),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            tracker.isDeadmanActive
                                ? 'فرملة'
                                : tracker.faceDetected
                                    ? '${tracker.opennessPercent}%'
                                    : 'بحث...',
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Quick calibrate & stop bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: tracker.calibrate,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.cyan.withAlpha(41),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'معايرة',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.cyan,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  InkWell(
                    onTap: tracker.stop,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.red.withAlpha(46),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(
                        Icons.stop_rounded,
                        size: 14,
                        color: AppColors.red,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
