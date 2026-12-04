
import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'routing_service.dart';

// ============================================
// NAVIGATION GUIDANCE STATUS
// ============================================

enum GuidanceStatus {
  active,
  unavailable,
  inaccurateGps,
  staleGps,
  offRoute,
  uncertainPosition,
}

// ============================================
// NAVIGATION GUIDANCE RESULT
// ============================================

class GuidanceResult {
  final GuidanceStatus status;

  final int? stepIndex;
  final RouteStep? currentStep;
  final RouteStep? nextStep;

  final double? distanceToNextManeuverMeters;
  final double? remainingDistanceMeters;
  final double? remainingDurationSeconds;
  final double? distanceFromRouteMeters;

  const GuidanceResult({
    required this.status,
    this.stepIndex,
    this.currentStep,
    this.nextStep,
    this.distanceToNextManeuverMeters,
    this.remainingDistanceMeters,
    this.remainingDurationSeconds,
    this.distanceFromRouteMeters,
  });

  bool get isActive =>
      status == GuidanceStatus.active;

  String get statusMessage {
    switch (status) {
      case GuidanceStatus.active:
        return 'Navigation guidance active';

      case GuidanceStatus.unavailable:
        return 'Navigation instructions are unavailable.';

      case GuidanceStatus.inaccurateGps:
        return 'Waiting for a more accurate GPS location.';

      case GuidanceStatus.staleGps:
        return 'Waiting for a recent GPS location.';

      case GuidanceStatus.offRoute:
        return 'You may be outside the calculated route.';

      case GuidanceStatus.uncertainPosition:
        return 'Unable to confidently match your location to the route.';
    }
  }

  String get formattedManeuverDistance =>
      _formatDistance(distanceToNextManeuverMeters);

  String get formattedRemainingDistance =>
      _formatDistance(remainingDistanceMeters);

  String get formattedRemainingDuration {
    final seconds = remainingDurationSeconds;

    if (seconds == null) {
      return '--';
    }

    final minutes = (seconds / 60).ceil();

    if (minutes < 60) {
      return '$minutes min';
    }

    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;

    return '$hours hr $remainingMinutes min';
  }

  static String _formatDistance(double? meters) {
    if (meters == null) {
      return '--';
    }

    if (meters < 1000) {
      return '${meters.round()} m';
    }

    return '${(meters / 1000).toStringAsFixed(2)} km';
  }
}

// ============================================
// INTERNAL ROUTE PROJECTION
// ============================================

class _RouteProjection {
  final int segmentIndex;
  final double fraction;
  final double distanceFromRoute;
  final double progressMeters;

  const _RouteProjection({
    required this.segmentIndex,
    required this.fraction,
    required this.distanceFromRoute,
    required this.progressMeters,
  });
}

// ============================================
// NAVIGATION GUIDANCE ENGINE
// ============================================

class NavigationGuidance {
  static const double maximumGpsAccuracy = 50;

  static const Duration maximumGpsAge =
      Duration(seconds: 30);

  static const double maximumRouteDeviation = 60;

  static const double _earthRadius = 6371000;

  final Distance _distance = const Distance();

  RoadRoute? _route;

  List<double> _cumulativeDistances = [];

  double? _lastProgressMeters;

  DateTime? _lastTimestamp;

  // ==========================================
  // RESET GUIDANCE
  // ==========================================

  void reset() {
    _route = null;
    _cumulativeDistances = [];
    _lastProgressMeters = null;
    _lastTimestamp = null;
  }

  // ==========================================
  // INITIALIZE ROUTE
  // ==========================================

  void _prepareRoute(RoadRoute route) {
    if (identical(_route, route)) {
      return;
    }

    reset();

    _route = route;

    _cumulativeDistances = List<double>.filled(
      route.points.length,
      0,
    );

    for (int i = 1; i < route.points.length; i++) {
      final segmentDistance = _distance.as(
        LengthUnit.Meter,
        route.points[i - 1],
        route.points[i],
      );

      _cumulativeDistances[i] =
          _cumulativeDistances[i - 1] +
              segmentDistance;
    }
  }

  // ==========================================
  // CALCULATE GUIDANCE
  // ==========================================

