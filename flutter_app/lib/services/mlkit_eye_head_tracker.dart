import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:permission_handler/permission_handler.dart';
import '../core/constants/protocol_constants.dart';
import '../models/motion_models.dart';

typedef EyeTrackingCallback = void Function(EyeTrackingData data);

/// Live visual overlay geometry in upright camera-image coordinates
/// so the Camera PiP widget can draw face box, eye contours, and pupil crosshairs.
class FaceTrackingOverlayData {
  const FaceTrackingOverlayData({
    required this.imageSize,
    required this.faceBox,
    required this.leftEyeContour,
    required this.rightEyeContour,
    this.leftPupil,
    this.rightPupil,
    this.isFrontCamera = true,
  });

  final Size imageSize;
  final Rect faceBox;
  final List<Offset> leftEyeContour;
  final List<Offset> rightEyeContour;
  final Offset? leftPupil;
  final Offset? rightPupil;
  final bool isFrontCamera;
}

class MlKitEyeHeadTracker extends ChangeNotifier {
  static const Map<DeviceOrientation, int> _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  CameraController? _cameraController;
  CameraDescription? _frontCamera;
  FaceDetector? _faceDetector;

  bool _isRunning = false;
  bool _isProcessingFrame = false;
  bool _faceDetected = false;
  String _statusMessage = 'الكاميرا متوقفة — اضغط للتشغيل';
  String? _lastError;
  int _processedFps = 0;
  int _frameCount = 0;
  DateTime _fpsWindowStart = DateTime.now();

  // Reusable packed NV21 buffer (avoids per-frame GC allocations)
  Uint8List? _nv21Buffer;

  // Calibration neutral references
  double _neutralGazeX = 0.0;
  double _neutralGazeY = 0.0;
  double _neutralPitch = 0.0;
  double _neutralRoll = 0.0;
  double _neutralYaw = 0.0;

  // Latest raw measurements for accurate one-tap calibration
  double _lastRawGazeX = 0.0;
  double _lastRawGazeY = 0.0;
  double _lastRawPitch = 0.0;
  double _lastRawRoll = 0.0;
  double _lastRawYaw = 0.0;

  // Smoothed channels
  double _smoothGazeX = 0.0;
  double _smoothGazeY = 0.0;
  double _smoothPitch = 0.0;
  double _smoothRoll = 0.0;
  double _smoothYaw = 0.0;

  // Deadman blink debounce (prevents natural quick blinks from stopping the chair)
  DateTime? _eyesClosedSince;
  bool _deadmanClosed = false;
  int _lastOpennessPct = 100;

  // Live visual overlay geometry for CameraPipOverlay
  FaceTrackingOverlayData? _overlayData;

  EyeTrackingCallback? _onTrackingData;

  CameraController? get cameraController => _cameraController;
  bool get isRunning => _isRunning;
  bool get faceDetected => _faceDetected;
  bool get isDeadmanActive => _deadmanClosed;
  int get opennessPercent => _lastOpennessPct;
  int get fps => _processedFps;
  String get statusMessage => _statusMessage;
  String? get lastError => _lastError;
  double get currentGazeX => _smoothGazeX;
  double get currentGazeY => _smoothGazeY;
  double get currentPitch => _smoothPitch;
  double get currentRoll => _smoothRoll;
  double get currentYaw => _smoothYaw;
  FaceTrackingOverlayData? get overlayData => _overlayData;

