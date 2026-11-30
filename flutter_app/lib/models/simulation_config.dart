enum WireframeStyle {
  pureWireframe('شبكي علمي أبيض نقي (Pure Wireframe)'),
  depthWireframe('شبكي متدرج العمق (Depth Wireframe)'),
  shadedWireframe('شبكي مع إضاءة تشريحية (Shaded Wireframe)'),
  solidMonochrome('مجسم حيوي أحادي اللون (Biometric Solid)');

  const WireframeStyle(this.arLabel);
  final String arLabel;
}

class CalibrationOffset {
  const CalibrationOffset({
    this.pitchOffset = 0.0,
    this.rollOffset = 0.0,
    this.yawOffset = 0.0,
  });

  final double pitchOffset;
  final double rollOffset;
  final double yawOffset;
}

class SimulationConfig {
  const SimulationConfig({
    this.sensitivity = 1.0,
    this.smoothing = 0.22,
    this.pitchMin = -45.0,
    this.pitchMax = 45.0,
    this.rollMin = -35.0,
    this.rollMax = 35.0,
    this.yawMin = -60.0,
    this.yawMax = 60.0,
    this.deadband = 3.0,
    this.threshold = 12.0,
    this.neckDistribution = 0.35,
    this.wireframeStyle = WireframeStyle.depthWireframe,
    this.showGazeRays = true,
    this.showFloorReticle = true,
    this.cameraFov = 38.0,
  });

  final double sensitivity;
  final double smoothing;
  final double pitchMin;
  final double pitchMax;
  final double rollMin;
  final double rollMax;
  final double yawMin;
  final double yawMax;
  final double deadband;
  final double threshold;
  final double neckDistribution;
  final WireframeStyle wireframeStyle;
  final bool showGazeRays;
  final bool showFloorReticle;
  final double cameraFov;

  SimulationConfig copyWith({
    double? sensitivity,
    double? smoothing,
    double? pitchMin,
    double? pitchMax,
    double? rollMin,
    double? rollMax,
    double? yawMin,
    double? yawMax,
    double? deadband,
    double? threshold,
    double? neckDistribution,
    WireframeStyle? wireframeStyle,
    bool? showGazeRays,
    bool? showFloorReticle,
    double? cameraFov,
  }) {
    return SimulationConfig(
      sensitivity: sensitivity ?? this.sensitivity,
      smoothing: smoothing ?? this.smoothing,
      pitchMin: pitchMin ?? this.pitchMin,
      pitchMax: pitchMax ?? this.pitchMax,
      rollMin: rollMin ?? this.rollMin,
      rollMax: rollMax ?? this.rollMax,
      yawMin: yawMin ?? this.yawMin,
      yawMax: yawMax ?? this.yawMax,
      deadband: deadband ?? this.deadband,
      threshold: threshold ?? this.threshold,
      neckDistribution: neckDistribution ?? this.neckDistribution,
      wireframeStyle: wireframeStyle ?? this.wireframeStyle,
      showGazeRays: showGazeRays ?? this.showGazeRays,
      showFloorReticle: showFloorReticle ?? this.showFloorReticle,
      cameraFov: cameraFov ?? this.cameraFov,
    );
  }
}
