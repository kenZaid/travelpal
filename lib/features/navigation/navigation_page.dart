import 'dart:async';

import 'package:flutter/material.dart' hide NavigationMode;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:latlong2/latlong.dart';

import '../../core/theme/app_colors.dart';
import '../../models/place.dart';
import 'routing_service.dart';
import 'navigation_guidance.dart';
import 'navigation_mode.dart' as trip;

class NavigationPage extends StatefulWidget {
  final Place destination;
  final trip.NavigationMode? mode;

  const NavigationPage({super.key, required this.destination, this.mode});

  @override
  State<NavigationPage> createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  final MapController _controller = MapController();

  final NavigationGuidance _guidanceEngine = NavigationGuidance();

  GuidanceResult? _guidance;

  StreamSubscription<geo.Position>? _subscription;
  geo.Position? _position;

  Timer? _gpsTimer;

  bool _refreshingGps = false;
  int _gpsGeneration = 0;

  static const _gpsSettings = geo.LocationSettings(
    accuracy: geo.LocationAccuracy.high,
    distanceFilter: 0,
  );

  bool _loading = true;
  bool _ready = false;

  String? _error;

  RoadRoute? _roadRoute;
  String? _routeError;

  bool _routing = false;
  bool _requestInFlight = false;
  bool _recoverRoute = false;
  bool _routeConsent = false;

  int _routeGeneration = 0;

  LatLng? _lastRouteOrigin;
  DateTime? _lastRouteRequest;

  // ============================================
  // NAVIGATION MODE
  // ============================================

  bool get _walking => widget.mode == trip.NavigationMode.walking;

  bool get _motorcycle => widget.mode == trip.NavigationMode.motorcycle;

  bool get _privateCar => widget.mode == trip.NavigationMode.privateCar;

  bool get _supportsGuidance => _walking || _motorcycle;

  bool get _usesProtectedRouting => _walking || _motorcycle || _privateCar;

  String get _navigationTitle {
    if (_walking) return 'Walking Navigation';
    if (_motorcycle) return 'Motorcycle Navigation';
    if (_privateCar) return 'Private Car Navigation';
    return 'Trip Tracking';
  }

  String get _routeName {
    if (_walking) return 'walking';
    if (_motorcycle) return 'motorcycle';
    if (_privateCar) return 'driving';
    return 'road';
  }

  String get _routeLabel {
    if (_walking) return 'Walking';
    if (_motorcycle) return 'Motorcycle';
    if (_privateCar) return 'Driving';
    return 'Road';
  }

  String get _distanceLabel {
    if (_walking) return 'walking';
    return 'road';
  }

  String get _timeLabel {
    if (_walking) return 'walking';
    if (_motorcycle) return 'car-based travel';
    return 'driving';
  }

  String get _routingConsentText {
    if (_walking) {
      return 'Walking routing sends your current location '
          'and destination through TravelPal’s Cloudflare '
          'backend to HeiGIT/openrouteservice.';
    }

    if (_motorcycle) {
      return 'Motorcycle routing sends your current location '
          'and destination through TravelPal’s Cloudflare '
          'backend to HeiGIT/openrouteservice. '
          'It uses a car-based road estimate with highway '
          'and tollway avoidance requested.';
    }

    return 'Road routing sends your current location '
        'and destination to the external OSRM server.';
  }

  String get _routingDisclaimer {
    if (_walking) {
      return 'Pedestrian route estimate from HeiGIT. '
          'Access and expressway avoidance are not '
          'independently verified. Follow signs and '
          'local restrictions.';
    }

    if (_motorcycle) {
      return 'Car-based road estimate from HeiGIT. '
          'Highway and tollway avoidance are requested, '
          'but expressway avoidance and motorcycle access '
          'are not independently verified. '
          'Follow road signs and local restrictions. '
          'Do not operate your phone while riding.';
    }

    if (_privateCar) {
      return 'Driving route estimate from OSRM. '
          'Not a live traffic estimate. Follow road signs '
          'and local restrictions. '
          'Do not operate your phone while driving.';
    }

    return 'General driving route from last route '
        'calculation; not a verified commute route '
        'or live traffic estimate.';
  }

  // ============================================
  // GPS VALIDATION
  // ============================================

  bool get _freshGps =>
      _position != null &&
      DateTime.now().difference(_position!.timestamp).abs() <=
          const Duration(seconds: 30);

  bool get _accurateGps =>
      _position != null &&
      _position!.accuracy.isFinite &&
      _position!.accuracy > 0 &&
      _position!.accuracy <= 50;

  bool get _validRoutingGps => _freshGps && _accurateGps;

  // ============================================
  // TURN-BY-TURN GUIDANCE
  // ============================================

  void _resetGuidance() {
    _guidanceEngine.reset();
    _guidance = null;
  }