  bool get isPlatformSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<bool> start(EyeTrackingCallback onData) async {
    _onTrackingData = onData;
    _lastError = null;

    if (!isPlatformSupported) {
      _statusMessage =
          'تتبع الكاميرا المباشر عبر ML Kit متاح على أجهزة Android و iOS (استخدم سيرفر Python SSE على سطح المكتب)';
      notifyListeners();
      return false;
    }

    if (_isRunning) return true;

    final permission = await Permission.camera.request();
    if (!permission.isGranted) {
      _statusMessage = 'تم رفض إذن الكاميرا — يرجى تفعيل الإذن من إعدادات الهاتف';
      notifyListeners();
      return false;
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _statusMessage = 'لم يتم العثور على كاميرا في هذا الجهاز';
        notifyListeners();
        return false;
      }

      _frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      // Use ResolutionPreset.high so eye aperture has enough pixels (~45-80px)
      // for crisp iris/pupil centroid extraction, while still running ~20-30 FPS.
      _cameraController = CameraController(
        _frontCamera!,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );

      await _cameraController!.initialize();

      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          enableClassification: true,
          enableLandmarks: true,
          enableContours: true,
          enableTracking: true,
          minFaceSize: 0.15,
          performanceMode: FaceDetectorMode.accurate,
        ),
      );

      _isRunning = true;
      _statusMessage = 'تتبع بؤبؤ العين والرأس نشط (ML Kit AI)';
      _fpsWindowStart = DateTime.now();
      _frameCount = 0;

      await _cameraController!.startImageStream(_processCameraImage);
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = '$e';
      _statusMessage = 'تعذر تشغيل الكاميرا: $e';
      await stop();
      return false;
    }
  }

  Future<void> stop() async {
    _isRunning = false;
    _faceDetected = false;
    _isProcessingFrame = false;
    _overlayData = null;

    try {
      if (_cameraController != null) {
        if (_cameraController!.value.isStreamingImages) {
          await _cameraController!.stopImageStream();
        }
        await _cameraController!.dispose();
      }
    } catch (_) {}
    _cameraController = null;

    try {
      await _faceDetector?.close();
    } catch (_) {}
    _faceDetector = null;

    _statusMessage = 'تم إيقاف الكاميرا';
    notifyListeners();
  }

  /// Calibrate current gaze and head posture as exact neutral zero
  void calibrate() {
    _neutralGazeX = _lastRawGazeX;
    _neutralGazeY = _lastRawGazeY;
    _neutralPitch = _lastRawPitch;
    _neutralRoll = _lastRawRoll;
    _neutralYaw = _lastRawYaw;
    _smoothGazeX = 0.0;
    _smoothGazeY = 0.0;
    _smoothPitch = 0.0;
    _smoothRoll = 0.0;
    _smoothYaw = 0.0;
    _statusMessage = 'تمت معايرة مركز العين والرأس بنجاح ✓';
    notifyListeners();
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (!_isRunning || _isProcessingFrame || _faceDetector == null) return;
    _isProcessingFrame = true;

    try {
      final prepared = _buildInputImage(image);
      if (prepared == null) {
        _lastError =
            'صيغة كاميرا غير مدعومة (planes=${image.planes.length}, raw=${image.format.raw})';
        _statusMessage = _lastError!;
        notifyListeners();
        return;
      }

      final faces = await _faceDetector!.processImage(prepared.inputImage);
      _lastError = null;
      _updateFpsCounter();

      if (faces.isEmpty) {
        _faceDetected = false;
        _overlayData = null;
        _lastOpennessPct = 0;
        _deadmanClosed = true;
        _statusMessage = 'لم يتم رصد وجه — وجّه الكاميرا نحو وجهك بإضاءة جيدة';
        _emitSample(
          eyeDirection: WheelchairCommand.stop,
          headDirection: WheelchairCommand.stop,
          eyeOpen: false,
          openness: 0,
        );
        notifyListeners();
        return;
      }

      // Select largest detected face (copy list defensively before sorting)
      final sortedFaces = List<Face>.from(faces)
        ..sort((a, b) => (b.boundingBox.width * b.boundingBox.height)
            .compareTo(a.boundingBox.width * a.boundingBox.height));
      final face = sortedFaces.first;
      _faceDetected = true;

      // 1. Head Pose Euler Angles (unified sign convention:
      // +Pitch = nod forward/down, +Roll = tilt right, +Yaw = turn right)
      final rawPitch = -(face.headEulerAngleX ?? 0.0);
      final rawYaw = -(face.headEulerAngleY ?? 0.0);
      final rawRoll = face.headEulerAngleZ ?? 0.0;

      _lastRawPitch = rawPitch;
      _lastRawRoll = rawRoll;
      _lastRawYaw = rawYaw;

      final calPitch = (rawPitch - _neutralPitch).clamp(-45.0, 45.0);
      final calRoll = (rawRoll - _neutralRoll).clamp(-35.0, 35.0);
      final calYaw = (rawYaw - _neutralYaw).clamp(-60.0, 60.0);

      _smoothPitch += (calPitch - _smoothPitch) * 0.42;
      _smoothRoll += (calRoll - _smoothRoll) * 0.42;
      _smoothYaw += (calYaw - _smoothYaw) * 0.42;

      // 2. Eye Openness & Biometric Deadman Brake (with 220ms blink debounce)
      final leftProb = face.leftEyeOpenProbability ?? 0.85;
      final rightProb = face.rightEyeOpenProbability ?? 0.85;
      final avgOpen = (leftProb + rightProb) / 2.0;
      final opennessPct = (avgOpen * 100.0).round().clamp(0, 100);
      _lastOpennessPct = opennessPct;

      final now = DateTime.now();
      if (avgOpen < 0.28) {
        _eyesClosedSince ??= now;
        if (now.difference(_eyesClosedSince!).inMilliseconds >=
            ProtocolConstants.deadmanEyeCloseMs) {
          _deadmanClosed = true;
        }
      } else {
        _eyesClosedSince = null;
        _deadmanClosed = false;
      }

      // 3. On-Device Pupil / Iris Centroid Estimation inside ML Kit Eye Contours
      final pupilResult = _estimatePupilGaze(
        packedY: prepared.luminanceBytes,
        sensorW: image.width,
        sensorH: image.height,
        rowStride: prepared.luminanceRowStride,
        isBgra: prepared.isBgra,
        rotationDeg: prepared.rotationDegrees,
        face: face,
      );

      _lastRawGazeX = pupilResult.gazeX;
      _lastRawGazeY = pupilResult.gazeY;

      final calGx = (_lastRawGazeX - _neutralGazeX).clamp(-1.0, 1.0);
      final calGy = (_lastRawGazeY - _neutralGazeY).clamp(-1.0, 1.0);

      _smoothGazeX += (calGx - _smoothGazeX) * 0.50;
      _smoothGazeY += (calGy - _smoothGazeY) * 0.50;

      // Build live visual overlay data in upright coordinates
      final rotated90Or270 =
          prepared.rotationDegrees == 90 || prepared.rotationDegrees == 270;
      final uprightSize = rotated90Or270
          ? Size(image.height.toDouble(), image.width.toDouble())
          : Size(image.width.toDouble(), image.height.toDouble());

      _overlayData = FaceTrackingOverlayData(
        imageSize: uprightSize,
        faceBox: face.boundingBox,
        leftEyeContour: pupilResult.leftEyeOffsets,
        rightEyeContour: pupilResult.rightEyeOffsets,
        leftPupil: pupilResult.leftPupilOffset,
        rightPupil: pupilResult.rightPupilOffset,
        isFrontCamera:
            _frontCamera?.lensDirection == CameraLensDirection.front,
      );

      // 4. Classify Independent Eye & Head Directions
      WheelchairCommand eyeDir = WheelchairCommand.stop;
      if (!_deadmanClosed) {
        const deadX = 0.24;
        const deadY = 0.24;
        if (_smoothGazeX.abs() > deadX || _smoothGazeY.abs() > deadY) {
          if (_smoothGazeX.abs() >= _smoothGazeY.abs()) {
            eyeDir = _smoothGazeX > 0
                ? WheelchairCommand.right
                : WheelchairCommand.left;
          } else {
            eyeDir = _smoothGazeY < 0
                ? WheelchairCommand.forward
                : WheelchairCommand.backward;
          }
        }
      }

      WheelchairCommand headDir = WheelchairCommand.stop;
      if (_smoothPitch.abs() > 10.0 || _smoothRoll.abs() > 11.0) {
        if (_smoothPitch.abs() >= _smoothRoll.abs()) {
          headDir = _smoothPitch > 0
              ? WheelchairCommand.forward
              : WheelchairCommand.backward;
        } else {
          headDir = _smoothRoll > 0
              ? WheelchairCommand.right
              : WheelchairCommand.left;
        }
      }

      _statusMessage = _deadmanClosed
          ? 'فرملة الأمان مفعلة — العين مغلقة'
          : 'تم قفل الوجه والبؤبؤ ✓ (${eyeDir.code} / ${headDir.code})';

      _emitSample(
        eyeDirection: eyeDir,
        headDirection: headDir,
        eyeOpen: !_deadmanClosed,
        openness: opennessPct,
      );
      notifyListeners();
    } catch (e) {
      _lastError = 'خطأ معالجة إطار: $e';
      _statusMessage = _lastError!;
      notifyListeners();
    } finally {
      _isProcessingFrame = false;
    }
  }

  /// Estimate normalized pupil offset (-1..+1, -1..+1) from luminance inside
  /// the ML Kit eye contour polygons, excluding dark outer eyelashes.
  _PupilEstimationResult _estimatePupilGaze({
    required Uint8List packedY,
    required int sensorW,
    required int sensorH,
    required int rowStride,
    required bool isBgra,
    required int rotationDeg,
    required Face face,
  }) {
    final leftContour = face.contours[FaceContourType.leftEye]?.points;
    final rightContour = face.contours[FaceContourType.rightEye]?.points;

    final leftOffsets = leftContour
            ?.map((p) => Offset(p.x.toDouble(), p.y.toDouble()))
            .toList() ??
        const <Offset>[];
    final rightOffsets = rightContour
            ?.map((p) => Offset(p.x.toDouble(), p.y.toDouble()))
            .toList() ??
        const <Offset>[];

    final leftEst = (leftContour != null && leftContour.length >= 6)
        ? _pupilCentroidFromContour(
            packedY: packedY,
            sensorW: sensorW,
            sensorH: sensorH,
            rowStride: rowStride,
            isBgra: isBgra,
            rotationDeg: rotationDeg,
            contour: leftContour,
          )
        : null;

    final rightEst = (rightContour != null && rightContour.length >= 6)
        ? _pupilCentroidFromContour(
            packedY: packedY,
            sensorW: sensorW,
            sensorH: sensorH,
            rowStride: rowStride,
            isBgra: isBgra,
            rotationDeg: rotationDeg,
            contour: rightContour,
          )
        : null;

    final samples = <_SingleEyeEstimate>[
      if (leftEst != null) leftEst,
      if (rightEst != null) rightEst,
    ];

    if (samples.isEmpty) {
      // Fallback: derive subtle gaze from head orientation if eye aperture is occluded
      return _PupilEstimationResult(
        gazeX: (_smoothYaw / 35.0).clamp(-1.0, 1.0),
        gazeY: (_smoothPitch / 30.0).clamp(-1.0, 1.0),
        leftEyeOffsets: leftOffsets,
        rightEyeOffsets: rightOffsets,
        leftPupilOffset: null,
        rightPupilOffset: null,
      );
    }

    final avgX =
        samples.fold<double>(0.0, (s, p) => s + p.normX) / samples.length;
    final avgY =
        samples.fold<double>(0.0, (s, p) => s + p.normY) / samples.length;

    return _PupilEstimationResult(
      gazeX: avgX.clamp(-1.0, 1.0),
      gazeY: avgY.clamp(-1.0, 1.0),
      leftEyeOffsets: leftOffsets,
      rightEyeOffsets: rightOffsets,
      leftPupilOffset: leftEst?.pupilCenter,
      rightPupilOffset: rightEst?.pupilCenter,
    );
  }

  _SingleEyeEstimate? _pupilCentroidFromContour({
    required Uint8List packedY,
    required int sensorW,
    required int sensorH,
    required int rowStride,
    required bool isBgra,
    required int rotationDeg,
    required List<math.Point<int>> contour,
  }) {
    double minX = contour.first.x.toDouble();
    double maxX = minX;
    double minY = contour.first.y.toDouble();
    double maxY = minY;
    for (final p in contour) {
      if (p.x < minX) minX = p.x.toDouble();
      if (p.x > maxX) maxX = p.x.toDouble();
      if (p.y < minY) minY = p.y.toDouble();
      if (p.y > maxY) maxY = p.y.toDouble();
    }

    final w = maxX - minX;
    final h = maxY - minY;
    if (w < 8.0 || h < 4.0) return null;

    final midX = (minX + maxX) * 0.5;
    final midY = (minY + maxY) * 0.5;

    // Shrink the eye contour slightly inward (trimming outer corners & upper eyelashes)
    final shrunk = <Offset>[];
    for (final p in contour) {
      final dx = p.x - midX;
      final dy = p.y - midY;
      final yScale = dy < 0 ? 0.78 : 0.88; // trim upper eyelash rim harder
      shrunk.add(Offset(midX + dx * 0.86, midY + dy * yScale));
    }

    final startX = (minX + w * 0.08).floor();
    final endX = (maxX - w * 0.08).ceil();
    final startY = (minY + h * 0.14).floor();
    final endY = (maxY - h * 0.06).ceil();
    final stride = w > 55 ? 2 : 1;

    final hist = Int32List(256);
    final samplesX = <double>[];
    final samplesY = <double>[];
    final samplesLum = <int>[];
    int count = 0;

    for (int uy = startY; uy <= endY; uy += stride) {
      for (int ux = startX; ux <= endX; ux += stride) {
        if (!_pointInPolygon(ux.toDouble(), uy.toDouble(), shrunk)) continue;

        final mapped = unrotateToSensor(
          ux,
          uy,
          sensorW,
          sensorH,
          rotationDeg,
        );
        final sx = mapped.$1;
        final sy = mapped.$2;
        if (sx < 0 || sx >= sensorW || sy < 0 || sy >= sensorH) continue;

        int lum;
        if (isBgra) {
          final idx = sy * rowStride + sx * 4;
          if (idx + 2 >= packedY.length) continue;
          lum = (packedY[idx] * 114 +
                  packedY[idx + 1] * 587 +
                  packedY[idx + 2] * 299) ~/
              1000;
        } else {
          final idx = sy * rowStride + sx;
          if (idx >= packedY.length) continue;
          lum = packedY[idx];
        }

        hist[lum]++;
        samplesX.add(ux.toDouble());
        samplesY.add(uy.toDouble());
        samplesLum.add(lum);
        count++;
      }
    }

    if (count < 8) return null;

    // Find 20th-percentile luminance (darkest 20% strictly inside eye aperture = pupil/iris)
    // and 80th-percentile (sclera reference) to confirm valid iris contrast.
    final targetDark = math.max(3, (count * 0.22).round());
    final targetBright = math.max(targetDark + 1, (count * 0.80).round());
    int accum = 0;
    int darkThresh = 0;
    int brightRef = 255;
    bool foundDark = false;

    for (int l = 0; l < 256; l++) {
      accum += hist[l];
      if (!foundDark && accum >= targetDark) {
        darkThresh = l;
        foundDark = true;
      }
      if (accum >= targetBright) {
        brightRef = l;
        break;
      }
    }

    if (brightRef - darkThresh < 6) {
      return _SingleEyeEstimate(
        normX: 0.0,
        normY: 0.0,
        pupilCenter: Offset(midX, midY),
      );
    }

    final cutoff = darkThresh + 4;
    double sumWx = 0.0;
    double sumWy = 0.0;
    double totalW = 0.0;

    for (int i = 0; i < count; i++) {
      final lum = samplesLum[i];
      if (lum <= cutoff) {
        final d = (cutoff - lum + 1).toDouble();
        final weight = d * d;
        sumWx += samplesX[i] * weight;
        sumWy += samplesY[i] * weight;
        totalW += weight;
      }
    }

    if (totalW <= 0.0) return null;
    final cx = sumWx / totalW;
    final cy = sumWy / totalW;

    // Unmirrored camera coordinates: looking user-RIGHT shifts pupil toward smaller X
    final isFront = _frontCamera?.lensDirection == CameraLensDirection.front;
    final rawNormX = (cx - midX) / math.max(1.0, w * 0.16);
    final normX = (isFront ? -rawNormX : rawNormX).clamp(-1.0, 1.0);
    final normY = ((cy - midY) / math.max(1.0, h * 0.22)).clamp(-1.0, 1.0);

    return _SingleEyeEstimate(
      normX: normX,
      normY: normY,
      pupilCenter: Offset(cx, cy),
    );
  }

  static bool _pointInPolygon(double x, double y, List<Offset> poly) {
    bool inside = false;
    final n = poly.length;
    for (int i = 0, j = n - 1; i < n; j = i++) {
      final xi = poly[i].dx;
      final yi = poly[i].dy;
      final xj = poly[j].dx;
      final yj = poly[j].dy;
      final intersect = ((yi > y) != (yj > y)) &&
          (x < (xj - xi) * (y - yi) / ((yj - yi) == 0 ? 1e-6 : (yj - yi)) + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }

  /// Map upright ML Kit pixel `(ux, uy)` back to raw sensor coordinates `(sx, sy)`
  /// for a clockwise rotation of `rotationDeg` degrees.
  @visibleForTesting
  static (int, int) unrotateToSensor(
    int ux,
    int uy,
    int sensorW,
    int sensorH,
    int rotationDeg,
  ) {
    switch (rotationDeg) {
      case 90:
        return (uy, sensorH - 1 - ux);
      case 180:
        return (sensorW - 1 - ux, sensorH - 1 - uy);
      case 270:
        return (sensorW - 1 - uy, ux);
      case 0:
      default:
        return (ux, uy);
    }
  }

  /// Convert 3-plane Android YUV_420_888 (or padded NV21) into tightly-packed NV21
  /// so Google ML Kit accepts every Android device (Camera2 & CameraX) reliably.
  @visibleForTesting
  static Uint8List convertYuv420PlanesToNv21({
    required int width,
    required int height,
    required Uint8List yBytes,
    required int yRowStride,
    required int yPixelStride,
    required Uint8List uBytes,
    required int uRowStride,
    required int uPixelStride,
    required Uint8List vBytes,
    required int vRowStride,
    required int vPixelStride,
    Uint8List? reuseBuffer,
  }) {
    final ySize = width * height;
    final uvHeight = height ~/ 2;
    final uvWidth = width ~/ 2;
    final totalSize = ySize + uvWidth * uvHeight * 2;
    final out = (reuseBuffer != null && reuseBuffer.length == totalSize)
        ? reuseBuffer
        : Uint8List(totalSize);

    // 1. Tightly pack Y plane
    if (yRowStride == width && yPixelStride == 1 && yBytes.length >= ySize) {
      out.setRange(0, ySize, yBytes);
    } else {
      int dst = 0;
      for (int row = 0; row < height; row++) {
        final rowStart = row * yRowStride;
        if (yPixelStride == 1 && rowStart + width <= yBytes.length) {
          out.setRange(dst, dst + width, yBytes, rowStart);
          dst += width;
        } else {
          for (int col = 0; col < width; col++) {
            final idx = rowStart + col * yPixelStride;
            out[dst++] = idx < yBytes.length ? yBytes[idx] : 0;
          }
        }
      }
    }

    // 2. Interleave V then U (NV21 layout)
    int dst = ySize;
    for (int row = 0; row < uvHeight; row++) {
      final vRowStart = row * vRowStride;
      final uRowStart = row * uRowStride;
      for (int col = 0; col < uvWidth; col++) {
        final vIdx = vRowStart + col * vPixelStride;
        final uIdx = uRowStart + col * uPixelStride;
        out[dst++] = vIdx < vBytes.length ? vBytes[vIdx] : 128;
        out[dst++] = uIdx < uBytes.length ? uBytes[uIdx] : 128;
      }
    }

    return out;
  }

  int _computeAndroidRotationDegrees() {
    final sensorOrientation = _frontCamera?.sensorOrientation ?? 0;
    final deviceOrientation =
        _cameraController?.value.deviceOrientation ?? DeviceOrientation.portraitUp;
    final deviceDeg = _orientations[deviceOrientation] ?? 0;

    if (_frontCamera?.lensDirection == CameraLensDirection.front) {
      return (sensorOrientation + deviceDeg) % 360;
    } else {
      return (sensorOrientation - deviceDeg + 360) % 360;
    }
  }

  _PreparedFrame? _buildInputImage(CameraImage image) {
    if (_frontCamera == null || image.planes.isEmpty) return null;

    if (Platform.isIOS) {
      final rotation = InputImageRotationValue.fromRawValue(
        _frontCamera!.sensorOrientation,
      );
      if (rotation == null) return null;
      final plane = image.planes.first;
      final input = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.bgra8888,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
      return _PreparedFrame(
        inputImage: input,
        luminanceBytes: plane.bytes,
        luminanceRowStride: plane.bytesPerRow,
        isBgra: true,
        rotationDegrees: _frontCamera!.sensorOrientation,
      );
    }

    // Android: compute official rotation compensation & always feed tightly-packed NV21
    final rotDeg = _computeAndroidRotationDegrees();
    final rotation = InputImageRotationValue.fromRawValue(rotDeg);
    if (rotation == null) return null;

    final width = image.width;
    final height = image.height;
    final ySize = width * height;
    final totalNv21 = ySize + (width ~/ 2) * (height ~/ 2) * 2;

    Uint8List nv21Bytes;
    int yStride = width;

    if (image.planes.length == 1 && image.format.raw == 17) {
      final p0 = image.planes.first;
      if (p0.bytesPerRow == width && p0.bytes.length >= totalNv21) {
        nv21Bytes = p0.bytes;
      } else {
        // Strip row stride padding so ML Kit never rejects padded NV21 buffers
        _nv21Buffer = (_nv21Buffer != null && _nv21Buffer!.length == totalNv21)
            ? _nv21Buffer
            : Uint8List(totalNv21);
        final out = _nv21Buffer!;
        final src = p0.bytes;
        final stride = p0.bytesPerRow;
        for (int row = 0; row < height; row++) {
          final start = row * stride;
          if (start + width <= src.length) {
            out.setRange(row * width, (row + 1) * width, src, start);
          }
        }
        final uvSrcBase = stride * height;
        final uvHeight = height ~/ 2;
        for (int row = 0; row < uvHeight; row++) {
          final start = uvSrcBase + row * stride;
          if (start + width <= src.length) {
            out.setRange(
              ySize + row * width,
              ySize + (row + 1) * width,
              src,
              start,
            );
          }
        }
        nv21Bytes = out;
      }
    } else if (image.planes.length >= 3) {
      final yPlane = image.planes[0];
      final uPlane = image.planes[1];
      final vPlane = image.planes[2];
      _nv21Buffer = convertYuv420PlanesToNv21(
        width: width,
        height: height,
        yBytes: yPlane.bytes,
        yRowStride: yPlane.bytesPerRow,
        yPixelStride: yPlane.bytesPerPixel ?? 1,
        uBytes: uPlane.bytes,
        uRowStride: uPlane.bytesPerRow,
        uPixelStride: uPlane.bytesPerPixel ?? 1,
        vBytes: vPlane.bytes,
        vRowStride: vPlane.bytesPerRow,
        vPixelStride: vPlane.bytesPerPixel ?? 1,
        reuseBuffer: _nv21Buffer,
      );
      nv21Bytes = _nv21Buffer!;
    } else {
      return null;
    }

    final input = InputImage.fromBytes(
      bytes: nv21Bytes,
      metadata: InputImageMetadata(
        size: Size(width.toDouble(), height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: yStride,
      ),
    );

    return _PreparedFrame(
      inputImage: input,
      luminanceBytes: nv21Bytes,
      luminanceRowStride: yStride,
      isBgra: false,
      rotationDegrees: rotDeg,
    );
  }

  void _emitSample({
    required WheelchairCommand eyeDirection,
    required WheelchairCommand headDirection,
    required bool eyeOpen,
    required int openness,
  }) {
    final data = EyeTrackingData(
      direction: eyeDirection,
      command: eyeOpen ? eyeDirection : WheelchairCommand.stop,
      eyeCommand: eyeOpen ? eyeDirection : WheelchairCommand.stop,
      headCommand: headDirection,
      gazeX: eyeOpen ? _smoothGazeX : 0.0,
      gazeY: eyeOpen ? _smoothGazeY : 0.0,
      eyeOpen: eyeOpen,
      eyeOpenness: openness,
      headPitch: _smoothPitch,
      headRoll: _smoothRoll,
      headYaw: _smoothYaw,
      source: ControlSource.mlKitCamera,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    _onTrackingData?.call(data);
  }

  void _updateFpsCounter() {
    _frameCount++;
    final elapsedMs = DateTime.now().difference(_fpsWindowStart).inMilliseconds;
    if (elapsedMs >= 1000) {
      _processedFps = ((_frameCount * 1000) / elapsedMs).round();
      _frameCount = 0;
      _fpsWindowStart = DateTime.now();
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }
}

class _PreparedFrame {
  const _PreparedFrame({
    required this.inputImage,
    required this.luminanceBytes,
    required this.luminanceRowStride,
    required this.isBgra,
    required this.rotationDegrees,
  });

  final InputImage inputImage;
  final Uint8List luminanceBytes;
  final int luminanceRowStride;
  final bool isBgra;
  final int rotationDegrees;
}

class _SingleEyeEstimate {
  const _SingleEyeEstimate({
    required this.normX,
    required this.normY,
    required this.pupilCenter,
  });

  final double normX;
  final double normY;
  final Offset pupilCenter;
}

class _PupilEstimationResult {
  const _PupilEstimationResult({
    required this.gazeX,
    required this.gazeY,
    required this.leftEyeOffsets,
    required this.rightEyeOffsets,
    required this.leftPupilOffset,
    required this.rightPupilOffset,
  });

  final double gazeX;
  final double gazeY;
  final List<Offset> leftEyeOffsets;
  final List<Offset> rightEyeOffsets;
  final Offset? leftPupilOffset;
  final Offset? rightPupilOffset;
}
