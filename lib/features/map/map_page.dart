
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geofencing_api/geofencing_api.dart' as geofence;
import 'package:geolocator/geolocator.dart' as geo;
import 'package:latlong2/latlong.dart' hide Path;

import '../../core/theme/app_colors.dart';
import '../../models/place_data.dart';
import '../../models/place.dart';
import '../places/place_details_page.dart';

class MapPage extends StatefulWidget {
  final Place? destination;

  const MapPage({
    super.key,
    this.destination,
  });

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage>
    with TickerProviderStateMixin {
  int? selectedMarkerIndex;

  LatLng? userLocation;

  bool isLoadingLocation = false;

  StreamSubscription<geo.Position>?
      _positionSubscription;

  String geofenceMessage =
      'Geofences are starting...';

  Place? nearbyPlace;

  late final AnimationController _pulseController;

  final MapController _mapController =
      MapController();

  List<Polygon> muntinlupaBoundary = [];

  List<Polyline> muntinlupaOutlines = [];

  String boundaryStatus =
      'Loading Muntinlupa boundary...';

  static const double geofenceRadius = 100;

  static const LatLng _cityCenter = LatLng(
    14.3855,
    121.0370,
  );

  bool _mapReady = false;

  bool _showLegend = false;

  bool _startingLocation = false;

  double? _locationAccuracy;

  DateTime? _locationTimestamp;

  String? _locationError;

  List<Place> get allPlaces => PlaceData.places;

  Place? get _selectedPlace {
    final index = selectedMarkerIndex;

    if (index == null ||
        index < 0 ||
        index >= allPlaces.length) {
      return null;
    }

    return allPlaces[index];
  }

  // ==================================================
  // INITIALIZATION
  // ==================================================

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(
        milliseconds: 1400,
      ),
    )..repeat();

    _selectInitialDestination();