  void _updateGuidance() {
    final route = _roadRoute;
    final position = _position;
    final current = _current;

    if (!_supportsGuidance ||
        !_routeConsent ||
        route == null ||
        position == null ||
        current == null ||
        _near ||
        _error != null) {
      _resetGuidance();
      return;
    }

    _guidance = _guidanceEngine.update(
      route: route,
      position: current,
      accuracy: position.accuracy,
      timestamp: position.timestamp,
    );
  }

  bool get _activeGuidance =>
      _supportsGuidance &&
      _validRoutingGps &&
      !_near &&
      _error == null &&
      _roadRoute != null &&
      _guidance?.isActive == true;

  bool get _hasGuidedRoute =>
      _supportsGuidance && _roadRoute?.hasInstructions == true;

  // ============================================
  // ROUTE RELEVANCE
  // ============================================

  bool _originRelevant(LatLng origin) {
    final current = _current;

    return current != null &&
        geo.Geolocator.distanceBetween(
              origin.latitude,
              origin.longitude,
              current.latitude,
              current.longitude,
            ) <
            150;
  }

  void _invalidateOutdatedRoute() {
    if (!_usesProtectedRouting) return;

    if (_roadRoute == null && !_routing) return;

    final origin = _lastRouteOrigin;

    if (_error == null && _validRoutingGps && origin != null) {
      // Guided routes remain available while the
      // user progresses along their geometry.
      //
      // Do not invalidate a valid guided route
      // merely because the user has moved 150 m
      // away from the original routing location.

      if (_hasGuidedRoute) {
        _updateGuidance();

        // An uncertain match pauses instructions.
        // A possible deviation is handled through
        // the controlled rerouting process.
        return;
      }

      // Preserve the original movement safeguard
      // for routes without navigation instructions.

      if (_originRelevant(origin)) {
        return;
      }
    }

    ++_routeGeneration;

    _roadRoute = null;
    _routing = false;
    _routeError = null;
    _lastRouteOrigin = null;
    _recoverRoute = true;

    _resetGuidance();
  }

  // ============================================
  // CONTROLLED ROUTE RECOVERY
  // ============================================

  void _tryRouteRecovery() {
    if (!_usesProtectedRouting ||
        !_routeConsent ||
        !_validRoutingGps ||
        _near ||
        _error != null) {
      return;
    }

    if (_recoverRoute) {
      unawaited(_requestRoute());
      return;
    }

    if (_hasGuidedRoute && _guidance?.status == GuidanceStatus.offRoute) {
      unawaited(_requestRoute());
    }
  }

  // ============================================
  // GPS REFRESH
  // ============================================

  Future<void> _refreshGps() async {
    if (!mounted || _loading || _refreshingGps || _error != null) {
      return;
    }

    final generation = _gpsGeneration;

    setState(() => _refreshingGps = true);

    try {
      final fix = await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
          distanceFilter: 0,
          timeLimit: Duration(seconds: 15),
        ),
      );

      if (!mounted || generation != _gpsGeneration) {
        return;
      }

      // Never replace a newer stream reading
      // with an older reading.

