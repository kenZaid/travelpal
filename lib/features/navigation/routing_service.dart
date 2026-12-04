
import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

// ============================================
// TURN-BY-TURN ROUTE STEP
// ============================================

class RouteStep {
  final String instruction;
  final double distanceMeters;
  final double durationSeconds;
  final int type;
  final int startIndex;
  final int endIndex;

  const RouteStep({
    required this.instruction,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.type,
    required this.startIndex,
    required this.endIndex,
  });

  String get formattedDistance {
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m';
    }

    return '${(distanceMeters / 1000).toStringAsFixed(2)} km';
  }

  String get formattedDuration {
    final minutes = (durationSeconds / 60).ceil();

    if (minutes < 60) {
      return '$minutes min';
    }

    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;

    return '$hours hr $remainingMinutes min';
  }

  bool get isArrival => type == 10;

  bool get isDeparture => type == 11;
}

// ============================================
// ROAD ROUTE MODEL
// ============================================

class RoadRoute {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;

  final List<RouteStep> steps;

  const RoadRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    this.steps = const [],
  });

  bool get hasInstructions => steps.isNotEmpty;

  String get formattedDistance {
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m';
    }

    return '${(distanceMeters / 1000).toStringAsFixed(2)} km';
  }

  String get formattedDuration {
    final minutes = (durationSeconds / 60).ceil();

    if (minutes < 60) {
      return '$minutes min';
    }

    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;

    return '$hours hr $remainingMinutes min';
  }
}

// ============================================
// ROUTING SERVICE
// ============================================

class RoutingService {
  static const String _baseUrl =
      'https://router.project-osrm.org';

  static const String _backendUrl =
      'https://travelpal-routing.diazcharleskenneth-bsit.workers.dev';

  static const Duration _timeout =
      Duration(seconds: 20);

  static const Duration _backendTimeout =
      Duration(seconds: 35);

  // ============================================
  // EXISTING GENERAL DRIVING ROUTE
  // ============================================

  static Future<RoadRoute> getRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final coordinates =
        '${origin.longitude},${origin.latitude};'
        '${destination.longitude},${destination.latitude}';

    final uri = Uri.parse(
      '$_baseUrl/route/v1/driving/$coordinates',
    ).replace(queryParameters: {
      'overview': 'full',
      'geometries': 'geojson',
      'steps': 'false',
      'alternatives': 'false',
    });