    _loadMuntinlupaBoundary();
    _startLocationTracking();
    _startGeofences();
  }

  void _selectInitialDestination() {
    final destination = widget.destination;

    if (destination == null) return;

    final index = allPlaces.indexWhere(
      (place) => place.id == destination.id,
    );

    if (index != -1) {
      selectedMarkerIndex = index;
    }
  }

  @override
  void didUpdateWidget(covariant MapPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.destination?.id !=
        widget.destination?.id) {
      selectedMarkerIndex = null;

      _selectInitialDestination();

      final destination = widget.destination;

      if (destination != null && _mapReady) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) {
            if (!mounted || !_mapReady) return;

            _mapController.move(
              destination.position,
              16,
            );
          },
        );
      }
    }
  }

  // ==================================================
  // MUNTINLUPA GEOJSON BOUNDARY
  // ==================================================

  Future<void> _loadMuntinlupaBoundary() async {
    try {
      final jsonString =
          await rootBundle.loadString(
        'assets/maps/muntinlupa_boundary.geojson',
      );

      final Map<String, dynamic> geoJson =
          jsonDecode(jsonString);

      final List<dynamic> features =
          geoJson['features'] as List<dynamic>;

      final List<Polygon> polygons = [];

      final List<Polyline> outlines = [];

      for (final feature in features) {
        final geometry = feature['geometry'];

        if (geometry == null) {
          continue;
        }

        final String geometryType =
            geometry['type'] as String;

        final coordinates =
            geometry['coordinates'];

        if (geometryType == 'Polygon') {
          final List<dynamic> rings =
              coordinates as List<dynamic>;

          for (final ring in rings) {
            final points =
                _convertRingToLatLng(ring);

            if (points.length >= 3) {
              polygons.add(
                _createBoundaryPolygon(points),
              );

              outlines.add(
                _createBoundaryOutline(points),
              );
            }
          }
        } else if (
            geometryType == 'MultiPolygon') {
          final List<dynamic> multiPolygon =
              coordinates as List<dynamic>;

          for (final polygon in multiPolygon) {
            final List<dynamic> rings =
                polygon as List<dynamic>;

            for (final ring in rings) {
              final points =
                  _convertRingToLatLng(ring);

              if (points.length >= 3) {
                polygons.add(
                  _createBoundaryPolygon(points),
                );

                outlines.add(
                  _createBoundaryOutline(points),
                );
              }
            }
          }
        }
      }

      if (!mounted) return;

      setState(() {
        muntinlupaBoundary = polygons;

        muntinlupaOutlines = outlines;

        boundaryStatus = polygons.isEmpty
            ? 'Boundary file loaded but no polygons found'
            : 'Muntinlupa boundary loaded';
      });

      dev.log(
        'Muntinlupa boundary loaded: '
        '${polygons.length} polygon(s)',
      );
    } catch (e, s) {
      if (mounted) {
        setState(() {
          boundaryStatus =
              'Boundary loading failed';
        });
      }

      dev.log(
        'Failed to load Muntinlupa boundary: $e',
        stackTrace: s,
      );
    }
  }

  List<LatLng> _convertRingToLatLng(
    dynamic ring,
  ) {
    final List<dynamic> coordinates =
        ring as List<dynamic>;

    return coordinates.map<LatLng>((coordinate) {
      final List<dynamic> point =
          coordinate as List<dynamic>;

      final double longitude =
          (point[0] as num).toDouble();

      final double latitude =
          (point[1] as num).toDouble();

      return LatLng(
        latitude,
        longitude,
      );
    }).toList();
  }

  Polygon _createBoundaryPolygon(
    List<LatLng> points,
  ) {
    return Polygon(
      points: points,
      color: const Color(0xFF2196F3)
          .withValues(alpha: 0.12),
      borderColor: Colors.transparent,
      borderStrokeWidth: 0,
    );
  }

  Polyline _createBoundaryOutline(
    List<LatLng> points,
  ) {
    return Polyline(
      points: points,
      color: const Color(0xFF008CFF),
      strokeWidth: 5,
    );
  }

  // ==================================================
  // REALTIME LOCATION PERMISSIONS
  // ==================================================

  Future<bool> _prepareLocationPermission() async {
    final serviceEnabled =
        await geo.Geolocator
            .isLocationServiceEnabled();

    if (!serviceEnabled) {
      if (mounted) {
        setState(() {
          isLoadingLocation = false;

          _locationError =
              'Location services are disabled';
        });
      }

      return false;
    }

    geo.LocationPermission permission =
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
      if (mounted) {
        setState(() {
          isLoadingLocation = false;

          _locationError =
              'Location permission required';
        });
      }

      return false;
    }

    return true;
  }

  // ==================================================
  // GPS LOCATION UPDATES
  // ==================================================

  void _applyPosition(geo.Position position) {
    if (!mounted) return;

    setState(() {
      userLocation = LatLng(
        position.latitude,
        position.longitude,
      );

      _locationAccuracy = position.accuracy;

      _locationTimestamp = position.timestamp;

      _locationError = null;

      isLoadingLocation = false;
    });
  }

  Future<void> _startLocationTracking() async {
    if (!mounted || _startingLocation) return;

    _startingLocation = true;

    setState(() {
      isLoadingLocation = true;

      _locationError = null;
    });

    try {
      final permissionReady =
          await _prepareLocationPermission();

      if (!permissionReady || !mounted) {
        return;
      }

      final initialPosition =
          await geo.Geolocator
              .getCurrentPosition();

      if (!mounted) return;

      _applyPosition(initialPosition);

      const locationSettings =
          geo.LocationSettings(
        accuracy: geo.LocationAccuracy.high,
        distanceFilter: 0,
      );

      await _positionSubscription?.cancel();

      if (!mounted) return;

      _positionSubscription =
          geo.Geolocator.getPositionStream(
        locationSettings: locationSettings,
      ).listen(
        (geo.Position position) {
          _applyPosition(position);
        },
        onError: (error, stackTrace) {
          dev.log(
            'Realtime GPS stream error: $error',
            stackTrace: stackTrace,
          );

          if (mounted) {
            setState(() {
              isLoadingLocation = false;

              _locationError =
                  'Location updates interrupted';
            });
          }
        },
        onDone: () {
          dev.log(
            'Realtime GPS stream ended.',
          );

          if (mounted) {
            setState(() {
              _locationError =
                  'Location tracking stopped';
            });
          }
        },
      );

      dev.log(
        'Realtime GPS stream subscription started.',
      );
    } catch (e, s) {
      dev.log(
        'Failed to start realtime GPS: $e',
        stackTrace: s,
      );

      if (mounted) {
        setState(() {
          isLoadingLocation = false;

          _locationError =
              'Unable to get location';
        });
      }
    } finally {
      _startingLocation = false;
    }
  }

  // ==================================================
  // MAP CONTROLS
  // ==================================================

  Future<void> _goToCurrentLocation() async {
    if (!_mapReady) return;

    if (userLocation == null ||
        _locationError != null) {
      await _startLocationTracking();
    }

    if (!mounted ||
        !_mapReady ||
        userLocation == null) {
      return;
    }

    _mapController.move(
      userLocation!,
      16,
    );
  }

  void _zoomIn() {
    if (!_mapReady) return;

    final currentZoom =
        _mapController.camera.zoom;

    _mapController.move(
      _mapController.camera.center,
      (currentZoom + 1)
          .clamp(3.0, 19.0)
          .toDouble(),
    );
  }

  void _zoomOut() {
    if (!_mapReady) return;

    final currentZoom =
        _mapController.camera.zoom;

    _mapController.move(
      _mapController.camera.center,
      (currentZoom - 1)
          .clamp(3.0, 19.0)
          .toDouble(),
    );
  }

  void _resetCityView() {
    if (!_mapReady) return;

    _mapController.move(
      _cityCenter,
      14,
    );
  }

  // ==================================================
  // GEOFENCING PERMISSIONS
  // ==================================================

  Future<bool> _requestGeofencePermission() async {
    if (!await geofence.Geofencing.instance
        .isLocationServicesEnabled) {
      return false;
    }

    geofence.LocationPermission permission =
        await geofence.Geofencing.instance
            .getLocationPermission();

    if (permission ==
        geofence.LocationPermission.denied) {
      permission =
          await geofence.Geofencing.instance
              .requestLocationPermission();
    }

    if (permission ==
            geofence.LocationPermission.denied ||
        permission ==
            geofence.LocationPermission.deniedForever) {
      return false;
    }

    return true;
  }

  void _setupGeofencing() {
    try {
      geofence.Geofencing.instance.setup(
        interval: 5000,
        accuracy: 100,
        statusChangeDelay: 10000,
        allowsMockLocation: true,
        printsDebugLog: true,
      );
    } catch (e, s) {
      dev.log(
        'Geofence setup error: $e',
        stackTrace: s,
      );
    }
  }

  Future<void> _startGeofences() async {
    try {
      final permission =
          await _requestGeofencePermission();

      if (!mounted) return;

      if (!permission) {
        setState(() {
          geofenceMessage =
              'Location permission is required.';
        });

        return;
      }

      _setupGeofencing();

      geofence.Geofencing.instance
          .addGeofenceStatusChangedListener(
        _onGeofenceStatusChanged,
      );

      geofence.Geofencing.instance
          .addGeofenceErrorCallbackListener(
        _onGeofenceError,
      );

      final regions = allPlaces.map((place) {
        return geofence.GeofenceRegion.circular(
          id: place.id,
          data: {
            'name': place.name,
          },
          center: geofence.LatLng(
            place.latitude,
            place.longitude,
          ),
          radius: geofenceRadius,
        );
      }).toSet();

      await geofence.Geofencing.instance.start(
        regions: regions,
      );

      if (mounted) {
        setState(() {
          geofenceMessage =
              '${allPlaces.length} geofences are active.';
        });
      }
    } catch (e, s) {
      dev.log(
        'Geofence start error: $e',
        stackTrace: s,
      );

      if (mounted) {
        setState(() {
          geofenceMessage =
              'Geofence error. Check the console.';
        });
      }
    }
  }

  Future<void> _onGeofenceStatusChanged(
    geofence.GeofenceRegion region,
    geofence.GeofenceStatus status,
    geofence.Location location,
  ) async {
    dev.log(
      'Geofence: ${region.id} → ${status.name}',
    );

    if (!mounted) return;

    final matchingPlaces = allPlaces.where(
      (place) => place.id == region.id,
    );

    final Place? matchedPlace =
        matchingPlaces.isNotEmpty
            ? matchingPlaces.first
            : null;

    if (status == geofence.GeofenceStatus.enter) {
      if (matchedPlace == null) return;

      setState(() {
        nearbyPlace = matchedPlace;

        geofenceMessage =
            'You are near ${matchedPlace.name}!';
      });
    } else if (
        status == geofence.GeofenceStatus.exit) {
      setState(() {
        nearbyPlace = null;

        geofenceMessage = matchedPlace != null
            ? 'You left the ${matchedPlace.name} area.'
            : 'You left a nearby place area.';
      });
    }
  }

  void _onGeofenceError(
    Object error,
    StackTrace stackTrace,
  ) {
    dev.log(
      'Geofence error: $error',
      stackTrace: stackTrace,
    );
  }

  // ==================================================
  // DESTINATION DETAILS
  // ==================================================

  void _openPlace(Place place) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) =>
            PlaceDetailsPage(place: place),
      ),
    );
  }

  void _openNearbyPlace() {
    final place = nearbyPlace;

    if (place == null) return;

    _openPlace(place);
  }

  // ==================================================
  // CATEGORY DESIGN
  // ==================================================

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'Historical':
        return Icons.account_balance_outlined;

      case 'Recreational':
        return Icons.park_outlined;

      case 'Culinary':
        return Icons.restaurant;

      case 'Lifestyle':
        return Icons.shopping_bag_outlined;

      case 'Transport':
        return Icons.directions_bus_outlined;

      default:
        return Icons.location_on_outlined;
    }
  }

  Color _categoryColor(String category) {
    switch (category) {
      case 'Historical':
        return AppColors.historical;

      case 'Recreational':
        return AppColors.recreational;

      case 'Culinary':
        return AppColors.culinary;

      case 'Lifestyle':
        return AppColors.lifestyle;

      case 'Transport':
        return AppColors.transport;

      default:
        return AppColors.primaryBlue;
    }
  }

  // ==================================================
  // DESTINATION MARKERS
  // ==================================================

  Marker _buildPulsingPlaceMarker(
    int index,
    Place place,
  ) {
    final isSelected =
        selectedMarkerIndex == index;

    final categoryColor =
        _categoryColor(place.category);

    return Marker(
      point: place.position,
      width: 56,
      height: 56,
      child: Semantics(
        button: true,
        selected: isSelected,
        label: place.name,
        child: Tooltip(
          message: place.name,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (isSelected) {
                _openPlace(place);

                return;
              }

              setState(() {
                selectedMarkerIndex = index;
              });
            },
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final pulse =
                    _pulseController.value;

                return Stack(
                  alignment: Alignment.center,
                  children: [
                    if (isSelected)
                      Container(
                        width: 42 + pulse * 12,
                        height: 42 + pulse * 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.accentYellow
                              .withValues(
                            alpha: 0.35 *
                                (1 - pulse),
                          ),
                        ),
                      ),

                    Container(
                      width: isSelected ? 42 : 34,
                      height: isSelected ? 42 : 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isSelected
                            ? AppColors.accentYellow
                            : categoryColor,
                        border: Border.all(
                          color: Colors.white,
                          width: 3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: categoryColor
                                .withValues(
                              alpha: 0.30,
                            ),
                            blurRadius: 6,
                            offset: const Offset(
                              0,
                              2,
                            ),
                          ),
                        ],
                      ),
                      child: Icon(
                        _categoryIcon(
                          place.category,
                        ),
                        size: isSelected ? 23 : 18,
                        color: isSelected
                            ? AppColors.darkBlue
                            : Colors.white,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // ==================================================
  // USER LOCATION MARKER
  // ==================================================

  Marker _buildUserMarker() {
    return Marker(
      point: userLocation!,
      width: 48,
      height: 48,
      child: Tooltip(
        message: 'Last received device location',
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppColors.primaryBlue
                    .withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
            ),

            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: AppColors.primaryBlue,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white,
                  width: 3,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryBlue
                        .withValues(alpha: 0.25),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // GPS STATUS CARD
  // ==================================================

  String get _gpsStatusText {
    if (isLoadingLocation) {
      return 'Getting location...';
    }

    if (_locationError != null) {
      return _locationError!;
    }

    if (userLocation == null) {
      return 'Location unavailable';
    }

    return 'Location received';
  }

  Color get _gpsStatusColor {
    if (isLoadingLocation) {
      return AppColors.primaryBlue;
    }

    if (_locationError != null ||
        userLocation == null) {
      return AppColors.secondaryRed;
    }

    return AppColors.primaryBlue;
  }

  Widget _buildGpsStatus() {
    final color = _gpsStatusColor;

    final accuracy = _locationAccuracy;

    final timestamp = _locationTimestamp;

    final timeLabel = timestamp == null
        ? null
        : TimeOfDay.fromDateTime(
            timestamp.toLocal(),
          ).format(context);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 3,
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(
                  alpha: 0.10,
                ),
                borderRadius:
                    BorderRadius.circular(10),
              ),
              child: isLoadingLocation
                  ? const Padding(
                      padding: EdgeInsets.all(9),
                      child:
                          CircularProgressIndicator(
                        strokeWidth: 2,
                      ),
                    )
                  : Icon(
                      _locationError != null ||
                              userLocation == null
                          ? Icons.location_off
                          : Icons.my_location,
                      color: color,
                      size: 20,
                    ),
            ),

            const SizedBox(width: 10),

            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    _gpsStatusText,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),

                  if (accuracy != null &&
                      accuracy.isFinite &&
                      accuracy > 0 &&
                      _locationError == null &&
                      !isLoadingLocation)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: 3,
                      ),
                      child: Text(
                        'Last accuracy: '
                        '±${accuracy.round()} m',
                        style: const TextStyle(
                          fontSize: 11,
                          color:
                              AppColors.textSecondary,
                        ),
                      ),
                    ),

                  if (timeLabel != null &&
                      _locationError == null &&
                      !isLoadingLocation)
                    Text(
                      'Last fix: $timeLabel',
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // MAP CONTROL BUTTON
  // ==================================================

  Widget _buildMapControl({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    bool highlighted = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: highlighted
            ? AppColors.accentYellow
            : AppColors.surface,
        elevation: 3,
        borderRadius: BorderRadius.circular(12),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(
            icon,
            color: onPressed == null
                ? AppColors.textMuted
                : AppColors.primaryBlue,
          ),
          constraints: const BoxConstraints(
            minWidth: 46,
            minHeight: 46,
          ),
        ),
      ),
    );
  }

  Widget _buildMapControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildMapControl(
          icon: Icons.add,
          tooltip: 'Zoom in',
          onPressed: _mapReady ? _zoomIn : null,
        ),

        _buildMapControl(
          icon: Icons.remove,
          tooltip: 'Zoom out',
          onPressed: _mapReady ? _zoomOut : null,
        ),

        _buildMapControl(
          icon: Icons.my_location,
          tooltip: 'My location',
          onPressed:
              _mapReady && !isLoadingLocation
                  ? _goToCurrentLocation
                  : null,
          highlighted: true,
        ),

        _buildMapControl(
          icon: Icons.map_outlined,
          tooltip: 'Reset city view',
          onPressed:
              _mapReady ? _resetCityView : null,
        ),

        _buildMapControl(
          icon: Icons.layers_outlined,
          tooltip: 'Map legend',
          onPressed: () {
            setState(() {
              _showLegend = !_showLegend;
            });
          },
        ),
      ],
    );
  }

  // ==================================================
  // MAP LEGEND
  // ==================================================

  Widget _legendItem({
    required Color color,
    required IconData icon,
    required String label,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: Colors.white,
              size: 15,
            ),
          ),

          const SizedBox(width: 9),

          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegend() {
    const categories = [
      'Historical',
      'Recreational',
      'Culinary',
      'Lifestyle',
      'Transport',
    ];

    return Card(
      margin: EdgeInsets.zero,
      color: AppColors.surface,
      elevation: 5,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Map Legend',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryBlue,
                    ),
                  ),
                ),

                IconButton(
                  tooltip: 'Close legend',
                  onPressed: () {
                    setState(() {
                      _showLegend = false;
                    });
                  },
                  icon: const Icon(
                    Icons.close,
                    size: 18,
                  ),
                ),
              ],
            ),

            const Divider(),

            for (final category in categories)
              _legendItem(
                color: _categoryColor(category),
                icon: _categoryIcon(category),
                label: category,
              ),

            const Divider(),

            _legendItem(
              color: AppColors.primaryBlue,
              icon: Icons.my_location,
              label: 'Device location',
            ),

            _legendItem(
              color: AppColors.accentYellow,
              icon: Icons.place,
              label: 'Selected destination',
            ),

            const Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Divider(
                    color: Color(0xFF008CFF),
                    thickness: 4,
                  ),
                ),

                SizedBox(width: 9),

                Expanded(
                  child: Text(
                    'Muntinlupa boundary',
                    style: TextStyle(
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Text(
              boundaryStatus,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // SELECTED DESTINATION PREVIEW
  // ==================================================

  Widget _buildSelectedDestination() {
    final place = _selectedPlace;

    if (place == null) {
      return const SizedBox.shrink();
    }

    final color = _categoryColor(place.category);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 4,
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: color.withValues(
                      alpha: 0.12,
                    ),
                    borderRadius:
                        BorderRadius.circular(14),
                  ),
                  child: Icon(
                    _categoryIcon(place.category),
                    color: color,
                    size: 28,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'SELECTED DESTINATION',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color:
                              AppColors.primaryBlue,
                        ),
                      ),

                      const SizedBox(height: 5),

                      Text(
                        place.name,
                        maxLines: 2,
                        overflow:
                            TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color:
                              AppColors.textPrimary,
                        ),
                      ),

                      const SizedBox(height: 4),

                      Text(
                        place.category.isEmpty
                            ? 'Uncategorized'
                            : place.category,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),

                IconButton(
                  tooltip: 'Close destination preview',
                  onPressed: () {
                    setState(() {
                      selectedMarkerIndex = null;
                    });
                  },
                  icon: const Icon(
                    Icons.close,
                    size: 20,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Text(
              place.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _openPlace(place),
                icon: const Icon(
                  Icons.arrow_forward,
                  size: 18,
                ),
                label: const Text(
                  'View Destination',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // NEARBY DESTINATION CARD
  // ==================================================

  Widget _buildNearbyCard() {
    final place = nearbyPlace;

    if (place == null) {
      return const SizedBox.shrink();
    }

    final color = _categoryColor(place.category);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 4,
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.accentYellow
                        .withValues(alpha: 0.20),
                    borderRadius:
                        BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.near_me,
                    color: AppColors.primaryBlue,
                  ),
                ),

                const SizedBox(width: 12),

                const Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nearby Destination',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color:
                              AppColors.primaryBlue,
                        ),
                      ),

                      Text(
                        'Geofence entry detected',
                        style: TextStyle(
                          fontSize: 11,
                          color:
                              AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),

                IconButton(
                  tooltip: 'Dismiss nearby notification',
                  onPressed: () {
                    setState(() {
                      nearbyPlace = null;

                      geofenceMessage =
                          '${allPlaces.length} geofences are active.';
                    });
                  },
                  icon: const Icon(
                    Icons.close,
                    size: 20,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            Text(
              place.name,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),

            const SizedBox(height: 5),

            Text(
              place.category,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),

            const SizedBox(height: 8),

            Text(
              place.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _openNearbyPlace,
                icon: const Icon(
                  Icons.place_outlined,
                  size: 18,
                ),
                label: const Text('View Place'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // GEOFENCE STATUS PANEL
  // ==================================================

  Widget _buildGeofenceStatus() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 12,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(
            color: AppColors.border,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.lightBlue,
              borderRadius:
                  BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.shield_outlined,
              color: AppColors.primaryBlue,
              size: 22,
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                const Text(
                  'Geofence Monitoring',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryBlue,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  geofenceMessage,
                  style: const TextStyle(
                    fontSize: 12,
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

  // ==================================================
  // OPENSTREETMAP ATTRIBUTION
  // ==================================================

  Widget _buildAttribution() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(
          alpha: 0.95,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        '© OpenStreetMap contributors',
        style: TextStyle(
          fontSize: 10,
          color: Colors.black87,
        ),
      ),
    );
  }

  // ==================================================
  // FLUTTER MAP
  // ==================================================

  Widget _buildMap() {
    final destination = widget.destination;

    final initialCenter =
        destination?.position ?? _cityCenter;

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: initialCenter,
        initialZoom:
            destination == null ? 14 : 16,
        minZoom: 3,
        maxZoom: 19,
        onMapReady: () {
          if (!mounted) return;

          setState(() {
            _mapReady = true;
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

        // Retain the existing custom boundary
        // painter to preserve the city outline.
        if (muntinlupaOutlines.isNotEmpty)
          Builder(
            builder: (mapContext) {
              final camera =
                  MapCamera.of(mapContext);

              return IgnorePointer(
                child: CustomPaint(
                  size: Size.infinite,
                  painter:
                      _MuntinlupaBoundaryPainter(
                    camera: camera,
                    rings: muntinlupaOutlines
                        .map(
                          (line) => line.points,
                        )
                        .toList(),
                  ),
                ),
              );
            },
          ),

        MarkerLayer(
          markers: allPlaces
              .asMap()
              .entries
              .map(
                (entry) =>
                    _buildPulsingPlaceMarker(
                  entry.key,
                  entry.value,
                ),
              )
              .toList(),
        ),

        if (userLocation != null)
          MarkerLayer(
            markers: [
              _buildUserMarker(),
            ],
          ),
      ],
    );
  }

  // ==================================================
  // DESTINATION PREVIEW AREA
  // ==================================================

  Widget _buildDestinationPanel() {
    if (_selectedPlace != null) {
      return _buildSelectedDestination();
    }

    if (nearbyPlace != null) {
      return _buildNearbyCard();
    }

    return const SizedBox.shrink();
  }

  // ==================================================
  // MAIN USER INTERFACE
  // ==================================================

  @override
  Widget build(BuildContext context) {
    final hasPreview =
        _selectedPlace != null ||
        nearbyPlace != null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primaryBlue,
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(
              Icons.map_outlined,
              color: AppColors.accentYellow,
            ),

            SizedBox(width: 10),

            Expanded(
              child: Text('Muntinlupa Map'),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(
              right: 16,
            ),
            child: Center(
              child: Text(
                '${allPlaces.length} places',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),

      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide =
                      constraints.maxWidth >= 700;

                  final legendWidth =
                      wide ? 260.0 : 210.0;

                  return Stack(
                    children: [
                      Positioned.fill(
                        child: _buildMap(),
                      ),

                      // GPS information.
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 76,
                        child: Align(
                          alignment:
                              Alignment.topLeft,
                          child: _buildGpsStatus(),
                        ),
                      ),

                      // Map controls.
                      Positioned(
                        top: 12,
                        right: 12,
                        bottom: 30,
                        child: SingleChildScrollView(
                          child: _buildMapControls(),
                        ),
                      ),

                      // Optional map legend.
                      if (_showLegend)
                        Positioned(
                          top: 100,
                          left: 12,
                          width: legendWidth,
                          bottom: 32,
                          child: Align(
                            alignment:
                                Alignment.topLeft,
                            child: ConstrainedBox(
                              constraints:
                                  BoxConstraints(
                                maxHeight:
                                    (constraints.maxHeight -
                                            132)
                                        .clamp(
                                          0.0,
                                          double.infinity,
                                        )
                                        .toDouble(),
                              ),
                              child: _buildLegend(),
                            ),
                          ),
                        ),

                      // Attribution stays visible.
                      Positioned(
                        right: 8,
                        bottom: 6,
                        child: _buildAttribution(),
                      ),
                    ],
                  );
                },
              ),
            ),

            // The preview is outside the map so
            // it does not cover markers or controls.
            if (hasPreview)
              Container(
                width: double.infinity,
                color: AppColors.background,
                padding: const EdgeInsets.fromLTRB(
                  12,
                  8,
                  12,
                  8,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints:
                        const BoxConstraints(
                      maxWidth: 700,
                    ),
                    child: _buildDestinationPanel(),
                  ),
                ),
              ),

            _buildGeofenceStatus(),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // CLEANUP
  // ==================================================

  @override
  void dispose() {
    _positionSubscription?.cancel();

    _pulseController.dispose();

    geofence.Geofencing.instance
        .removeGeofenceStatusChangedListener(
      _onGeofenceStatusChanged,
    );

    geofence.Geofencing.instance
        .removeGeofenceErrorCallbackListener(
      _onGeofenceError,
    );

    geofence.Geofencing.instance.stop();

    super.dispose();
  }
}

// ====================================================
// EXISTING MUNTINLUPA BOUNDARY PAINTER
// ====================================================

class _MuntinlupaBoundaryPainter
    extends CustomPainter {
  final MapCamera camera;

  final List<List<LatLng>> rings;

  const _MuntinlupaBoundaryPainter({
    required this.camera,
    required this.rings,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (rings.isEmpty || size.isEmpty) return;

    final boundary = Path()
      ..fillType = PathFillType.evenOdd;

    bool hasPoints = false;

    for (final ring in rings) {
      if (ring.length < 3) continue;

      final first =
          camera.latLngToScreenOffset(
        ring.first,
      );

      boundary.moveTo(
        first.dx,
        first.dy,
      );

      for (final point in ring.skip(1)) {
        final position =
            camera.latLngToScreenOffset(
          point,
        );

        boundary.lineTo(
          position.dx,
          position.dy,
        );
      }

      boundary.close();

      hasPoints = true;
    }

    if (!hasPoints) return;

    // Gray shading outside Muntinlupa.
    final viewport = Path()
      ..addRect(Offset.zero & size);

    final outside = Path.combine(
      PathOperation.difference,
      viewport,
      boundary,
    );

    canvas.drawPath(
      outside,
      Paint()
        ..color = const Color(0x59000000),
    );

    // Light blue inside the city.
    canvas.drawPath(
      boundary,
      Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0x262196F3),
    );

    // Bright blue city boundary.
    canvas.drawPath(
      boundary,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF008CFF)
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(
    covariant _MuntinlupaBoundaryPainter
        oldDelegate,
  ) {
    return oldDelegate.camera != camera ||
        oldDelegate.rings != rings;
  }
}
