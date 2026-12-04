
import 'dart:async';
import 'package:flutter/material.dart' hide NavigationMode;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:latlong2/latlong.dart' hide Path;
import '../../models/place.dart';
import 'routing_service.dart';
import 'navigation_mode.dart' as trip;

class NavigationPage extends StatefulWidget {
  final Place destination;
  final trip.NavigationMode? mode;

  const NavigationPage({
    super.key,
    required this.destination,
    this.mode,
  });

  @override
  State<NavigationPage> createState() =>
      _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  final MapController _controller = MapController();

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
  bool _routeConsent = false;

  int _routeGeneration = 0;

  LatLng? _lastRouteOrigin;
  DateTime? _lastRouteRequest;

  // ============================================
  // NAVIGATION MODE
  // ============================================

  bool get _walking =>
      widget.mode == trip.NavigationMode.walking;

  bool get _motorcycle =>
      widget.mode == trip.NavigationMode.motorcycle;

  bool get _usesProtectedRouting =>
      _walking || _motorcycle;

  String get _navigationTitle {
    if (_walking) return 'Walking Navigation';
    if (_motorcycle) return 'Motorcycle Navigation';
    return 'Trip Tracking';
  }

  String get _routeName {
    if (_walking) return 'walking';
    if (_motorcycle) return 'motorcycle';
    return 'road';
  }

  String get _routeLabel {
    if (_walking) return 'Walking';
    if (_motorcycle) return 'Motorcycle';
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

    return 'General driving route from last route '
        'calculation; not a verified commute route '
        'or live traffic estimate.';
  }

  // ============================================
  // GPS FRESHNESS AND ACCURACY
  // ============================================

  bool get _freshGps =>
      _position != null &&
      DateTime.now()
              .difference(_position!.timestamp)
              .abs() <=
          const Duration(seconds: 30);

  bool get _accurateGps =>
      _position != null &&
      _position!.accuracy.isFinite &&
      _position!.accuracy > 0 &&
      _position!.accuracy <= 50;

  bool get _validRoutingGps =>
      _freshGps && _accurateGps;

  // ============================================
  // GPS REFRESH
  // ============================================