      if (_position == null || fix.timestamp.isAfter(_position!.timestamp)) {
        _update(fix, allowRouting: false);

        if (_usesProtectedRouting &&
            _routeConsent &&
            _lastRouteRequest == null &&
            !_near) {
          _recoverRoute = true;
        }

        _tryRouteRecovery();
      }
    } catch (_) {
      // Preserve the original GPS timestamp.
      // Stale fixes cannot confirm arrival.
    } finally {
      if (mounted && generation == _gpsGeneration) {
        setState(() => _refreshingGps = false);
      }
    }
  }

  void _startGpsTimer() {
    _gpsTimer?.cancel();

    _gpsTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _loading || _error != null) {
        return;
      }

      setState(() {
        if (_near) {
          _clearRouteOnArrival();
        } else {
          _invalidateOutdatedRoute();
        }
      });

      _tryRouteRecovery();

      final fix = _position;

      if (fix != null &&
          DateTime.now().difference(fix.timestamp).abs() >=
              const Duration(seconds: 20)) {
        unawaited(_refreshGps());
      }
    });
  }

  // ============================================
  // ARRIVAL ROUTE SUPPRESSION
  // ============================================

  void _clearRouteOnArrival() {
    ++_routeGeneration;

    _roadRoute = null;
    _routeError = null;
    _routing = false;
    _lastRouteOrigin = null;
    _recoverRoute = false;

    _resetGuidance();
  }

  // ============================================
  // REQUEST ROUTE
  // ============================================

  Future<void> _requestRoute({bool manual = false}) async {
    final origin = _current;

    if (!mounted ||
        _near ||
        !_routeConsent ||
        origin == null ||
        _routing ||
        _requestInFlight ||
        _error != null) {
      return;
    }

    if (_usesProtectedRouting && !_validRoutingGps) {
      return;
    }

    final now = DateTime.now();

    // Manual request cooldown.

    if (manual &&
        _lastRouteRequest != null &&
        now.difference(_lastRouteRequest!) < const Duration(seconds: 5)) {
      return;
    }

    // Automatic request cooldown.
    // GPS movement alone must not generate
    // unnecessary requests for guided routes.

    if (!manual) {
      if (_hasGuidedRoute &&
          !_recoverRoute &&
          _guidance?.status != GuidanceStatus.offRoute) {
        return;
      }

      if (_lastRouteRequest != null) {
        if (now.difference(_lastRouteRequest!) < const Duration(seconds: 60)) {
          return;
        }

        final previous = _lastRouteOrigin;

        final needsRecovery =
            _recoverRoute || _guidance?.status == GuidanceStatus.offRoute;

        if (!needsRecovery &&
            previous != null &&
            geo.Geolocator.distanceBetween(
                  previous.latitude,
                  previous.longitude,
                  origin.latitude,
                  origin.longitude,
                ) <
                150) {
          return;
        }
      }
    }

    final generation = ++_routeGeneration;
    final initial = _roadRoute == null;

    setState(() {
      _routing = true;
      _requestInFlight = true;
      _recoverRoute = false;

      if (_usesProtectedRouting) {
        _roadRoute = null;
      }

      _resetGuidance();

      _routeError = null;
      _lastRouteRequest = now;
      _lastRouteOrigin = origin;
    });

    try {
      final RoadRoute route;

      // ========================================
      // MODE-SPECIFIC ROUTING
      // ========================================

      if (_walking) {
        route = await RoutingService.getWalkingRoute(
          origin: origin,
          destination: _target,
        );
      } else if (_motorcycle) {
        route = await RoutingService.getMotorcycleRoute(
          origin: origin,
          destination: _target,
        );
      } else {
        route = await RoutingService.getRoute(
          origin: origin,
          destination: _target,
        );
      }

      // Ignore obsolete responses.

      if (!mounted || generation != _routeGeneration) {
        return;
      }

      // Never display a route after arrival.

      if (_near) {
        setState(_clearRouteOnArrival);
        return;
      }

      // The original movement safeguard still
      // applies to newly received route responses.

      if (_usesProtectedRouting &&
          (!_validRoutingGps || _error != null || !_originRelevant(origin))) {
        setState(_invalidateOutdatedRoute);
        return;
      }

      // ========================================
      // ROUTE DISTANCE SANITY CHECK
      // ========================================

      final directMeters = geo.Geolocator.distanceBetween(
        origin.latitude,
        origin.longitude,
        _target.latitude,
        _target.longitude,
      );

      final maxReasonableMeters = directMeters * 10 + 1000;

      if (_usesProtectedRouting && route.distanceMeters > maxReasonableMeters) {
        setState(() {
          _roadRoute = null;
          _routing = false;

          _resetGuidance();

          _routeError =
              '$_routeLabel route appears unusually long. '
              'Retry when safe; do not rely on this estimate.';
        });

        return;
      }

      // ========================================
      // INITIALIZE NAVIGATION GUIDANCE
      // ========================================

      setState(() {
        _roadRoute = route;
        _routing = false;

        _resetGuidance();
        _updateGuidance();
      });

      if (initial) {
        _showTrip();
      }
    } catch (error) {
      if (!mounted || generation != _routeGeneration) {
        return;
      }

      if (_usesProtectedRouting &&
          (!_validRoutingGps || _error != null || !_originRelevant(origin))) {
        setState(_invalidateOutdatedRoute);
        return;
      }

      setState(() {
        _roadRoute = null;
        _routing = false;
        _routeError = error.toString();

        _resetGuidance();
      });
    } finally {
      if (mounted) {
        setState(() => _requestInFlight = false);
        _tryRouteRecovery();
      }
    }
  }

  // ============================================
  // LOCATION AND ARRIVAL VALIDATION
  // ============================================

  LatLng get _target =>
      LatLng(widget.destination.latitude, widget.destination.longitude);

  LatLng? get _current => _position == null
      ? null
      : LatLng(_position!.latitude, _position!.longitude);

  double? get _distance => _position == null
      ? null
      : geo.Geolocator.distanceBetween(
          _position!.latitude,
          _position!.longitude,
          _target.latitude,
          _target.longitude,
        );

  // Provider arrival instructions must never
  // independently confirm trip completion.

  bool get _near =>
      _error == null &&
      _distance != null &&
      _position!.accuracy > 0 &&
      _distance! + _position!.accuracy <= 50 &&
      _freshGps;

  // ============================================
  // INITIALIZATION
  // ============================================

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (_refreshingGps) return;

    _gpsTimer?.cancel();

    final generation = ++_gpsGeneration;

    ++_routeGeneration;

    setState(() {
      _loading = true;
      _error = null;
      _position = null;
      _roadRoute = null;
      _routing = false;
      _routeError = null;
      _lastRouteRequest = null;
      _lastRouteOrigin = null;
      _recoverRoute = false;

      _resetGuidance();
    });

    try {
      await _subscription?.cancel();

      if (!await geo.Geolocator.isLocationServiceEnabled()) {
        throw StateError('Please enable location services.');
      }

      var permission = await geo.Geolocator.checkPermission();

      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
      }

      if (permission == geo.LocationPermission.denied ||
          permission == geo.LocationPermission.deniedForever) {
        throw StateError(
          'Please allow location access '
          'in your device or browser.',
        );
      }

      if (!mounted || generation != _gpsGeneration) {
        return;
      }

      final first = await geo.Geolocator.getCurrentPosition(
        locationSettings: _gpsSettings,
      ).timeout(const Duration(seconds: 25));

      if (!mounted || generation != _gpsGeneration) {
        return;
      }

      _update(first);

      _subscription =
          geo.Geolocator.getPositionStream(locationSettings: _gpsSettings)
              .listen(
                (position) {
                  if (generation == _gpsGeneration) {
                    _update(position);
                  }
                },
                onError: (Object error) {
                  if (mounted && generation == _gpsGeneration) {
                    setState(() {
                      _error = 'Location updates interrupted. Retry.';

                      _invalidateOutdatedRoute();
                      _resetGuidance();
                    });
                  }
                },
                onDone: () {
                  if (mounted && generation == _gpsGeneration) {
                    setState(() {
                      _error = 'Location tracking stopped. Retry.';

                      _invalidateOutdatedRoute();
                      _resetGuidance();
                    });
                  }
                },
              );

      _startGpsTimer();
    } catch (error) {
      if (mounted && generation == _gpsGeneration) {
        setState(() {
          _loading = false;
          _error = 'Unable to get location. $error';

          _resetGuidance();
        });
      }
    }
  }

  // ============================================
  // LOCATION UPDATES
  // ============================================

  void _update(geo.Position position, {bool allowRouting = true}) {
    if (!mounted) return;

    if (_position != null &&
        position.timestamp.isBefore(_position!.timestamp)) {
      return;
    }

    final first = _position == null;
    final wasNear = _near;

    setState(() {
      _position = position;
      _loading = false;
      _error = null;

      if (_near) {
        _clearRouteOnArrival();
      } else {
        _invalidateOutdatedRoute();
      }
    });

    if (_near) {
      if (!wasNear && _ready) {
        _controller.move(_target, 16);
      }

      return;
    }

    if (first && _ready) {
      _showTrip();
    }

    if (wasNear && _usesProtectedRouting && _routeConsent) {
      _recoverRoute = true;
    }

    if (allowRouting && _routeConsent && (first || position.accuracy <= 50)) {
      unawaited(_requestRoute());
    }
  }

  // ============================================
  // MAP CONTROLS
  // ============================================

  void _center() {
    if (_ready && _current != null) {
      _controller.move(_current!, 16);
    }
  }

  void _showTrip() {
    final current = _current;

    if (!_ready || current == null) return;

    if ((_distance ?? 0) < 10) {
      _controller.move(_target, 16);
      return;
    }

    _controller.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([
          current,
          _target,
          ...?_roadRoute?.points,
        ]),
        padding: const EdgeInsets.fromLTRB(48, 48, 80, 48),
        maxZoom: 16,
      ),
    );
  }

  void _zoom(double change) {
    if (!_ready) return;

    final camera = _controller.camera;

    _controller.move(
      camera.center,
      (camera.zoom + change).clamp(3.0, 19.0).toDouble(),
    );
  }

  // ============================================
  // MANEUVER ICONS
  // OpenRouteService instruction types.
  // ============================================

  IconData _maneuverIcon(int type) {
    switch (type) {
      case 0:
        return Icons.turn_left;

      case 1:
        return Icons.turn_right;

      case 2:
        return Icons.turn_sharp_left;

      case 3:
        return Icons.turn_sharp_right;

      case 4:
        return Icons.turn_slight_left;

      case 5:
        return Icons.turn_slight_right;

      case 6:
        return Icons.straight;

      case 7:
      case 8:
        return Icons.roundabout_right;

      case 9:
        return Icons.u_turn_left;

      case 10:
        return Icons.flag;

      case 11:
        return Icons.navigation;

      case 12:
        return Icons.fork_left;

      case 13:
        return Icons.fork_right;

      default:
        return Icons.directions;
    }
  }

  // ============================================
  // GUIDANCE INFORMATION CARD
  // ============================================

  Widget _buildGuidanceCard(BuildContext context) {
    final result = _guidance;

    if (!_supportsGuidance || _near || !_routeConsent) {
      return const SizedBox.shrink();
    }

    if (!_validRoutingGps || _error != null) {
      return _buildGuidanceNotice(
        context,
        icon: Icons.gps_off,
        message:
            'Navigation guidance paused. '
            'Waiting for a recent, accurate GPS fix.',
      );
    }

    if (_routing) {
      return _buildGuidanceNotice(
        context,
        icon: Icons.route,
        message: 'Calculating navigation route...',
      );
    }

    if (_roadRoute == null) {
      return const SizedBox.shrink();
    }

    if (result == null || !_activeGuidance) {
      return _buildGuidanceNotice(
        context,
        icon: Icons.info_outline,
        message:
            result?.statusMessage ?? 'Navigation instructions are unavailable.',
      );
    }

    final currentStep = result.currentStep;

    if (currentStep == null) {
      return const SizedBox.shrink();
    }

    final nextStep = result.nextStep;
    final colors = Theme.of(context).colorScheme;

    final route = _roadRoute!;

    final stepNumber = (result.stepIndex ?? 0) + 1;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 10),
      color: colors.primaryContainer,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.navigation,
                  size: 18,
                  color: colors.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Turn-by-turn guidance',
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '$stepNumber/${route.steps.length}',
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontSize: 12,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _maneuverIcon(currentStep.type),
                  size: 40,
                  color: colors.onPrimaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    currentStep.isArrival
                        ? 'Approaching destination'
                        : currentStep.instruction,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            if (nextStep != null) ...[
              Text(
                'Next in '
                '${result.formattedManeuverDistance}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colors.onPrimaryContainer,
                ),
              ),

              const SizedBox(height: 6),

              Row(
                children: [
                  Icon(
                    _maneuverIcon(nextStep.type),
                    color: colors.onPrimaryContainer,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      nextStep.isArrival
                          ? 'Approach destination'
                          : nextStep.instruction,
                      style: TextStyle(color: colors.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ],

            if (currentStep.isArrival)
              const Text(
                'Trip completion still requires '
                'a valid GPS arrival confirmation.',
              ),

            const Divider(height: 26),

            Row(
              children: [
                Expanded(
                  child: _guidanceMetric(
                    context,
                    label: 'Remaining distance',
                    value: result.formattedRemainingDistance,
                    icon: Icons.route,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: _guidanceMetric(
                    context,
                    label: 'Estimated time left',
                    value: result.formattedRemainingDuration,
                    icon: Icons.schedule,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            Text(
              'Approximate GPS-based guidance. '
              'Travel time does not include live traffic.',
              style: TextStyle(fontSize: 11, color: colors.onPrimaryContainer),
            ),
          ],
        ),
      ),
    );
  }

  Widget _guidanceMetric(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
  }) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: colors.onPrimaryContainer),

        const SizedBox(height: 4),

        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: colors.onPrimaryContainer,
          ),
        ),

        Text(
          label,
          style: TextStyle(fontSize: 11, color: colors.onPrimaryContainer),
        ),
      ],
    );
  }

  // ============================================
  // GUIDANCE STATUS NOTICE
  // ============================================

  Widget _buildGuidanceNotice(
    BuildContext context, {
    required IconData icon,
    required String message,
  }) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 22),

          const SizedBox(width: 10),

          Expanded(child: Text(message, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  // ============================================
  // COMPLETE ROUTE INSTRUCTION LIST
  // ============================================

  Widget _buildRouteInstructions(BuildContext context) {
    final route = _roadRoute;

    if (!_supportsGuidance ||
        route == null ||
        !route.hasInstructions ||
        _near ||
        !_validRoutingGps ||
        _error != null) {
      return const SizedBox.shrink();
    }

    final activeIndex = _activeGuidance ? _guidance?.stepIndex : null;

    final colors = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      elevation: 0,
      child: ExpansionTile(
        leading: const Icon(Icons.list_alt),
        title: const Text('Route Instructions'),
        subtitle: Text('${route.steps.length} instructions'),
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Calculated route reference. '
              'Follow current guidance only when '
              'GPS matching is active.',
              style: TextStyle(fontSize: 12),
            ),
          ),

          for (int i = 0; i < route.steps.length; i++)
            ListTile(
              selected: activeIndex == i,
              selectedTileColor: colors.primaryContainer,
              leading: Icon(_maneuverIcon(route.steps[i].type)),
              title: Text(route.steps[i].instruction),
              subtitle: Text(
                '${route.steps[i].formattedDistance}'
                ' • '
                '${route.steps[i].formattedDuration}',
              ),
              trailing: activeIndex == i
                  ? const Icon(Icons.navigation)
                  : Text('${i + 1}'),
            ),
        ],
      ),
    );
  }

  // ============================================
  // DISPOSE
  // ============================================

  @override
  void dispose() {
    ++_gpsGeneration;
    ++_routeGeneration;

    _gpsTimer?.cancel();
    _subscription?.cancel();

    _resetGuidance();

    _controller.dispose();

    super.dispose();
  }

  // ============================================
  // NAVIGATION USER INTERFACE
  // ============================================

  @override
  Widget build(BuildContext context) {
    final current = _current;
    final distance = _distance;

    final showRoute =
        !_near &&
        current != null &&
        (!_usesProtectedRouting ||
            (_roadRoute != null && _validRoutingGps && _error == null));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primaryBlue,
        foregroundColor: Colors.white,
        title: Row(
          children: [
            Icon(
              _walking
                  ? Icons.directions_walk
                  : _motorcycle
                  ? Icons.two_wheeler
                  : _privateCar
                  ? Icons.directions_car
                  : Icons.navigation,
              color: AppColors.accentYellow,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _navigationTitle,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),

      body: Column(
        children: [
          // ====================================
          // MAP
          // ====================================

          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _controller,

                  options: MapOptions(
                    initialCenter: _target,
                    initialZoom: 16,
                    minZoom: 3,
                    maxZoom: 19,

                    onMapReady: () {
                      _ready = true;

                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          _showTrip();
                        }
                      });
                    },
                  ),

                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.travelpal.app',
                    ),

                    // =================================
                    // ROUTE POLYLINE
                    // =================================
                    if (showRoute)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _roadRoute?.points ?? [current, _target],
                            color: AppColors.primaryBlue,
                            strokeWidth: 6,
                            borderStrokeWidth: 2,
                            borderColor: Colors.white,
                          ),
                        ],
                      ),

                    // =================================
                    // LOCATION MARKERS
                    // =================================
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _target,
                          width: 44,
                          height: 44,
                          child: const Icon(
                            Icons.location_on,
                            color: AppColors.secondaryRed,
                            size: 42,
                          ),
                        ),

                        if (current != null)
                          Marker(
                            point: current,
                            width: 40,
                            height: 40,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.blue.withValues(alpha: 0.2),
                              ),
                              child: const Icon(
                                Icons.my_location,
                                color: Colors.blue,
                                size: 28,
                              ),
                            ),
                          ),
                      ],
                    ),

                    // =================================
                    // MAP ATTRIBUTION
                    // =================================
                    RichAttributionWidget(
                      attributions: [
                        const TextSourceAttribution(
                          'OpenStreetMap contributors',
                        ),

                        if ((_walking || _motorcycle) && _roadRoute != null)
                          const TextSourceAttribution(
                            'openrouteservice.org by HeiGIT',
                          ),

                        if (_privateCar && _roadRoute != null)
                          const TextSourceAttribution('OSRM'),
                      ],
                    ),
                  ],
                ),

                // ====================================
                // MAP CONTROLS
                // ====================================
                Positioned(
                  right: 12,
                  top: 12,

                  child: Column(
                    children: [
                      FloatingActionButton.small(
                        heroTag: 'trip_center',
                        backgroundColor: AppColors.accentYellow,
                        foregroundColor: AppColors.darkBlue,
                        elevation: 3,
                        tooltip: 'Current location',

                        onPressed: current == null ? null : _center,

                        child: const Icon(Icons.my_location),
                      ),

                      const SizedBox(height: 8),

                      FloatingActionButton.small(
                        heroTag: 'trip_overview',
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.primaryBlue,
                        elevation: 3,
                        tooltip: 'Show entire trip',

                        onPressed: current == null ? null : _showTrip,

                        child: const Icon(Icons.fit_screen),
                      ),

                      const SizedBox(height: 8),

                      FloatingActionButton.small(
                        heroTag: 'trip_zoom_in',
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.primaryBlue,
                        elevation: 3,
                        tooltip: 'Zoom in',

                        onPressed: () => _zoom(1),

                        child: const Icon(Icons.add),
                      ),

                      const SizedBox(height: 8),

                      FloatingActionButton.small(
                        heroTag: 'trip_zoom_out',
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.primaryBlue,
                        elevation: 3,
                        tooltip: 'Zoom out',

                        onPressed: () => _zoom(-1),

                        child: const Icon(Icons.remove),
                      ),
                    ],
                  ),
                ),

                // ====================================
                // LIVE MANEUVER BANNER
                // ====================================
                if (_activeGuidance && _guidance?.nextStep != null)
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 76,

                    child: _buildMapGuidanceBanner(context),
                  ),
              ],
            ),
          ),

          // ====================================
          // TRIP INFORMATION
          // ====================================
          SafeArea(
            top: false,

            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.48,
              ),

              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),

                child: Column(
                  mainAxisSize: MainAxisSize.min,

                  crossAxisAlignment: CrossAxisAlignment.stretch,

                  children: [
                    _buildDestinationHeader(),

                    const SizedBox(height: 8),

                    // =================================
                    // MOTORCYCLE MODE INDICATOR
                    // =================================
                    if (_motorcycle) ...[
                      Row(
                        children: [
                          const Icon(
                            Icons.two_wheeler,
                            color: Colors.blue,
                            size: 22,
                          ),

                          const SizedBox(width: 8),

                          Expanded(
                            child: Text(
                              'Motorcycle • Road estimate',

                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      const Text(
                        'Highway and tollway avoidance '
                        'requested. Motorcycle access '
                        'is not independently verified.',
                        style: TextStyle(fontSize: 12),
                      ),

                      const SizedBox(height: 8),
                    ],

                    if (_loading) const LinearProgressIndicator(),

                    // =================================
                    // GPS ERROR
                    // =================================
                    if (_error != null) ...[
                      Text(_error!),

                      TextButton(
                        onPressed: _refreshingGps || _loading ? null : _start,

                        child: const Text('Retry GPS'),
                      ),
                    ],

                    // =================================
                    // TURN-BY-TURN GUIDANCE
                    // =================================
                    _buildGuidanceCard(context),

                    // =================================
                    // LOCATION INFORMATION
                    // =================================
                    if (distance != null) ...[
                      _buildGpsInformation(distance),

                      if (_position!.accuracy >= 50 || _position!.accuracy <= 0)
                        const Text(
                          'Low location accuracy. '
                          'Arrival cannot be confirmed yet.',

                          style: TextStyle(color: Colors.deepOrange),
                        ),
                    ],

                    if (_usesProtectedRouting &&
                        current != null &&
                        !_validRoutingGps)
                      Text(
                        'Waiting for a recent, accurate '
                        'GPS fix before requesting '
                        'a $_routeName route.',
                      ),

                    if (_refreshingGps)
                      const Text('Refreshing GPS location...'),

                    if (!_freshGps && current != null && _error == null)
                      TextButton(
                        onPressed: _refreshingGps ? null : _refreshGps,

                        child: const Text('Refresh GPS'),
                      ),

                    // =================================
                    // ROUTING CONSENT
                    // =================================
                    if (!_near && !_routeConsent) ...[
                      _buildInformationPanel(
                        icon: Icons.privacy_tip_outlined,
                        title: 'Routing permission',
                        message: _routingConsentText,
                      ),

                      FilledButton(
                        onPressed: current == null || _error != null
                            ? null
                            : () {
                                setState(() {
                                  _routeConsent = true;
                                });

                                unawaited(_requestRoute(manual: true));
                              },

                        child: Text('Enable $_routeLabel Routing'),
                      ),
                    ],

                    // =================================
                    // ROUTE LOADING
                    // =================================
                    if (!_near && _routing) const LinearProgressIndicator(),

                    // =================================
                    // ROUTE ESTIMATES
                    // =================================
                    if (!_near &&
                        _roadRoute != null &&
                        (!_usesProtectedRouting || _validRoutingGps)) ...[
                      _buildRouteSummary(),

                      if (_privateCar)
                        const Text(
                          'Turn-by-turn instructions '
                          'are not yet available '
                          'for private car routing.',
                        ),

                      _buildInformationPanel(
                        icon: Icons.info_outline,
                        title: 'Route information',
                        message: _routingDisclaimer,
                      ),

                      _buildRouteInstructions(context),
                    ] else if (!_near)
                      Text(
                        _usesProtectedRouting
                            ? 'No $_routeName route available yet.'
                            : 'Direct direction only; '
                                  'not a road or commute route.',
                      ),

                    // =================================
                    // ROUTE ERROR AND RETRY
                    // =================================
                    if (!_near && _routeError != null) Text(_routeError!),

                    if (!_near &&
                        _routeConsent &&
                        !_routing &&
                        !_requestInFlight &&
                        (!_usesProtectedRouting || _validRoutingGps) &&
                        current != null &&
                        _error == null)
                      OutlinedButton(
                        onPressed: () => _requestRoute(manual: true),

                        child: Text(
                          _guidance?.status == GuidanceStatus.offRoute
                              ? 'Recalculate Route'
                              : _routeError == null
                              ? 'Refresh Route'
                              : 'Retry Route',
                        ),
                      ),

                    const SizedBox(height: 12),

                    // =================================
                    // ARRIVAL AND TRIP COMPLETION
                    // =================================
                    if (_near) ...[
                      _buildArrivalCard(),

                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.accentYellow,
                          foregroundColor: AppColors.darkBlue,
                          minimumSize: const Size(0, 50),
                        ),
                        onPressed: () {
                          // Recheck GPS arrival before
                          // completing the trip.

                          if (_near) {
                            Navigator.pop(context, true);
                          } else {
                            setState(() {});

                            unawaited(_refreshGps());
                          }
                        },

                        child: const Text('Finish Trip'),
                      ),
                    ],

                    const SizedBox(height: 8),

                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.secondaryRed,
                        side: const BorderSide(color: AppColors.secondaryRed),
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () => Navigator.pop(context, false),

                      child: const Text('Cancel Trip'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // MAP MANEUVER BANNER
  // ============================================

  // ============================================
  // TRAVELPAL DESTINATION HEADER
  // ============================================

  Widget _buildDestinationHeader() {
    final IconData modeIcon = _walking
        ? Icons.directions_walk
        : _motorcycle
        ? Icons.two_wheeler
        : _privateCar
        ? Icons.directions_car
        : Icons.navigation;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.accentYellow,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.flag_outlined,
              color: AppColors.darkBlue,
              size: 27,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'YOUR DESTINATION',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.destination.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(modeIcon, size: 17, color: AppColors.accentYellow),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _navigationTitle,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // REUSABLE METRIC TILE
  // ============================================

  Widget _buildMetricTile({
    required IconData icon,
    required String label,
    required String value,
    Color color = AppColors.primaryBlue,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // GPS INFORMATION
  // ============================================

  Widget _buildGpsInformation(double distance) {
    final accuracy = _position?.accuracy;

    final validAccuracy = accuracy != null && accuracy.isFinite && accuracy > 0;

    final accurate = _accurateGps;
    final fresh = _freshGps;

    final valid = accurate && fresh && _error == null;

    final Color statusColor = valid
        ? const Color(0xFF2E7D32)
        : const Color(0xFFB45309);

    final String status = _error != null
        ? 'GPS interrupted'
        : !fresh
        ? 'GPS update required'
        : !accurate
        ? 'Low GPS accuracy'
        : 'Recent, accurate GPS fix';

    final distanceLabel = !distance.isFinite
        ? 'Unavailable'
        : distance < 1000
        ? '${distance.round()} m'
        : '${(distance / 1000).toStringAsFixed(2)} km';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                valid ? Icons.gps_fixed : Icons.gps_off,
                color: statusColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Straight-line distance',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      distanceLabel,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryBlue,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Last GPS accuracy',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      validAccuracy ? '±${accuracy.round()} m' : 'Unavailable',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!valid) ...[
            const SizedBox(height: 10),
            const Text(
              'Last location information only. '
              'Wait for a recent, accurate fix.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  // ============================================
  // ROUTE ESTIMATES
  // ============================================

  Widget _buildRouteSummary() {
    final route = _roadRoute;

    if (route == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Calculated Route',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildMetricTile(
                  icon: Icons.route,
                  label: 'Calculated $_distanceLabel distance',
                  value: route.formattedDistance,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMetricTile(
                  icon: Icons.schedule,
                  label: 'Original estimated $_timeLabel time',
                  value: route.formattedDuration,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ============================================
  // INFORMATION AND SAFETY PANEL
  // ============================================

  Widget _buildInformationPanel({
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.lightBlue,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.primaryBlue.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.primaryBlue, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryBlue,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // GPS-VALIDATED ARRIVAL PRESENTATION
  // ============================================

  Widget _buildArrivalCard() {
    if (!_near) {
      return const SizedBox.shrink();
    }

    const arrivalColor = Color(0xFF2E7D32);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: arrivalColor.withValues(alpha: 0.30)),
      ),
      child: Column(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: arrivalColor.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_outline,
              size: 38,
              color: arrivalColor,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Destination Reached!',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: arrivalColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.destination.name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'You are within the destination arrival area. '
            'Finish your trip when ready.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapGuidanceBanner(BuildContext context) {
    final result = _guidance;
    final nextStep = result?.nextStep;

    if (!_activeGuidance || result == null || nextStep == null) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;

    return IgnorePointer(
      child: Material(
        color: AppColors.primaryBlue,
        elevation: 4,
        borderRadius: BorderRadius.circular(14),

        child: Padding(
          padding: const EdgeInsets.all(12),

          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,

            children: [
              Icon(
                _maneuverIcon(nextStep.type),
                color: AppColors.accentYellow,
                size: 42,
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,

                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Text(
                      'Next in '
                      '${result.formattedManeuverDistance}',

                      style: TextStyle(
                        color: colors.onPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      nextStep.isArrival
                          ? 'Approach destination'
                          : nextStep.instruction,

                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,

                      style: TextStyle(color: colors.onPrimary, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
