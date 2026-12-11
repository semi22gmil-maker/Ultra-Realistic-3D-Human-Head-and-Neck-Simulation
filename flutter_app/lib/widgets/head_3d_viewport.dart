import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../models/head_mesh_model.dart';
import '../models/motion_models.dart';
import '../models/simulation_config.dart';
import '../services/head_kinematics_controller.dart';

class Head3DViewport extends StatefulWidget {
  const Head3DViewport({
    super.key,
    this.onFpsChanged,
    this.onModelLoaded,
  });

  final ValueChanged<int>? onFpsChanged;
  final ValueChanged<HeadMeshModel>? onModelLoaded;

  @override
  State<Head3DViewport> createState() => _Head3DViewportState();
}

class _Head3DViewportState extends State<Head3DViewport>
    with SingleTickerProviderStateMixin {
  HeadMeshModel? _mesh;
  bool _loading = true;

  // Interactive Orbit Camera state
  double _orbitYaw = 0.0;      // radians around Y
  double _orbitPitch = 0.06;   // radians elevation
  double _camDistance = 9.2;   // perspective distance

  // Pinch/pan gesture tracking
  double _startOrbitYaw = 0.0;
  double _startOrbitPitch = 0.0;
  double _startDistance = 9.2;
  Offset _startFocal = Offset.zero;

  // Animation ticker & FPS calculation
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  int _fpsFrames = 0;
  DateTime _fpsWindowStart = DateTime.now();
  double _eyelidClosure = 0.0; // 0 = open, 1 = closed

  // Reusable scratch buffers to minimize GC churn at 60 FPS
  Float64List _camX = Float64List(0);
  Float64List _camY = Float64List(0);
  Float64List _camZ = Float64List(0);
  Float64List _scrX = Float64List(0);
  Float64List _scrY = Float64List(0);

  @override
  void initState() {
    super.initState();
    _loadMesh();
    _ticker = createTicker(_onTick)..start();
  }

  Future<void> _loadMesh() async {
    final model = await HeadMeshModel.loadAsset();
    if (!mounted) return;
    _allocateScratch(model.vertexCount);
    setState(() {
      _mesh = model;
      _loading = false;
    });
    widget.onModelLoaded?.call(model);
  }

  void _allocateScratch(int count) {
    _camX = Float64List(count);
    _camY = Float64List(count);
    _camZ = Float64List(count);
    _scrX = Float64List(count);
    _scrY = Float64List(count);
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.1);
    _lastTick = elapsed;

    final controller = context.read<HeadKinematicsController>();
    controller.stepAnimation(dt);

    // Smooth eyelid blink interpolation
    final targetClosed = controller.motionData.eyeData.eyeOpen ? 0.0 : 1.0;
    _eyelidClosure += (targetClosed - _eyelidClosure) * (dt * 18.0).clamp(0.0, 1.0);

    _fpsFrames++;
    final now = DateTime.now();
    final ms = now.difference(_fpsWindowStart).inMilliseconds;
    if (ms >= 600) {
      final fps = ((_fpsFrames * 1000) / ms).round();
      widget.onFpsChanged?.call(fps);
      _fpsFrames = 0;
      _fpsWindowStart = now;
    }

    setState(() {});
  }

  void _resetCamera() {
    setState(() {
      _orbitYaw = 0.0;
      _orbitPitch = 0.06;
      _camDistance = 9.2;
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<HeadKinematicsController>();
    final motion = controller.motionData;
    final config = controller.config;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Pure biometric black background with subtle radial depth glow
        DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.0, -0.15),
              radius: 1.05,
              colors: [
                Color(0xFF07111A),
                Color(0xFF020408),
                Color(0xFF000000),
              ],
            ),
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: _resetCamera,
            onScaleStart: (details) {
              _startOrbitYaw = _orbitYaw;
              _startOrbitPitch = _orbitPitch;
              _startDistance = _camDistance;
              _startFocal = details.focalPoint;
            },
            onScaleUpdate: (details) {
              setState(() {
                final delta = details.focalPoint - _startFocal;
                _orbitYaw = _startOrbitYaw + delta.dx * 0.0085;
                _orbitPitch =
                    (_startOrbitPitch + delta.dy * 0.0075).clamp(-0.9, 0.9);
                if (details.scale != 1.0) {
                  _camDistance = (_startDistance / details.scale).clamp(5.2, 16.5);
                }
              });
            },
            child: _loading || _mesh == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 34,
                          height: 34,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColors.cyan,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'جاري تحميل المجسم التشريحي ثلاثي الأبعاد...',
                          style: AppTheme.mono(
                            size: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                : CustomPaint(
                    painter: _AnatomicalHead3DPainter(
                      mesh: _mesh!,
                      motion: motion,
                      config: config,
                      smoothGazeX: controller.smoothGazeX,
                      smoothGazeY: controller.smoothGazeY,
                      eyelidClosure: _eyelidClosure,
                      orbitYaw: _orbitYaw,
                      orbitPitch: _orbitPitch,
                      camDistance: _camDistance,
                      camX: _camX,
                      camY: _camY,
                      camZ: _camZ,
                      scrX: _scrX,
                      scrY: _scrY,
                    ),
                    isComplex: true,
                    willChange: true,
                  ),
          ),
        ),

        // Reset Camera & Shader Quick Toggle overlay
        Positioned(
          top: 82,
          left: 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MiniViewportChip(
                icon: Icons.center_focus_strong_rounded,
                label: 'إعادة الكاميرا',
                onTap: _resetCamera,
              ),
              const SizedBox(height: 6),
              _MiniViewportChip(
                icon: Icons.layers_rounded,
                label: _shortStyleLabel(config.wireframeStyle),
                onTap: () {
                  final styles = WireframeStyle.values;
                  final nextIdx =
                      (styles.indexOf(config.wireframeStyle) + 1) % styles.length;
                  controller.updateConfig(
                    config.copyWith(wireframeStyle: styles[nextIdx]),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _shortStyleLabel(WireframeStyle style) {
    switch (style) {
      case WireframeStyle.pureWireframe:
        return 'شبكي نقي';
      case WireframeStyle.depthWireframe:
        return 'شبكي عمق';
      case WireframeStyle.shadedWireframe:
        return 'شبكي مظلل';
      case WireframeStyle.solidMonochrome:
        return 'مجسم حيوي';
    }
  }
}

class _MiniViewportChip extends StatelessWidget {
  const _MiniViewportChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.bgPanel.withAlpha(199),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: AppColors.cyan),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VisibleTriangle {
  _VisibleTriangle(this.a, this.b, this.c, this.depth, this.intensity);
  final int a;
  final int b;
  final int c;
  final double depth;
  final double intensity;
}

class _AnatomicalHead3DPainter extends CustomPainter {
  _AnatomicalHead3DPainter({
    required this.mesh,
    required this.motion,
    required this.config,
    required this.smoothGazeX,
    required this.smoothGazeY,
    required this.eyelidClosure,
    required this.orbitYaw,
    required this.orbitPitch,
    required this.camDistance,
    required this.camX,
    required this.camY,
    required this.camZ,
    required this.scrX,
    required this.scrY,
  });

  final HeadMeshModel mesh;
  final MotionData motion;
  final SimulationConfig config;
  final double smoothGazeX;
  final double smoothGazeY;
  final double eyelidClosure;
  final double orbitYaw;
  final double orbitPitch;
  final double camDistance;
  final Float64List camX;
  final Float64List camY;
  final Float64List camZ;
  final Float64List scrX;
  final Float64List scrY;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final cx = w * 0.5;
    // Slightly higher center so bottom dock never hides the face
    final cy = h * 0.43;

    final fovRad = config.cameraFov * math.pi / 180.0;
    final focal = (math.min(w, h) * 0.58) / math.tan(fovRad * 0.5);

    final cosOrbY = math.cos(orbitYaw);
    final sinOrbY = math.sin(orbitYaw);
    final cosOrbX = math.cos(orbitPitch);
    final sinOrbX = math.sin(orbitPitch);

    // 1. Scientific Calibration Floor Rings & Reticle
    if (config.showFloorReticle) {
      _drawFloorReticle(
        canvas,
        cx,
        cy,
        focal,
        cosOrbY,
        sinOrbY,
        cosOrbX,
        sinOrbX,
      );
    }

    // 2. Head & Neck Kinematics (unified sign convention)
    final pitchRad = motion.pitch * math.pi / 180.0;
    final rollRad = -motion.roll * math.pi / 180.0;
    final yawRad = motion.yaw * math.pi / 180.0;

    final scale = 5.1 / math.max(1.0, mesh.maxDim);
    final minY = mesh.minY;
    final invHeight = 1.0 / math.max(0.01, mesh.height);
    final pivotY = minY + mesh.height * 0.34;
    final neckRatio = config.neckDistribution;

    final verts = mesh.vertices;
    final vCount = mesh.vertexCount;

    // Precompute full cranial rotation sin/cos (most vertices live on the head)
    final fullCosX = math.cos(pitchRad);
    final fullSinX = math.sin(pitchRad);
    final fullCosY = math.cos(yawRad);
    final fullSinY = math.sin(yawRad);
    final fullCosZ = math.cos(rollRad);
    final fullSinZ = math.sin(rollRad);

    for (int i = 0; i < vCount; i++) {
      final ix = i * 3;
      double x = verts[ix];
      double y = verts[ix + 1];
      double z = verts[ix + 2];

      // Normalized vertical height from clavicle base (0.0) to skull crown (1.0)
      final ny = ((y - minY) * invHeight).clamp(0.0, 1.0);

      // Smooth organic cervical spine blending
      double blend;
      if (ny < 0.16) {
        blend = 0.0; // Shoulders stay anchored
      } else if (ny < 0.50) {
        final t = (ny - 0.16) / 0.34;
        blend = neckRatio * t + (1.0 - neckRatio) * (t * t);
      } else {
        blend = 1.0; // Full skull/facial articulation
      }

      if (blend > 0.001) {
        double rx = x;
        double ry = y - pivotY;
        double rz = z;

        final double cX;
        final double sX;
        final double cY;
        final double sY;
        final double cZ;
        final double sZ;

        if (blend >= 0.999) {
          cX = fullCosX;
          sX = fullSinX;
          cY = fullCosY;
          sY = fullSinY;
          cZ = fullCosZ;
          sZ = fullSinZ;
        } else {
          cX = math.cos(pitchRad * blend);
          sX = math.sin(pitchRad * blend);
          cY = math.cos(yawRad * blend);
          sY = math.sin(yawRad * blend);
          cZ = math.cos(rollRad * blend);
          sZ = math.sin(rollRad * blend);
        }

        // Rotate X (Pitch)
        final y1 = ry * cX - rz * sX;
        final z1 = ry * sX + rz * cX;
        // Rotate Z (Roll)
        final x2 = rx * cZ - y1 * sZ;
        final y2 = rx * sZ + y1 * cZ;
        // Rotate Y (Yaw)
        final x3 = x2 * cY + z1 * sY;
        final z3 = -x2 * sY + z1 * cY;

        x = x3;
        y = y2 + pivotY;
        z = z3;
      }

      // Scale & shift into world space
      x *= scale;
      y = y * scale + 0.15;
      z *= scale;

      // Apply Camera Orbit Rotation (Y then X)
      final ox = x * cosOrbY + z * sinOrbY;
      final oz = -x * sinOrbY + z * cosOrbY;
      final oy = y * cosOrbX - oz * sinOrbX;
      final oz2 = y * sinOrbX + oz * cosOrbX;

      final czVal = camDistance - oz2;
      camX[i] = ox;
      camY[i] = oy;
      camZ[i] = czVal;

      final invZ = czVal > 0.25 ? (focal / czVal) : (focal / 0.25);
      scrX[i] = cx + ox * invZ;
      scrY[i] = cy - oy * invZ;
    }

    // 3. Backface cull + Lambertian lighting + Painter's algorithm depth sort
    final tris = mesh.triangles;
    final tCount = mesh.triangleCount;
    final visible = <_VisibleTriangle>[];

    // Normalized key light direction (front-top-right)
    const lx = 0.36;
    const ly = 0.68;
    const lz = 0.64;

    for (int t = 0; t < tCount; t++) {
      final ti = t * 3;
      final a = tris[ti];
      final b = tris[ti + 1];
      final c = tris[ti + 2];

      final za = camZ[a];
      final zb = camZ[b];
      final zc = camZ[c];
      if (za <= 0.3 || zb <= 0.3 || zc <= 0.3) continue;

      final ax = scrX[a];
      final ay = scrY[a];
      final bx = scrX[b];
      final by = scrY[b];
      final cxp = scrX[c];
      final cyp = scrY[c];

      // 2D signed screen area (screen Y is downward, so front faces have cross < 0 or > 0)
      final cross2d = (bx - ax) * (cyp - ay) - (by - ay) * (cxp - ax);
      if (cross2d >= 0) continue;

      // Compute camera-space normal for subtle depth/Lambertian shading
      final ux = camX[b] - camX[a];
      final uy = camY[b] - camY[a];
      final uz = (camDistance - zb) - (camDistance - za);
      final vx = camX[c] - camX[a];
      final vy = camY[c] - camY[a];
      final vz = (camDistance - zc) - (camDistance - za);

      final nx = uy * vz - uz * vy;
      final ny = uz * vx - ux * vz;
      final nz = ux * vy - uy * vx;
      final len = math.sqrt(nx * nx + ny * ny + nz * nz);
      double shade = 0.35;
      if (len > 1e-6) {
        final dot = ((nx * lx + ny * ly + nz * lz) / len).clamp(0.0, 1.0);
        shade = (0.14 + dot * 0.86).clamp(0.0, 1.0);
      }

      final avgDepth = (za + zb + zc) / 3.0;
      visible.add(_VisibleTriangle(a, b, c, avgDepth, shade));
    }

    // Painter's algorithm: farthest triangles drawn first
    visible.sort((u, v) => v.depth.compareTo(u.depth));

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final wirePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = config.wireframeStyle == WireframeStyle.pureWireframe ? 0.72 : 0.62
      ..isAntiAlias = true;

    final style = config.wireframeStyle;
    final triPath = Path();

    for (final tri in visible) {
      final a = tri.a;
      final b = tri.b;
      final c = tri.c;

      triPath
        ..reset()
        ..moveTo(scrX[a], scrY[a])
        ..lineTo(scrX[b], scrY[b])
        ..lineTo(scrX[c], scrY[c])
        ..close();

      // Depth attenuation factor (closer features appear brighter)
      final depthFade = ((camDistance + 2.2 - tri.depth) / 4.2).clamp(0.28, 1.0);

      switch (style) {
        case WireframeStyle.pureWireframe:
          fillPaint.color = const Color(0xFF000000);
          canvas.drawPath(triPath, fillPaint);
          wirePaint.color = Color.fromRGBO(
            255,
            255,
            255,
            (0.22 + depthFade * 0.74).clamp(0.15, 0.96),
          );
          canvas.drawPath(triPath, wirePaint);
          break;

        case WireframeStyle.depthWireframe:
          final bgLum = (6 + tri.intensity * 16).round();
          fillPaint.color = Color.fromARGB(255, bgLum, bgLum + 4, bgLum + 10);
          canvas.drawPath(triPath, fillPaint);
          final alpha = (0.20 + depthFade * 0.75).clamp(0.15, 0.95);
          wirePaint.color = Color.fromRGBO(
            (165 + 90 * depthFade).round(),
            (225 + 30 * depthFade).round(),
            255,
            alpha,
          );
          canvas.drawPath(triPath, wirePaint);
          break;

        case WireframeStyle.shadedWireframe:
          final lum = (18 + tri.intensity * 58).round();
          fillPaint.color = Color.fromARGB(255, lum, lum + 5, lum + 12);
          canvas.drawPath(triPath, fillPaint);
          wirePaint.color = Color.fromRGBO(
            235,
            245,
            255,
            (0.16 + depthFade * 0.55).clamp(0.12, 0.72),
          );
          canvas.drawPath(triPath, wirePaint);
          break;

        case WireframeStyle.solidMonochrome:
          final lum = (32 + tri.intensity * 185).round().clamp(0, 235);
          fillPaint.color = Color.fromARGB(255, lum, lum + 4, lum + 8);
          canvas.drawPath(triPath, fillPaint);
          break;
      }
    }

    // 4. Draw 3D Animated Eyeballs, Cyan Iris, Black Pupils, Glint, Eyelids & Gaze Rays
    _drawAnatomicalEye(
      canvas: canvas,
      socket: mesh.leftEye,
      eyeRadius: mesh.eyeRadius,
      scale: scale,
      pivotY: pivotY,
      cosX: fullCosX,
      sinX: fullSinX,
      cosY: fullCosY,
      sinY: fullSinY,
      cosZ: fullCosZ,
      sinZ: fullSinZ,
      cosOrbY: cosOrbY,
      sinOrbY: sinOrbY,
      cosOrbX: cosOrbX,
      sinOrbX: sinOrbX,
      cx: cx,
      cy: cy,
      focal: focal,
    );

    _drawAnatomicalEye(
      canvas: canvas,
      socket: mesh.rightEye,
      eyeRadius: mesh.eyeRadius,
      scale: scale,
      pivotY: pivotY,
      cosX: fullCosX,
      sinX: fullSinX,
      cosY: fullCosY,
      sinY: fullSinY,
      cosZ: fullCosZ,
      sinZ: fullSinZ,
      cosOrbY: cosOrbY,
      sinOrbY: sinOrbY,
      cosOrbX: cosOrbX,
      sinOrbX: sinOrbX,
      cx: cx,
      cy: cy,
      focal: focal,
    );
  }

  (double, double, double) _transformHeadPoint(
    double x,
    double y,
    double z,
    double scale,
    double pivotY,
    double cosX,
    double sinX,
    double cosY,
    double sinY,
    double cosZ,
    double sinZ,
    double cosOrbY,
    double sinOrbY,
    double cosOrbX,
    double sinOrbX,
  ) {
    final ry = y - pivotY;
    final y1 = ry * cosX - z * sinX;
    final z1 = ry * sinX + z * cosX;
    final x2 = x * cosZ - y1 * sinZ;
    final y2 = x * sinZ + y1 * cosZ;
    final x3 = x2 * cosY + z1 * sinY;
    final z3 = -x2 * sinY + z1 * cosY;

    final wx = x3 * scale;
    final wy = (y2 + pivotY) * scale + 0.15;
    final wz = z3 * scale;

    final ox = wx * cosOrbY + wz * sinOrbY;
    final oz = -wx * sinOrbY + wz * cosOrbY;
    final oy = wy * cosOrbX - oz * sinOrbX;
    final oz2 = wy * sinOrbX + oz * cosOrbX;
    return (ox, oy, camDistance - oz2);
  }

  void _drawAnatomicalEye({
    required Canvas canvas,
    required Vec3 socket,
    required double eyeRadius,
    required double scale,
    required double pivotY,
    required double cosX,
    required double sinX,
    required double cosY,
    required double sinY,
    required double cosZ,
    required double sinZ,
    required double cosOrbY,
    required double sinOrbY,
    required double cosOrbX,
    required double sinOrbX,
    required double cx,
    required double cy,
    required double focal,
  }) {
    final centerCam = _transformHeadPoint(
      socket.x,
      socket.y,
      socket.z,
      scale,
      pivotY,
      cosX,
      sinX,
      cosY,
      sinY,
      cosZ,
      sinZ,
      cosOrbY,
      sinOrbY,
      cosOrbX,
      sinOrbX,
    );
    if (centerCam.$3 <= 0.3) return;

    // Check facing direction (don't draw eyes through the back of the skull)
    final frontCam = _transformHeadPoint(
      socket.x,
      socket.y,
      socket.z + 0.3,
      scale,
      pivotY,
      cosX,
      sinX,
      cosY,
      sinY,
      cosZ,
      sinZ,
      cosOrbY,
      sinOrbY,
      cosOrbX,
      sinOrbX,
    );
    if (frontCam.$3 > centerCam.$3 + 0.03) return;

    final invZ = focal / centerCam.$3;
    final sx = cx + centerCam.$1 * invZ;
    final sy = cy - centerCam.$2 * invZ;
    final screenR = eyeRadius * scale * invZ;

    // 1. Sclera (softly shaded white globe)
    final scleraCenter = Offset(sx, sy);
    final scleraPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.25, -0.25),
        colors: const [
          Color(0xFFF8FAFC),
          Color(0xFFCBD5E1),
          Color(0xFF64748B),
        ],
        stops: const [0.0, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: scleraCenter, radius: screenR));
    canvas.drawCircle(scleraCenter, screenR, scleraPaint);

    // 2. Compute 3D Gaze vector on eyeball cornea (vivid biometric deflection)
    final gazeYaw = smoothGazeX * 0.72;
    final gazePitch = smoothGazeY * 0.58;
    final gxLocal = math.sin(gazeYaw) * math.cos(gazePitch);
    final gyLocal = -math.sin(gazePitch);
    final gzLocal = math.cos(gazeYaw) * math.cos(gazePitch);

    final pupilCam = _transformHeadPoint(
      socket.x + gxLocal * eyeRadius * 0.96,
      socket.y + gyLocal * eyeRadius * 0.96,
      socket.z + gzLocal * eyeRadius * 0.96,
      scale,
      pivotY,
      cosX,
      sinX,
      cosY,
      sinY,
      cosZ,
      sinZ,
      cosOrbY,
      sinOrbY,
      cosOrbX,
      sinOrbX,
    );

    final pInvZ = focal / math.max(0.3, pupilCam.$3);
    final px = cx + pupilCam.$1 * pInvZ;
    final py = cy - pupilCam.$2 * pInvZ;
    final pupilCenter = Offset(px, py);

    // Clip iris & pupil inside eyeball sclera boundary
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: scleraCenter, radius: screenR)),
    );

    // Outer Biometric Cyan Iris
    canvas.drawCircle(
      pupilCenter,
      screenR * 0.54,
      Paint()..color = const Color(0xFF0284C7),
    );
    // Inner Luminous Iris Ring
    canvas.drawCircle(
      pupilCenter,
      screenR * 0.36,
      Paint()..color = const Color(0xFF38BDF8),
    );
    // Jet-Black Pupil
    canvas.drawCircle(
      pupilCenter,
      screenR * 0.22,
      Paint()..color = const Color(0xFF020617),
    );
    // Corneal Glint
    canvas.drawCircle(
      pupilCenter + Offset(screenR * 0.14, -screenR * 0.14),
      math.max(1.2, screenR * 0.08),
      Paint()..color = Colors.white,
    );

    // 3. Smooth Retractable Upper Eyelid (Deadman Blink Animation)
    if (eyelidClosure > 0.02) {
      final lidHeight = screenR * 2.1 * eyelidClosure.clamp(0.0, 1.0);
      canvas.drawRect(
        Rect.fromLTWH(
          sx - screenR * 1.1,
          sy - screenR * 1.05,
          screenR * 2.2,
          lidHeight,
        ),
        Paint()..color = const Color(0xFF141923),
      );
      canvas.drawLine(
        Offset(sx - screenR, sy - screenR * 1.05 + lidHeight),
        Offset(sx + screenR, sy - screenR * 1.05 + lidHeight),
        Paint()
          ..color = eyelidClosure > 0.7 ? AppColors.red : AppColors.cyan
          ..strokeWidth = 1.4,
      );
    }

    canvas.restore();

    // Subtle socket ring outline
    canvas.drawCircle(
      scleraCenter,
      screenR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.white.withAlpha(89),
    );

    // 4. Forward Biometric Gaze Laser Ray
    if (config.showGazeRays && eyelidClosure < 0.65) {
      final rayEndCam = _transformHeadPoint(
        socket.x + gxLocal * (eyeRadius + 2.3),
        socket.y + gyLocal * (eyeRadius + 2.3),
        socket.z + gzLocal * (eyeRadius + 2.3),
        scale,
        pivotY,
        cosX,
        sinX,
        cosY,
        sinY,
        cosZ,
        sinZ,
        cosOrbY,
        sinOrbY,
        cosOrbX,
        sinOrbX,
      );
      if (rayEndCam.$3 > 0.3) {
        final rInvZ = focal / rayEndCam.$3;
        final rx = cx + rayEndCam.$1 * rInvZ;
        final ry = cy - rayEndCam.$2 * rInvZ;
        final rayPaint = Paint()
          ..shader = LinearGradient(
            colors: [
              AppColors.cyan.withAlpha(((0.78 * (1.0 - eyelidClosure)).clamp(0.0, 1.0) * 255).round()),
              AppColors.cyan.withAlpha(0),
            ],
          ).createShader(Rect.fromPoints(pupilCenter, Offset(rx, ry)))
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(pupilCenter, Offset(rx, ry), rayPaint);
      }
    }
  }

  void _drawFloorReticle(
    Canvas canvas,
    double cx,
    double cy,
    double focal,
    double cosOrbY,
    double sinOrbY,
    double cosOrbX,
    double sinOrbX,
  ) {
    const floorY = -2.45;
    Offset? proj(double x, double y, double z) {
      final ox = x * cosOrbY + z * sinOrbY;
      final oz = -x * sinOrbY + z * cosOrbY;
      final oy = y * cosOrbX - oz * sinOrbX;
      final oz2 = y * sinOrbX + oz * cosOrbX;
      final depth = camDistance - oz2;
      if (depth <= 0.4) return null;
      final invZ = focal / depth;
      return Offset(cx + ox * invZ, cy - oy * invZ);
    }

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = AppColors.cyan.withAlpha(41);

    for (final radius in const [1.9, 3.2]) {
      final path = Path();
      bool started = false;
      const segs = 48;
      for (int i = 0; i <= segs; i++) {
        final ang = (i / segs) * 2.0 * math.pi;
        final pt = proj(math.cos(ang) * radius, floorY, math.sin(ang) * radius);
        if (pt == null) continue;
        if (!started) {
          path.moveTo(pt.dx, pt.dy);
          started = true;
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(path, ringPaint);
    }

    final axisPaint = Paint()
      ..strokeWidth = 0.85
      ..color = Colors.white.withAlpha(28);

    final pL = proj(-3.6, floorY, 0);
    final pR = proj(3.6, floorY, 0);
    final pB = proj(0, floorY, -3.6);
    final pF = proj(0, floorY, 3.6);
    if (pL != null && pR != null) canvas.drawLine(pL, pR, axisPaint);
    if (pB != null && pF != null) canvas.drawLine(pB, pF, axisPaint);
  }

  @override
  bool shouldRepaint(covariant _AnatomicalHead3DPainter oldDelegate) => true;
}
