import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;

class Vec3 {
  const Vec3(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;
}

class HeadMeshModel {
  HeadMeshModel({
    required this.name,
    required this.originalVertices,
    required this.originalTriangles,
    required this.minY,
    required this.maxY,
    required this.maxDim,
    required this.leftEye,
    required this.rightEye,
    required this.eyeRadius,
    required this.vertices,
    required this.triangles,
  });

  final String name;
  final int originalVertices;
  final int originalTriangles;
  final double minY;
  final double maxY;
  final double maxDim;
  final Vec3 leftEye;
  final Vec3 rightEye;
  final double eyeRadius;

  /// Packed [x0, y0, z0, x1, y1, z1, ...] for tight 60FPS cache-friendly loops.
  final Float64List vertices;

  /// Packed [a0, b0, c0, a1, b1, c1, ...].
  final Int32List triangles;

  int get vertexCount => vertices.length ~/ 3;
  int get triangleCount => triangles.length ~/ 3;
  double get height => maxY - minY;

  static Future<HeadMeshModel> loadAsset() async {
    try {
      final raw = await rootBundle.loadString('assets/models/head_wireframe.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return HeadMeshModel.fromJson(decoded);
    } catch (_) {
      return HeadMeshModel.proceduralFallback();
    }
  }

  factory HeadMeshModel.fromJson(Map<String, dynamic> json) {
    final vertsList = json['vertices'] as List<dynamic>;
    final trisList = json['triangles'] as List<dynamic>;

    final verts = Float64List(vertsList.length * 3);
    for (int i = 0; i < vertsList.length; i++) {
      final v = vertsList[i] as List<dynamic>;
      verts[i * 3] = (v[0] as num).toDouble();
      verts[i * 3 + 1] = (v[1] as num).toDouble();
      verts[i * 3 + 2] = (v[2] as num).toDouble();
    }

    final tris = Int32List(trisList.length * 3);
    for (int i = 0; i < trisList.length; i++) {
      final t = trisList[i] as List<dynamic>;
      tris[i * 3] = (t[0] as num).toInt();
      tris[i * 3 + 1] = (t[1] as num).toInt();
      tris[i * 3 + 2] = (t[2] as num).toInt();
    }

    final le = (json['leftEye'] as List<dynamic>?) ?? const [0.65, 1.67, 1.76];
    final re = (json['rightEye'] as List<dynamic>?) ?? const [-0.68, 1.67, 1.76];

    return HeadMeshModel(
      name: (json['name'] as String?) ?? 'LeePerrySmith Biometric Scan',
      originalVertices: (json['originalVertices'] as num?)?.toInt() ?? vertsList.length,
      originalTriangles: (json['originalTriangles'] as num?)?.toInt() ?? trisList.length,
      minY: (json['minY'] as num?)?.toDouble() ?? -3.97,
      maxY: (json['maxY'] as num?)?.toDouble() ?? 3.97,
      maxDim: (json['maxDim'] as num?)?.toDouble() ?? 8.55,
      leftEye: Vec3(
        (le[0] as num).toDouble(),
        (le[1] as num).toDouble(),
        (le[2] as num).toDouble(),
      ),
      rightEye: Vec3(
        (re[0] as num).toDouble(),
        (re[1] as num).toDouble(),
        (re[2] as num).toDouble(),
      ),
      eyeRadius: (json['eyeRadius'] as num?)?.toDouble() ?? 0.30,
      vertices: verts,
      triangles: tris,
    );
  }

  /// Lightweight procedural anatomical head & neck fallback if asset fails to load.
  factory HeadMeshModel.proceduralFallback() {
    const latSteps = 18;
    const lonSteps = 24;
    final rawVerts = <double>[];
    final rawTris = <int>[];

    for (int i = 0; i <= latSteps; i++) {
      final v = i / latSteps; // 0 = neck base, 1 = skull crown
      final y = -3.2 + v * 6.8;

      double rx;
      double rz;
      double zShift = 0.0;

      if (v < 0.25) {
        // Cervical neck cylinder tapering into shoulders
        final t = v / 0.25;
        rx = 1.85 - t * 0.65;
        rz = 1.35 - t * 0.20;
      } else {
        // Cranial ovoid with subtle chin & brow sculpt
        final t = (v - 0.25) / 0.75;
        final phi = (t - 0.5) * math.pi;
        final profile = math.cos(phi).clamp(0.08, 1.0);
        rx = 1.75 * profile * (t < 0.3 ? 0.85 : 1.0);
        rz = 2.05 * profile;
        if (t > 0.2 && t < 0.55) zShift = 0.18;
      }

      for (int j = 0; j < lonSteps; j++) {
        final theta = (j / lonSteps) * 2.0 * math.pi;
        final x = math.sin(theta) * rx;
        final z = math.cos(theta) * rz + zShift;
        rawVerts.addAll([x, y, z]);
      }
    }

    for (int i = 0; i < latSteps; i++) {
      for (int j = 0; j < lonSteps; j++) {
        final nextJ = (j + 1) % lonSteps;
        final a = i * lonSteps + j;
        final b = (i + 1) * lonSteps + j;
        final c = (i + 1) * lonSteps + nextJ;
        final d = i * lonSteps + nextJ;
        rawTris.addAll([a, b, c, a, c, d]);
      }
    }

    return HeadMeshModel(
      name: 'Procedural Anatomical Head & Cervical Rig',
      originalVertices: rawVerts.length ~/ 3,
      originalTriangles: rawTris.length ~/ 3,
      minY: -3.2,
      maxY: 3.6,
      maxDim: 6.8,
      leftEye: const Vec3(0.62, 1.25, 1.72),
      rightEye: const Vec3(-0.62, 1.25, 1.72),
      eyeRadius: 0.28,
      vertices: Float64List.fromList(rawVerts),
      triangles: Int32List.fromList(rawTris),
    );
  }
}
