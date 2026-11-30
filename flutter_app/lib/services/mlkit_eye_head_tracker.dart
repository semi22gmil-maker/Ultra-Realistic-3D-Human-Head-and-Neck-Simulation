import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:permission_handler/permission_handler.dart';
import '../core/constants/protocol_constants.dart';
import '../models/motion_models.dart';

typedef EyeTrackingCallback = void Function(EyeTrackingData data);

class MlKitEyeHeadTracker extends ChangeNotifier {
  CameraController? _cameraController;
  CameraDescription? _frontCamera;
  FaceDetector? _faceDetector;

  bool _isRunning = false;
  bool _isProcessingFrame = false;
  bool _faceDetected = false;
  String _statusMessage = 'الكاميرا متوقفة — اضغط للتشغيل';
  int _processedFps = 0;
  int _frameCount = 0;
  DateTime _fpsWindowStart = DateTime.now();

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

  EyeTrackingCallback? _onTrackingData;

  CameraController? get cameraController => _cameraController;
  bool get isRunning => _isRunning;
  bool get faceDetected => _faceDetected;
  bool get isDeadmanActive => _deadmanClosed;
  int get opennessPercent => _lastOpennessPct;
  int get fps => _processedFps;
  String get statusMessage => _statusMessage;

  bool get isPlatformSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<bool> start(EyeTrackingCallback onData) async {
    _onTrackingData = onData;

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

      _cameraController = CameraController(
        _frontCamera!,
        ResolutionPreset.medium,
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
          minFaceSize: 0.18,
          performanceMode: FaceDetectorMode.fast,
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
      _statusMessage = 'تعذر تشغيل الكاميرا: $e';
      await stop();
      return false;
    }
  }

