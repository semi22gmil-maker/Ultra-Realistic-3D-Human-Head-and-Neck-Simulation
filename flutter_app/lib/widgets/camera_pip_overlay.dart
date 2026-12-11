import 'dart:math' as math;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../services/mlkit_eye_head_tracker.dart';

class CameraPipOverlay extends StatefulWidget {
  const CameraPipOverlay({super.key});

  @override
  State<CameraPipOverlay> createState() => _CameraPipOverlayState();
}

class _CameraPipOverlayState extends State<CameraPipOverlay> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tracker = context.watch<MlKitEyeHeadTracker>();
    if (!tracker.isRunning) return const SizedBox.shrink();

    final cam = tracker.cameraController;
    final hasPreview = cam != null && cam.value.isInitialized;
    final boxWidth = _expanded ? 236.0 : 158.0;
    final previewHeight = _expanded ? 210.0 : 126.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: boxWidth,
      decoration: BoxDecoration(
        color: AppColors.bgPanel.withAlpha(238),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tracker.lastError != null
              ? AppColors.red
              : tracker.isDeadmanActive
                  ? AppColors.red
                  : tracker.faceDetected
                      ? AppColors.emerald
                      : AppColors.amber,
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(175),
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
            // Live front camera preview + Face/Eye/Pupil tracking overlay
            GestureDetector(
              onTap: () => setState(() => _expanded = !_expanded),
              child: SizedBox(
                height: previewHeight,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasPreview)
                      FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: cam.value.previewSize?.height ?? boxWidth,
                          height: cam.value.previewSize?.width ?? previewHeight,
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

                    // Real-time Face Box, Eye Contours & Pupil Crosshair Overlay
                    if (tracker.overlayData != null)
                      CustomPaint(
                        painter: _FacePupilOverlayPainter(
                          data: tracker.overlayData!,
                          isDeadman: tracker.isDeadmanActive,
                        ),
                      ),

                    // Top telemetry chips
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
                              color: Colors.black.withAlpha(180),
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
                                  .withAlpha(224),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              tracker.isDeadmanActive
                                  ? 'فرملة'
                                  : tracker.faceDetected
                                      ? 'عين ${tracker.opennessPercent}%'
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

                    // Bottom micro-telemetry strip (live gaze & pitch proof)
                    Positioned(
                      bottom: 4,
                      left: 5,
                      right: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withAlpha(175),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tracker.lastError != null
                              ? tracker.lastError!
                              : 'G:${tracker.currentGazeX.toStringAsFixed(2)},${tracker.currentGazeY.toStringAsFixed(2)} | P:${tracker.currentPitch.toStringAsFixed(0)}°',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          style: AppTheme.mono(
                            size: 8.5,
                            weight: FontWeight.w700,
                            color: tracker.lastError != null
                                ? AppColors.red
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Quick calibrate, zoom & stop controls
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
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () => setState(() => _expanded = !_expanded),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.bgElevated,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(
                        _expanded
                            ? Icons.close_fullscreen_rounded
                            : Icons.open_in_full_rounded,
                        size: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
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

class _FacePupilOverlayPainter extends CustomPainter {
  const _FacePupilOverlayPainter({
    required this.data,
    required this.isDeadman,
  });

  final FaceTrackingOverlayData data;
  final bool isDeadman;

  @override
  void paint(Canvas canvas, Size size) {
    final imgW = data.imageSize.width;
    final imgH = data.imageSize.height;
    if (imgW <= 0 || imgH <= 0) return;

    // Match FittedBox(fit: BoxFit.cover) scale & centered crop offset
    final scale = math.max(size.width / imgW, size.height / imgH);
    final dx = (size.width - imgW * scale) * 0.5;
    final dy = (size.height - imgH * scale) * 0.5;

    Offset mapPoint(Offset p) {
      // Front camera preview is mirrored horizontally
      final x = data.isFrontCamera ? (imgW - p.dx) : p.dx;
      return Offset(x * scale + dx, p.dy * scale + dy);
    }

    // 1. Face bounding box
    final topLeft = mapPoint(Offset(
      data.isFrontCamera ? data.faceBox.right : data.faceBox.left,
      data.faceBox.top,
    ));
    final bottomRight = mapPoint(Offset(
      data.isFrontCamera ? data.faceBox.left : data.faceBox.right,
      data.faceBox.bottom,
    ));
    final mappedFace = Rect.fromPoints(topLeft, bottomRight);

    canvas.drawRRect(
      RRect.fromRectAndRadius(mappedFace, const Radius.circular(8)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = (isDeadman ? AppColors.red : AppColors.emerald).withAlpha(210),
    );

    // 2. Left & Right Eye Contour Polygons
    final eyePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = isDeadman ? AppColors.red : AppColors.cyan;

    for (final contour in [data.leftEyeContour, data.rightEyeContour]) {
      if (contour.length < 3) continue;
      final path = Path();
      final first = mapPoint(contour.first);
      path.moveTo(first.dx, first.dy);
      for (int i = 1; i < contour.length; i++) {
        final pt = mapPoint(contour[i]);
        path.lineTo(pt.dx, pt.dy);
      }
      path.close();
      canvas.drawPath(path, eyePaint);
    }

    // 3. Glowing Pupil Crosshairs (Red center + Amber outer ring)
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = AppColors.amber;
    final dotPaint = Paint()..color = AppColors.redSolid;
    final crossPaint = Paint()
      ..strokeWidth = 1.1
      ..color = AppColors.amber.withAlpha(220);

    for (final pupil in [data.leftPupil, data.rightPupil]) {
      if (pupil == null) continue;
      final c = mapPoint(pupil);
      canvas.drawCircle(c, 5.5, ringPaint);
      canvas.drawCircle(c, 2.3, dotPaint);
      canvas.drawLine(Offset(c.dx - 8, c.dy), Offset(c.dx + 8, c.dy), crossPaint);
      canvas.drawLine(Offset(c.dx, c.dy - 8), Offset(c.dx, c.dy + 8), crossPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _FacePupilOverlayPainter oldDelegate) => true;
}