  GuidanceResult update({
    required RoadRoute route,
    required LatLng position,
    required double accuracy,
    required DateTime timestamp,
  }) {
    if (!route.hasInstructions ||
        route.points.length < 2) {
      reset();

      return const GuidanceResult(
        status: GuidanceStatus.unavailable,
      );
    }

    _prepareRoute(route);

    // ========================================
    // VALIDATE GPS ACCURACY
    // ========================================

    if (!accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > maximumGpsAccuracy ||
        !_validCoordinate(position)) {
      return const GuidanceResult(
        status: GuidanceStatus.inaccurateGps,
      );
    }

    // ========================================
    // VALIDATE GPS FRESHNESS
    // ========================================

    final age = DateTime.now()
        .difference(timestamp)
        .abs();

    if (age > maximumGpsAge) {
      return const GuidanceResult(
        status: GuidanceStatus.staleGps,
      );
    }

    final previousTimestamp = _lastTimestamp;

    if (previousTimestamp != null &&
        timestamp.isBefore(previousTimestamp)) {
      return const GuidanceResult(
        status: GuidanceStatus.staleGps,
      );
    }

    final totalGeometryDistance =
        _cumulativeDistances.last;

    if (!totalGeometryDistance.isFinite ||
        totalGeometryDistance <= 0) {
      return const GuidanceResult(
        status: GuidanceStatus.unavailable,
      );
    }

    // ========================================
    // MATCH GPS POSITION TO ROUTE
    // ========================================

    final projections = <_RouteProjection>[];

    for (int i = 0;
        i < route.points.length - 1;
        i++) {
      final projection = _projectToSegment(
        position: position,
        start: route.points[i],
        end: route.points[i + 1],
        segmentIndex: i,
      );

      if (projection != null) {
        projections.add(projection);
      }
    }

    if (projections.isEmpty) {
      return const GuidanceResult(
        status: GuidanceStatus.unavailable,
      );
    }

    projections.sort(
      (a, b) => a.distanceFromRoute.compareTo(
        b.distanceFromRoute,
      ),
    );

    final nearest = projections.first;

    final allowedDeviation = math.min(
      maximumRouteDeviation,
      math.max(20.0, accuracy + 15.0),
    );

    // ========================================
    // OFF-ROUTE DETECTION
    // ========================================

    if (nearest.distanceFromRoute >
        allowedDeviation) {
      return GuidanceResult(
        status: GuidanceStatus.offRoute,
        distanceFromRouteMeters:
            nearest.distanceFromRoute,
      );
    }

    // ========================================
    // FILTER UNREASONABLE PROGRESS JUMPS
    // ========================================

    final previousProgress = _lastProgressMeters;

    double minimumProgress = 0;
    double maximumProgress = totalGeometryDistance;

    if (previousProgress != null &&
        previousTimestamp != null) {
      final elapsedSeconds = timestamp
              .difference(previousTimestamp)
              .inMilliseconds /
          1000.0;

      minimumProgress = math.max(
        0.0,
        previousProgress - accuracy - 20.0,
      );

      // Conservative movement allowance.
      // Prevents large jumps between overlapping
      // or nearby portions of a route.

      maximumProgress = math.min(
        totalGeometryDistance,
        previousProgress +
            math.max(30.0, elapsedSeconds * 35.0) +
            accuracy * 2,
      );
    } else {
      // A newly calculated route should start
      // reasonably close to the routing origin.

      maximumProgress = math.min(
        totalGeometryDistance,
        150.0 + accuracy,
      );
    }

    final candidates = projections.where((item) {
      return item.distanceFromRoute <=
              allowedDeviation &&
          item.progressMeters >= minimumProgress &&
          item.progressMeters <= maximumProgress;
    }).toList();

    if (candidates.isEmpty) {
      return const GuidanceResult(
        status: GuidanceStatus.uncertainPosition,
      );
    }

    final best = candidates.first;

    // ========================================
    // AMBIGUOUS ROUTE MATCH DETECTION
    // ========================================

    final ambiguityDistance = math.max(
      10.0,
      accuracy,
    );

    final ambiguous = candidates.any((item) {
      final similarDistance =
          (item.distanceFromRoute -
                      best.distanceFromRoute)
                  .abs() <=
              ambiguityDistance;

      final separatedProgress =
          (item.progressMeters -
                      best.progressMeters)
                  .abs() >
              math.max(40.0, accuracy * 2);

      return similarDistance && separatedProgress;
    });

    if (ambiguous) {
      return const GuidanceResult(
        status: GuidanceStatus.uncertainPosition,
      );
    }

    // ========================================
    // CALCULATE CURRENT ROUTE PROGRESS
    // ========================================

    final progress = best.progressMeters
        .clamp(0.0, totalGeometryDistance)
        .toDouble();

    _lastProgressMeters = progress;
    _lastTimestamp = timestamp;

    // ========================================
    // FIND CURRENT NAVIGATION STEP
    // ========================================

    int currentIndex = route.steps.length - 1;

    for (int i = 0; i < route.steps.length; i++) {
      final step = route.steps[i];

      if (step.startIndex < 0 ||
          step.endIndex >= route.points.length ||
          step.startIndex > step.endIndex) {
        return const GuidanceResult(
          status: GuidanceStatus.unavailable,
        );
      }

      final stepEnd =
          _cumulativeDistances[step.endIndex];

      if (progress < stepEnd ||
          i == route.steps.length - 1) {
        currentIndex = i;
        break;
      }
    }

    final currentStep = route.steps[currentIndex];

    final nextStep =
        currentIndex + 1 < route.steps.length
            ? route.steps[currentIndex + 1]
            : null;

    // ========================================
    // CALCULATE REMAINING STEP DISTANCE
    // ========================================

    final stepStart =
        _cumulativeDistances[currentStep.startIndex];

    final stepEnd =
        _cumulativeDistances[currentStep.endIndex];

    final stepLength = stepEnd - stepStart;

    final remainingFraction = stepLength > 0
        ? ((stepEnd - progress) / stepLength)
            .clamp(0.0, 1.0)
            .toDouble()
        : 0.0;

    final remainingStepDistance =
        currentStep.distanceMeters *
            remainingFraction;

    final remainingStepDuration =
        currentStep.durationSeconds *
            remainingFraction;

    // ========================================
    // CALCULATE TOTAL REMAINING ESTIMATES
    // ========================================

    double remainingDistance =
        remainingStepDistance;

    double remainingDuration =
        remainingStepDuration;

    for (int i = currentIndex + 1;
        i < route.steps.length;
        i++) {
      remainingDistance +=
          route.steps[i].distanceMeters;

      remainingDuration +=
          route.steps[i].durationSeconds;
    }

    return GuidanceResult(
      status: GuidanceStatus.active,
      stepIndex: currentIndex,
      currentStep: currentStep,
      nextStep: nextStep,
      distanceToNextManeuverMeters:
          remainingStepDistance,
      remainingDistanceMeters:
          remainingDistance,
      remainingDurationSeconds:
          remainingDuration,
      distanceFromRouteMeters:
          best.distanceFromRoute,
    );
  }