  Future<void> stop() async {
    _isRunning = false;
    _faceDetected = false;
    _isProcessingFrame = false;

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
      final inputImage = _buildInputImage(image);
      if (inputImage == null) {
        _isProcessingFrame = false;
        return;
      }

      final faces = await _faceDetector!.processImage(inputImage);
      _updateFpsCounter();

      if (faces.isEmpty) {
        _faceDetected = false;
        _lastOpennessPct = 0;
        _deadmanClosed = true;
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

      // 1. Head Pose Euler Angles (unified sign convention: +Pitch = nod forward/down, +Roll = tilt right)
      final rawPitch = -(face.headEulerAngleX ?? 0.0);
      final rawYaw = -(face.headEulerAngleY ?? 0.0);
      final rawRoll = face.headEulerAngleZ ?? 0.0;

      _lastRawPitch = rawPitch;
      _lastRawRoll = rawRoll;
      _lastRawYaw = rawYaw;

      final calPitch = (rawPitch - _neutralPitch).clamp(-45.0, 45.0);
      final calRoll = (rawRoll - _neutralRoll).clamp(-35.0, 35.0);
      final calYaw = (rawYaw - _neutralYaw).clamp(-60.0, 60.0);

      _smoothPitch += (calPitch - _smoothPitch) * 0.35;
      _smoothRoll += (calRoll - _smoothRoll) * 0.35;
      _smoothYaw += (calYaw - _smoothYaw) * 0.35;

      // 2. Eye Openness & Biometric Deadman Brake (with 220ms blink debounce)
      final leftProb = face.leftEyeOpenProbability ?? 0.85;
      final rightProb = face.rightEyeOpenProbability ?? 0.85;
      final avgOpen = (leftProb + rightProb) / 2.0;
      final opennessPct = (avgOpen * 100.0).round().clamp(0, 100);
      _lastOpennessPct = opennessPct;

      final now = DateTime.now();
      if (avgOpen < 0.30) {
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
      final gazeEstimate = _estimatePupilGaze(image, face);
      _lastRawGazeX = gazeEstimate.$1;
      _lastRawGazeY = gazeEstimate.$2;

      final calGx = (_lastRawGazeX - _neutralGazeX).clamp(-1.0, 1.0);
      final calGy = (_lastRawGazeY - _neutralGazeY).clamp(-1.0, 1.0);

      _smoothGazeX += (calGx - _smoothGazeX) * 0.45;
      _smoothGazeY += (calGy - _smoothGazeY) * 0.45;

      // 4. Classify Independent Eye & Head Directions
      WheelchairCommand eyeDir = WheelchairCommand.stop;
      if (!_deadmanClosed) {
        const deadX = 0.28;
        const deadY = 0.28;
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
      if (_smoothPitch.abs() > 11.0 || _smoothRoll.abs() > 12.0) {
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

      _emitSample(
        eyeDirection: eyeDir,
        headDirection: headDir,
        eyeOpen: !_deadmanClosed,
        openness: opennessPct,
      );
      notifyListeners();
    } catch (_) {
      // Drop malformed frame cleanly without crashing stream
    } finally {
      _isProcessingFrame = false;
    }
  }

  /// Estimate normalized pupil offset (-1..+1, -1..+1) from camera luminance inside eye contours.
  (double, double) _estimatePupilGaze(CameraImage image, Face face) {
    if (image.planes.isEmpty) return (0.0, 0.0);
    final leftContour = face.contours[FaceContourType.leftEye]?.points;
    final rightContour = face.contours[FaceContourType.rightEye]?.points;

    final samples = <(double, double)>[];
    for (final pts in [leftContour, rightContour]) {
      if (pts == null || pts.length < 4) continue;
      final est = _pupilCentroidFromContour(image, pts);
      if (est != null) samples.add(est);
    }

    if (samples.isEmpty) {
      // Fallback: subtle gaze derived from yaw/pitch if contours are occluded
      return (
        (_smoothYaw / 40.0).clamp(-1.0, 1.0),
        (_smoothPitch / 35.0).clamp(-1.0, 1.0),
      );
    }

    final avgX =
        samples.fold<double>(0.0, (s, p) => s + p.$1) / samples.length;
    final avgY =
        samples.fold<double>(0.0, (s, p) => s + p.$2) / samples.length;
    return (avgX.clamp(-1.0, 1.0), avgY.clamp(-1.0, 1.0));
  }

  (double, double)? _pupilCentroidFromContour(
    CameraImage image,
    List<math.Point<int>> contour,
  ) {
    int minX = contour.first.x;
    int maxX = contour.first.x;
    int minY = contour.first.y;
    int maxY = contour.first.y;
    for (final p in contour) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }

    final w = maxX - minX;
    final h = maxY - minY;
    if (w < 8 || h < 5) return null;

    final orientation = _frontCamera?.sensorOrientation ?? 0;
    final imgW = image.width;
    final imgH = image.height;
    final plane = image.planes.first;
    final bytes = plane.bytes;
    final rowStride = plane.bytesPerRow;
    final isBgra = Platform.isIOS;

    // Sample interior luminance grid (stride 2 for high speed)
    int minLum = 255;
    double sumLum = 0.0;
    int count = 0;
    final grid = <(double, double, int)>[];

    for (int y = minY; y <= maxY; y += 2) {
      for (int x = minX; x <= maxX; x += 2) {
        final mapped = _unrotateToSensor(x, y, imgW, imgH, orientation);
        final sx = mapped.$1;
        final sy = mapped.$2;
        if (sx < 0 || sx >= imgW || sy < 0 || sy >= imgH) continue;

        int lum;
        if (isBgra) {
          final idx = sy * rowStride + sx * 4;
          if (idx + 2 >= bytes.length) continue;
          lum = ((bytes[idx] * 114 + bytes[idx + 1] * 587 + bytes[idx + 2] * 299) ~/ 1000);
        } else {
          final idx = sy * rowStride + sx;
          if (idx >= bytes.length) continue;
          lum = bytes[idx];
        }

        if (lum < minLum) minLum = lum;
        sumLum += lum;
        count++;
        grid.add((x.toDouble(), y.toDouble(), lum));
      }
    }

    if (count < 6) return null;
    final avgLum = sumLum / count;
    final contrast = avgLum - minLum;
    if (contrast < 10.0) return null;

    final thresh = minLum + math.max(10.0, contrast * 0.38);
    double sumWx = 0.0;
    double sumWy = 0.0;
    double totalW = 0.0;

    for (final px in grid) {
      if (px.$3 <= thresh) {
        final weight = (thresh - px.$3) * (thresh - px.$3);
        sumWx += px.$1 * weight;
        sumWy += px.$2 * weight;
        totalW += weight;
      }
    }

    if (totalW <= 0.0) return null;
    final cx = sumWx / totalW;
    final cy = sumWy / totalW;
    final midX = (minX + maxX) / 2.0;
    final midY = (minY + maxY) / 2.0;

    // Front camera is mirrored so looking right shifts pupil right on preview
    final normX = -((cx - midX) / math.max(1.0, w * 0.24)).clamp(-1.0, 1.0);
    final normY = ((cy - midY) / math.max(1.0, h * 0.26)).clamp(-1.0, 1.0);
    return (normX, normY);
  }

  (int, int) _unrotateToSensor(
    int rx,
    int ry,
    int sensorW,
    int sensorH,
    int rotationDeg,
  ) {
    switch (rotationDeg) {
      case 90:
        return (ry, sensorH - 1 - rx);
      case 180:
        return (sensorW - 1 - rx, sensorH - 1 - ry);
      case 270:
        return (sensorW - 1 - ry, rx);
      case 0:
      default:
        return (rx, ry);
    }
  }

  InputImage? _buildInputImage(CameraImage image) {
    if (_frontCamera == null || image.planes.isEmpty) return null;

    final rotation = InputImageRotationValue.fromRawValue(
      _frontCamera!.sensorOrientation,
    );
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;

    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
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