  Future<void> _refreshGps() async {
    if (!mounted ||
        _loading ||
        _refreshingGps ||
        _error != null) {
      return;
    }

    final generation = _gpsGeneration;

    setState(() => _refreshingGps = true);

    try {
      final fix =
          await geo.Geolocator.getCurrentPosition(
        locationSettings:
            const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
          distanceFilter: 0,
          timeLimit: Duration(seconds: 15),
        ),
      );

      if (!mounted ||
          generation != _gpsGeneration) {
        return;
      }

      // Never replace a newer stream reading
      // with an older reading.

      if (_position == null ||
          fix.timestamp.isAfter(
            _position!.timestamp,
          )) {
        _update(fix, allowRouting: false);
      }
    } catch (_) {
      // Preserve the original timestamp.
      // Stale fixes cannot confirm arrival.
    } finally {
      if (mounted &&
          generation == _gpsGeneration) {
        setState(() => _refreshingGps = false);
      }
    }
  }

  void _startGpsTimer() {
    _gpsTimer?.cancel();

    _gpsTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) {
        if (!mounted ||
            _loading ||
            _error != null) {
          return;
        }

        // Rebuild even when the stream is silent.

        setState(() {});

        final fix = _position;

        if (fix != null &&
            DateTime.now()
                    .difference(fix.timestamp)
                    .abs() >=
                const Duration(seconds: 20)) {
          unawaited(_refreshGps());
        }
      },
    );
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
  }

  // ============================================
  // REQUEST ROUTE
  // ============================================

  Future<void> _requestRoute({
    bool manual = false,
  }) async {
    final origin = _current;

    if (!mounted ||
        _near ||
        !_routeConsent ||
        origin == null ||
        _routing ||
        _error != null) {
      return;
    }

    // Walking and motorcycle require
    // a recent and accurate GPS fix.

    if (_usesProtectedRouting &&
        !_validRoutingGps) {
      return;
    }

    final now = DateTime.now();

    // Manual request cooldown.

    if (manual &&
        _lastRouteRequest != null &&
        now.difference(_lastRouteRequest!) <
            const Duration(seconds: 5)) {
      return;
    }

    // Automatic request cooldown
    // and minimum movement requirement.

    if (!manual &&
        _lastRouteRequest != null) {
      if (now.difference(_lastRouteRequest!) <
          const Duration(seconds: 60)) {
        return;
      }

      final previous = _lastRouteOrigin;

      if (previous != null &&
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

    final generation = ++_routeGeneration;
    final initial = _roadRoute == null;

    setState(() {
      _routing = true;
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
        route =
            await RoutingService.getMotorcycleRoute(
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

      if (!mounted ||
          generation != _routeGeneration) {
        return;
      }

      // Never display a route after arrival.

      if (_near) {
        setState(_clearRouteOnArrival);
        return;
      }

      // ========================================
      // ROUTE DISTANCE SANITY CHECK
      // ========================================

      final directMeters =
          geo.Geolocator.distanceBetween(
        origin.latitude,
        origin.longitude,
        _target.latitude,
        _target.longitude,
      );

      // Conservative sanity check.
      // Allows substantial detours and a
      // minimum tolerance of 1 km.
      // This is not proof of legal road access.

      final maxReasonableMeters =
          directMeters * 10 + 1000;

      if (_usesProtectedRouting &&
          route.distanceMeters >
              maxReasonableMeters) {
        setState(() {
          _roadRoute = null;
          _routing = false;

          _routeError =
              '$_routeLabel route appears unusually long. '
              'Retry when safe; do not rely on this estimate.';
        });

        return;
      }

      setState(() {
        _roadRoute = route;
        _routing = false;
      });

      if (initial) {
        _showTrip();
      }
    } catch (error) {
      if (!mounted ||
          generation != _routeGeneration) {
        return;
      }

      setState(() {
        _roadRoute = null;
        _routing = false;
        _routeError = error.toString();
      });
    }
  }

  // ============================================
  // LOCATION AND ARRIVAL VALIDATION
  // ============================================

  LatLng get _target => LatLng(
        widget.destination.latitude,
        widget.destination.longitude,
      );

  LatLng? get _current =>
      _position == null
          ? null
          : LatLng(
              _position!.latitude,
              _position!.longitude,
            );

  double? get _distance =>
      _position == null
          ? null
          : geo.Geolocator.distanceBetween(
              _position!.latitude,
              _position!.longitude,
              _target.latitude,
              _target.longitude,
            );

  // Arrival requires a recent GPS fix.
  // Reported uncertainty is included in
  // the 50-meter arrival threshold.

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
    });

    try {
      await _subscription?.cancel();

      if (!await geo.Geolocator
          .isLocationServiceEnabled()) {
        throw StateError(
          'Please enable location services.',
        );
      }

      var permission =
          await geo.Geolocator.checkPermission();

      if (permission ==
          geo.LocationPermission.denied) {
        permission =
            await geo.Geolocator.requestPermission();
      }

      if (permission ==
              geo.LocationPermission.denied ||
          permission ==
              geo.LocationPermission.deniedForever) {
        throw StateError(
          'Please allow location access '
          'in your device or browser.',
        );
      }

      if (!mounted ||
          generation != _gpsGeneration) {
        return;
      }

      final first =
          await geo.Geolocator.getCurrentPosition(
        locationSettings: _gpsSettings,
      ).timeout(const Duration(seconds: 25));

      if (!mounted ||
          generation != _gpsGeneration) {
        return;
      }

      _update(first);

      _subscription =
          geo.Geolocator.getPositionStream(
        locationSettings: _gpsSettings,
      ).listen(
        (position) {
          if (generation == _gpsGeneration) {
            _update(position);
          }
        },
        onError: (Object error) {
          if (mounted &&
              generation == _gpsGeneration) {
            setState(() {
              _error =
                  'Location updates interrupted. Retry.';
            });
          }
        },
        onDone: () {
          if (mounted &&
              generation == _gpsGeneration) {
            setState(() {
              _error =
                  'Location tracking stopped. Retry.';
            });
          }
        },
      );

      _startGpsTimer();
    } catch (error) {
      if (mounted &&
          generation == _gpsGeneration) {
        setState(() {
          _loading = false;
          _error = 'Unable to get location. $error';
        });
      }
    }
  }

  // ============================================
  // LOCATION UPDATES
  // ============================================

  void _update(
    geo.Position position, {
    bool allowRouting = true,
  }) {
    if (!mounted) return;

    if (_position != null &&
        position.timestamp.isBefore(
          _position!.timestamp,
        )) {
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

    if (allowRouting &&
        _routeConsent &&
        (first || position.accuracy <= 50)) {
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
        padding: const EdgeInsets.fromLTRB(
          48,
          48,
          80,
          48,
        ),
        maxZoom: 16,
      ),
    );
  }

  void _zoom(double change) {
    if (!_ready) return;

    final camera = _controller.camera;

    _controller.move(
      camera.center,
      (camera.zoom + change)
          .clamp(3.0, 19.0)
          .toDouble(),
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

    return Scaffold(
      appBar: AppBar(
        title: Text(_navigationTitle),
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

                      WidgetsBinding.instance
                          .addPostFrameCallback((_) {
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
                      userAgentPackageName:
                          'com.travelpal.app',
                    ),

                    // No straight-line fallback
                    // for walking or motorcycle.

                    if (!_near &&
                        current != null &&
                        (!_usesProtectedRouting ||
                            _roadRoute != null))
                      Builder(
                        builder: (mapContext) {
                          final camera =
                              MapCamera.of(mapContext);

                          return IgnorePointer(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter:
                                  _TripDirectionPainter(
                                camera: camera,
                                start: current,
                                end: _target,
                                roadPoints:
                                    _roadRoute?.points,
                              ),
                            ),
                          );
                        },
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
                            color: Colors.red,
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
                                color: Colors.blue
                                    .withValues(
                                  alpha: 0.2,
                                ),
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

                    RichAttributionWidget(
                      attributions: [
                        const TextSourceAttribution(
                          'OpenStreetMap contributors',
                        ),

                        if (_usesProtectedRouting &&
                            _roadRoute != null)
                          const TextSourceAttribution(
                            'openrouteservice.org by HeiGIT',
                          ),
                      ],
                    ),
                  ],
                ),

                // ====================================
                // MAP BUTTONS
                // ====================================

                Positioned(
                  right: 12,
                  top: 12,
                  child: Column(
                    children: [
                      FloatingActionButton.small(
                        heroTag: 'trip_center',
                        tooltip: 'Current location',
                        onPressed:
                            current == null
                                ? null
                                : _center,
                        child: const Icon(
                          Icons.my_location,
                        ),
                      ),

                      const SizedBox(height: 8),

                      FloatingActionButton.small(
                        heroTag: 'trip_overview',
                        tooltip: 'Show entire trip',
                        onPressed:
                            current == null
                                ? null
                                : _showTrip,
                        child: const Icon(
                          Icons.fit_screen,
                        ),
                      ),

                      const SizedBox(height: 8),

                      FloatingActionButton.small(
                        heroTag: 'trip_zoom_in',
                        tooltip: 'Zoom in',
                        onPressed: () => _zoom(1),
                        child: const Icon(Icons.add),
                      ),

                      const SizedBox(height: 8),

                      FloatingActionButton.small(
                        heroTag: 'trip_zoom_out',
                        tooltip: 'Zoom out',
                        onPressed: () => _zoom(-1),
                        child: const Icon(
                          Icons.remove,
                        ),
                      ),
                    ],
                  ),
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
                maxHeight:
                    MediaQuery.sizeOf(context).height *
                        0.48,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment:
                      CrossAxisAlignment.stretch,
                  children: [
                    const Text('Destination'),

                    Text(
                      widget.destination.name,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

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
                                color:
                                    Theme.of(context)
                                        .colorScheme
                                        .primary,
                                fontWeight:
                                    FontWeight.w600,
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
                        style: TextStyle(
                          fontSize: 12,
                        ),
                      ),

                      const SizedBox(height: 8),
                    ],

                    if (_loading)
                      const LinearProgressIndicator(),

                    // =================================
                    // GPS ERROR
                    // =================================

                    if (_error != null) ...[
                      Text(_error!),

                      TextButton(
                        onPressed:
                            _refreshingGps || _loading
                                ? null
                                : _start,
                        child: const Text('Retry GPS'),
                      ),
                    ],

                    // =================================
                    // LOCATION INFORMATION
                    // =================================

                    if (distance != null) ...[
                      Text(
                        'Straight-line distance: '
                        '${distance < 1000 ? '${distance.round()} m' : '${(distance / 1000).toStringAsFixed(2)} km'}',
                      ),

                      Text(
                        'GPS accuracy: '
                        '\u00B1${_position!.accuracy.round()} m',
                      ),

                      if (_position!.accuracy >= 50 ||
                          _position!.accuracy <= 0)
                        const Text(
                          'Low location accuracy. '
                          'Arrival cannot be confirmed yet.',
                          style: TextStyle(
                            color: Colors.deepOrange,
                          ),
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
                      const Text(
                        'Refreshing GPS location...',
                      ),

                    if (!_freshGps &&
                        current != null &&
                        _error == null)
                      TextButton(
                        onPressed:
                            _refreshingGps
                                ? null
                                : _refreshGps,
                        child: const Text('Refresh GPS'),
                      ),

                    // =================================
                    // ROUTING CONSENT
                    // =================================

                    if (!_near && !_routeConsent) ...[
                      Text(_routingConsentText),

                      TextButton(
                        onPressed:
                            current == null ||
                                    _error != null
                                ? null
                                : () {
                                    setState(() {
                                      _routeConsent = true;
                                    });

                                    unawaited(
                                      _requestRoute(
                                        manual: true,
                                      ),
                                    );
                                  },
                        child: Text(
                          'Enable $_routeLabel Routing',
                        ),
                      ),
                    ],

                    // =================================
                    // ROUTE LOADING
                    // =================================

                    if (!_near && _routing)
                      const LinearProgressIndicator(),

                    // =================================
                    // ROUTE ESTIMATES
                    // =================================

                    if (!_near &&
                        _roadRoute != null) ...[
                      Text(
                        'Estimated $_distanceLabel '
                        'distance: '
                        '${_roadRoute!.formattedDistance}',
                      ),

                      Text(
                        'Estimated $_timeLabel time: '
                        '${_roadRoute!.formattedDuration}',
                      ),

                      Text(_routingDisclaimer),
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

                    if (!_near &&
                        _routeError != null)
                      Text(_routeError!),

                    if (!_near &&
                        _routeConsent &&
                        !_routing &&
                        current != null &&
                        _error == null)
                      TextButton(
                        onPressed: () =>
                            _requestRoute(manual: true),
                        child: Text(
                          _routeError == null
                              ? 'Refresh Route'
                              : 'Retry Route',
                        ),
                      ),

                    const SizedBox(height: 12),

                    // =================================
                    // ARRIVAL AND TRIP COMPLETION
                    // =================================

                    if (_near) ...[
                      Text(
                        'You are now near '
                        '${widget.destination.name}!',
                        style: const TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      ElevatedButton(
                        onPressed: () {
                          // Recheck arrival immediately
                          // before completing the trip.

                          if (_near) {
                            Navigator.pop(
                              context,
                              true,
                            );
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
                      onPressed: () =>
                          Navigator.pop(context, false),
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
}

// ============================================
// TRIP ROUTE PAINTER
// ============================================

class _TripDirectionPainter extends CustomPainter {
  final MapCamera camera;
  final LatLng start;
  final LatLng end;
  final List<LatLng>? roadPoints;

  const _TripDirectionPainter({
    required this.camera,
    required this.start,
    required this.end,
    this.roadPoints,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final points = roadPoints ?? [start, end];

    final path = Path();

    for (var i = 0; i < points.length; i++) {
      final offset =
          camera.latLngToScreenOffset(points[i]);

      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }

    canvas.save();

    canvas.clipRect(Offset.zero & size);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF1565FF)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(
    covariant _TripDirectionPainter oldDelegate,
  ) =>
      oldDelegate.camera != camera ||
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.roadPoints != roadPoints;
}