  // ==========================================
  // PROJECT GPS POSITION ONTO A ROUTE SEGMENT
  // ==========================================

  _RouteProjection? _projectToSegment({
    required LatLng position,
    required LatLng start,
    required LatLng end,
    required int segmentIndex,
  }) {
    final referenceLatitude =
        position.latitude * math.pi / 180;

    final longitudeScale =
        math.cos(referenceLatitude);

    double x(LatLng point) {
      return (point.longitude -
                  position.longitude) *
          math.pi /
          180 *
          _earthRadius *
          longitudeScale;
    }

    double y(LatLng point) {
      return (point.latitude -
                  position.latitude) *
          math.pi /
          180 *
          _earthRadius;
    }

    final ax = x(start);
    final ay = y(start);

    final bx = x(end);
    final by = y(end);

    final dx = bx - ax;
    final dy = by - ay;

    final lengthSquared =
        dx * dx + dy * dy;

    if (!lengthSquared.isFinite ||
        lengthSquared <= 0) {
      return null;
    }

    final fraction =
        (-(ax * dx + ay * dy) / lengthSquared)
            .clamp(0.0, 1.0)
            .toDouble();

    final projectedX = ax + fraction * dx;
    final projectedY = ay + fraction * dy;

    final distanceFromRoute = math.sqrt(
      projectedX * projectedX +
          projectedY * projectedY,
    );

    final segmentStart =
        _cumulativeDistances[segmentIndex];

    final segmentEnd =
        _cumulativeDistances[segmentIndex + 1];

    final progressMeters =
        segmentStart +
            fraction *
                (segmentEnd - segmentStart);

    return _RouteProjection(
      segmentIndex: segmentIndex,
      fraction: fraction,
      distanceFromRoute: distanceFromRoute,
      progressMeters: progressMeters,
    );
  }

  // ==========================================
  // COORDINATE VALIDATION
  // ==========================================

  bool _validCoordinate(LatLng point) {
    return point.latitude.isFinite &&
        point.longitude.isFinite &&
        point.latitude >= -90 &&
        point.latitude <= 90 &&
        point.longitude >= -180 &&
        point.longitude <= 180;
  }
}