    try {
      final response =
          await http.get(uri).timeout(_timeout);

      if (response.statusCode != 200) {
        throw RoutingException(
          'Routing service returned HTTP ${response.statusCode}.',
        );
      }

      final data =
          jsonDecode(response.body) as Map<String, dynamic>;

      if (data['code'] != 'Ok') {
        throw const RoutingException(
          'No road route could be calculated.',
        );
      }

      final routes = data['routes'] as List<dynamic>?;

      if (routes == null || routes.isEmpty) {
        throw const RoutingException(
          'No available route was found.',
        );
      }

      final route =
          routes.first as Map<String, dynamic>;

      final geometry =
          route['geometry'] as Map<String, dynamic>;

      final rawCoordinates =
          geometry['coordinates'] as List<dynamic>;

      final points = rawCoordinates.map((coordinate) {
        final values = coordinate as List<dynamic>;

        return LatLng(
          (values[1] as num).toDouble(),
          (values[0] as num).toDouble(),
        );
      }).toList();

      if (points.length < 2) {
        throw const RoutingException(
          'The returned route is incomplete.',
        );
      }

      final distance =
          (route['distance'] as num).toDouble();

      final duration =
          (route['duration'] as num).toDouble();

      if (!distance.isFinite ||
          !duration.isFinite ||
          distance < 0 ||
          duration < 0) {
        throw const RoutingException(
          'Invalid route distance or duration.',
        );
      }

      return RoadRoute(
        points: List<LatLng>.unmodifiable(points),
        distanceMeters: distance,
        durationSeconds: duration,
      );
    } on TimeoutException {
      throw const RoutingException(
        'Routing request timed out. Please try again.',
      );
    } on RoutingException {
      rethrow;
    } catch (_) {
      throw const RoutingException(
        'Unable to retrieve the road route. '
        'Please check your internet connection.',
      );
    }
  }

  // ============================================
  // WALKING NAVIGATION
  // ============================================

  static Future<RoadRoute> getWalkingRoute({
    required LatLng origin,
    required LatLng destination,
  }) {
    return _getAuthenticatedRoute(
      origin: origin,
      destination: destination,
      mode: 'walking',
      expectedProfile: 'foot-walking',
    );
  }

  // ============================================
  // MOTORCYCLE NAVIGATION ESTIMATE
  // ============================================

  // Uses the driving-car profile with highway and
  // tollway avoidance requested by the backend.
  //
  // This is not a dedicated motorcycle routing
  // profile. Local motorcycle access restrictions
  // are not independently verified.

  static Future<RoadRoute> getMotorcycleRoute({
    required LatLng origin,
    required LatLng destination,
  }) {
    return _getAuthenticatedRoute(
      origin: origin,
      destination: destination,
      mode: 'motorcycle',
      expectedProfile: 'driving-car',
    );
  }

  // ============================================
  // SHARED AUTHENTICATED ROUTING SERVICE
  // ============================================

  static Future<RoadRoute> _getAuthenticatedRoute({
    required LatLng origin,
    required LatLng destination,
    required String mode,
    required String expectedProfile,
  }) async {
    final isMotorcycle = mode == 'motorcycle';

    final serviceName =
        isMotorcycle ? 'Motorcycle' : 'Walking';

    final routeName =
        isMotorcycle ? 'motorcycle' : 'walking';

    if (!_isValidCoordinate(origin) ||
        !_isValidCoordinate(destination)) {
      throw const RoutingException(
        'Invalid origin or destination coordinates.',
      );
    }

    if (origin.latitude == destination.latitude &&
        origin.longitude == destination.longitude) {
      throw const RoutingException(
        'Origin and destination must be different.',
      );
    }

    try {
      // ========================================
      // FIREBASE AUTHENTICATION
      // ========================================

      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        throw RoutingException(
          'Please sign in to use $routeName navigation.',
        );
      }

      final token =
          await user.getIdToken().timeout(_timeout);

      if (token == null || token.isEmpty) {
        throw const RoutingException(
          'Unable to authenticate your account.',
        );
      }

      // ========================================
      // PROTECTED CLOUDFLARE REQUEST
      // ========================================

      final response = await http.post(
        Uri.parse('$_backendUrl/route/$mode'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'origin': {
            'latitude': origin.latitude,
            'longitude': origin.longitude,
          },
          'destination': {
            'latitude': destination.latitude,
            'longitude': destination.longitude,
          },
        }),
      ).timeout(_backendTimeout);

      // ========================================
      // HTTP ERROR HANDLING
      // ========================================

      if (response.statusCode == 401) {
        throw const RoutingException(
          'Authentication failed. Please sign in again.',
        );
      }

      if (response.statusCode == 400) {
        throw RoutingException(
          'Invalid $routeName route request.',
        );
      }

      if (response.statusCode == 429) {
        throw RoutingException(
          _getRateLimitMessage(response),
        );
      }

      if (response.statusCode == 503) {
        throw RoutingException(
          '$serviceName navigation is temporarily unavailable.',
        );
      }

      if (response.statusCode == 502) {
        // Expose only the numeric provider status.
        // Never expose credentials or raw responses.

        int? providerStatus;

        try {
          final error = jsonDecode(response.body);

          if (error is Map &&
              error['providerStatus'] is int) {
            providerStatus =
                error['providerStatus'] as int;
          }
        } catch (_) {}

        throw RoutingException(
          '$serviceName service returned HTTP 502'
          '${providerStatus == null ? '' : ' (provider HTTP $providerStatus)'}. '
          'Please try again later.',
        );
      }

      if (response.statusCode != 200) {
        throw RoutingException(
          '$serviceName service returned HTTP ${response.statusCode}.',
        );
      }

      // ========================================
      // VALIDATE RESPONSE
      // ========================================

      final data =
          jsonDecode(response.body) as Map<String, dynamic>;

      if (data['success'] != true ||
          data['provider'] != 'openrouteservice' ||
          data['mode'] != mode ||
          data['profile'] != expectedProfile) {
        throw RoutingException(
          'Invalid $routeName route response.',
        );
      }

      // ========================================
      // MOTORCYCLE CONFIGURATION VALIDATION
      // ========================================

      if (isMotorcycle) {
        final avoidFeatures =
            data['requestedAvoidFeatures'];

        if (avoidFeatures is! List ||
            !avoidFeatures.contains('highways') ||
            !avoidFeatures.contains('tollways') ||
            data['motorcycleSpecific'] != false) {
          throw const RoutingException(
            'Invalid motorcycle routing configuration.',
          );
        }
      }

      // ========================================
      // VALIDATE ROUTE GEOMETRY
      // ========================================

      final geometry =
          data['geometry'] as Map<String, dynamic>;

      if (geometry['type'] != 'LineString') {
        throw RoutingException(
          'Invalid $routeName route geometry.',
        );
      }

      final rawCoordinates =
          geometry['coordinates'] as List<dynamic>;

      final points = <LatLng>[];

      for (final coordinate in rawCoordinates) {
        if (coordinate is! List ||
            coordinate.length < 2 ||
            coordinate[0] is! num ||
            coordinate[1] is! num) {
          throw RoutingException(
            'Invalid $routeName route coordinates.',
          );
        }

        final point = LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        );

        if (!_isValidCoordinate(point)) {
          throw RoutingException(
            'Invalid $routeName route coordinates.',
          );
        }

        points.add(point);
      }

      if (points.length < 2) {
        throw RoutingException(
          'The returned $routeName route is incomplete.',
        );
      }

      // ========================================
      // VALIDATE DISTANCE AND DURATION
      // ========================================

      final distance =
          (data['distanceMeters'] as num).toDouble();

      final duration =
          (data['durationSeconds'] as num).toDouble();

      if (!distance.isFinite ||
          !duration.isFinite ||
          distance < 0 ||
          duration < 0) {
        throw RoutingException(
          'Invalid $routeName distance or duration.',
        );
      }

      // ========================================
      // PARSE TURN-BY-TURN INSTRUCTIONS
      // ========================================

      final steps = _parseRouteSteps(
        data: data,
        pointCount: points.length,
      );

      return RoadRoute(
        points: List<LatLng>.unmodifiable(points),
        distanceMeters: distance,
        durationSeconds: duration,
        steps: steps,
      );
    } on TimeoutException {
      throw RoutingException(
        '$serviceName route request timed out. Please try again.',
      );
    } on FirebaseAuthException {
      throw const RoutingException(
        'Unable to verify your account. Please sign in again.',
      );
    } on RoutingException {
      rethrow;
    } catch (_) {
      throw RoutingException(
        'Unable to retrieve the $routeName route. '
        'Please check your internet connection.',
      );
    }
  }

  // ============================================
  // TURN-BY-TURN INSTRUCTION VALIDATION
  // ============================================
  //
  // Instructions are optional.
  //
  // If the backend does not provide instructions,
  // or if any instruction is invalid, return an
  // empty list without breaking the route preview.

  static List<RouteStep> _parseRouteSteps({
    required Map<String, dynamic> data,
    required int pointCount,
  }) {
    if (data['instructionsAvailable'] != true ||
        pointCount < 2) {
      return const [];
    }

    final rawSteps = data['steps'];

    if (rawSteps is! List || rawSteps.isEmpty) {
      return const [];
    }

    final steps = <RouteStep>[];

    int? previousEndIndex;

    for (final rawStep in rawSteps) {
      if (rawStep is! Map) {
        return const [];
      }

      final instruction = rawStep['instruction'];
      final rawDistance = rawStep['distanceMeters'];
      final rawDuration = rawStep['durationSeconds'];
      final type = rawStep['type'];
      final startIndex = rawStep['startIndex'];
      final endIndex = rawStep['endIndex'];

      // Validate instruction text.

      if (instruction is! String ||
          instruction.trim().isEmpty) {
        return const [];
      }

      // Validate distance and duration types.

      if (rawDistance is! num ||
          rawDuration is! num) {
        return const [];
      }

      final distance = rawDistance.toDouble();
      final duration = rawDuration.toDouble();

      if (!distance.isFinite ||
          !duration.isFinite ||
          distance < 0 ||
          duration < 0) {
        return const [];
      }

      // Validate maneuver type.

      if (type is! int || type < 0) {
        return const [];
      }

      // Validate geometry waypoint indexes.

      if (startIndex is! int ||
          endIndex is! int ||
          startIndex < 0 ||
          endIndex < 0 ||
          startIndex >= pointCount ||
          endIndex >= pointCount ||
          startIndex > endIndex) {
        return const [];
      }

      // First instruction must start at the
      // beginning of the route geometry.

      if (steps.isEmpty && startIndex != 0) {
        return const [];
      }

      // Every instruction must connect to the
      // previous instruction's endpoint.

      if (previousEndIndex != null &&
          startIndex != previousEndIndex) {
        return const [];
      }

      steps.add(
        RouteStep(
          instruction: instruction.trim(),
          distanceMeters: distance,
          durationSeconds: duration,
          type: type,
          startIndex: startIndex,
          endIndex: endIndex,
        ),
      );

      previousEndIndex = endIndex;
    }

    // Instructions must cover the entire route.

    if (steps.isEmpty ||
        steps.last.endIndex != pointCount - 1) {
      return const [];
    }

    return List<RouteStep>.unmodifiable(steps);
  }

  // ============================================
  // COORDINATE VALIDATION
  // ============================================

  static bool _isValidCoordinate(LatLng point) {
    return point.latitude.isFinite &&
        point.longitude.isFinite &&
        point.latitude >= -90 &&
        point.latitude <= 90 &&
        point.longitude >= -180 &&
        point.longitude <= 180;
  }

  // ============================================
  // RATE LIMIT MESSAGE
  // ============================================

  static String _getRateLimitMessage(
    http.Response response,
  ) {
    final retryAfter = int.tryParse(
      response.headers['retry-after'] ?? '',
    );

    if (retryAfter == null || retryAfter <= 0) {
      return 'Routing request limit reached. '
          'Please try again later.';
    }

    if (retryAfter < 60) {
      return 'Routing request limit reached. '
          'Please try again in $retryAfter seconds.';
    }

    if (retryAfter < 3600) {
      final minutes = (retryAfter / 60).ceil();

      return 'Routing request limit reached. '
          'Please try again in $minutes minute(s).';
    }

    final hours = (retryAfter / 3600).ceil();

    return 'Routing request limit reached. '
        'Please try again in $hours hour(s).';
  }
}

// ============================================
// ROUTING EXCEPTION
// ============================================

class RoutingException implements Exception {
  final String message;

  const RoutingException(this.message);

  @override
  String toString() => message;
}
