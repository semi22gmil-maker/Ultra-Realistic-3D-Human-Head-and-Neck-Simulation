import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../models/motion_models.dart';

class PostureGazeRadar extends StatelessWidget {
  const PostureGazeRadar({
    super.key,
    required this.motion,
    this.threshold = 12.0,
    this.size = 164,
  });

  final MotionData motion;
  final double threshold;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RadarPainter(motion: motion, threshold: threshold),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({required this.motion, required this.threshold});

  final MotionData motion;
  final double threshold;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.44;

    // Background disc
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = AppColors.bgSurface.withAlpha(230),
    );

    // Outer border ring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = AppColors.borderSubtle,
    );

    // Threshold activation ring
    final threshR = radius * (threshold / 40.0).clamp(0.18, 0.72);
    canvas.drawCircle(
      center,
      threshR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = AppColors.cyan.withAlpha(89),
    );

    // Crosshairs
    final crossPaint = Paint()
      ..strokeWidth = 0.8
      ..color = Colors.white.withAlpha(31);
    canvas.drawLine(
      Offset(center.dx - radius, center.dy),
      Offset(center.dx + radius, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - radius),
      Offset(center.dx, center.dy + radius),
      crossPaint,
    );

    // Directional labels (consistent sign convention: +Pitch = UP = F, +Roll = RIGHT = R)
    _drawLabel(canvas, 'F', Offset(center.dx, center.dy - radius - 9),
        motion.command == WheelchairCommand.forward);
    _drawLabel(canvas, 'B', Offset(center.dx, center.dy + radius + 9),
        motion.command == WheelchairCommand.backward);
    _drawLabel(canvas, 'R', Offset(center.dx + radius + 9, center.dy),
        motion.command == WheelchairCommand.right);
    _drawLabel(canvas, 'L', Offset(center.dx - radius - 9, center.dy),
        motion.command == WheelchairCommand.left);

    // Eye Gaze Indicator Dot (Cyan)
    final eyeDx = (motion.eyeData.gazeX.clamp(-1.0, 1.0)) * radius * 0.85;
    final eyeDy = (motion.eyeData.gazeY.clamp(-1.0, 1.0)) * radius * 0.85;
    final eyePos = Offset(center.dx + eyeDx, center.dy + eyeDy);

    canvas.drawLine(
      center,
      eyePos,
      Paint()
        ..color = AppColors.cyan.withAlpha(115)
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(
      eyePos,
      5.5,
      Paint()..color = motion.eyeData.eyeOpen ? AppColors.cyan : AppColors.red,
    );

    // Head Posture Indicator Dot (Emerald / White)
    final headDx = (motion.roll / 35.0).clamp(-1.0, 1.0) * radius * 0.85;
    final headDy = (-motion.pitch / 40.0).clamp(-1.0, 1.0) * radius * 0.85;
    final headPos = Offset(center.dx + headDx, center.dy + headDy);

    canvas.drawCircle(
      headPos,
      5.0,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = AppColors.emerald,
    );
  }

  void _drawLabel(Canvas canvas, String text, Offset pos, bool active) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: active ? AppColors.cyan : AppColors.textMuted,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => true;
}

class MotorPwmGaugeCard extends StatelessWidget {
  const MotorPwmGaugeCard({
    super.key,
    required this.title,
    required this.pinLabel,
    required this.pwm,
    required this.direction,
    required this.accentColor,
  });

  final String title;
  final String pinLabel;
  final int pwm;
  final MotorDirection direction;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final ratio = (pwm / 255.0).clamp(0.0, 1.0);
    final dirColor = direction == MotorDirection.fwd
        ? AppColors.emerald
        : direction == MotorDirection.rev
            ? AppColors.amber
            : AppColors.textMuted;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.bgSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: dirColor.withAlpha(41),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  direction.code,
                  style: AppTheme.mono(
                    size: 10,
                    weight: FontWeight.w700,
                    color: dirColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            pinLabel,
            style: AppTheme.mono(size: 10, color: AppColors.textMuted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '$pwm',
                style: AppTheme.mono(
                  size: 18,
                  weight: FontWeight.w800,
                  color: accentColor,
                ),
              ),
              Text(
                ' / 255 PWM',
                style: AppTheme.mono(size: 10, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: AppColors.bgElevated,
              valueColor: AlwaysStoppedAnimation<Color>(accentColor),
            ),
          ),
        ],
      ),
    );
  }
}
