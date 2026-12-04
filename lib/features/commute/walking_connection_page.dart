import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/theme/app_colors.dart';
import '../navigation/routing_service.dart';

class WalkingConnectionPage extends StatefulWidget {
  final String originName, destinationName;
  final LatLng origin, destination;
  final DateTime? gpsTimestamp;

  const WalkingConnectionPage({
    super.key,
    required this.originName,
    required this.destinationName,
    required this.origin,
    required this.destination,
    this.gpsTimestamp,
  });

  @override
  State<WalkingConnectionPage> createState() => _WalkingConnectionPageState();
}

class _WalkingConnectionPageState extends State<WalkingConnectionPage> {
  RoadRoute? _route;
  String? _error;
  bool _busy = false;
  DateTime? _lastRequest;

  // ==========================================
  // EXISTING ROUTING LOGIC
  // ==========================================

  Future<void> _calculate() async {
    if (_busy) return;

    if (_lastRequest != null &&
        DateTime.now().difference(_lastRequest!) < const Duration(seconds: 5)) {
      return;
    }

    if (widget.gpsTimestamp != null &&
        DateTime.now().difference(widget.gpsTimestamp!).abs() >
            const Duration(seconds: 30)) {
      setState(() {
        _route = null;
        _error =
            'Location snapshot expired. Go back and refresh your location.';
      });
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;

    setState(() {
      _busy = true;
      _route = null;
      _error = null;
      _lastRequest = DateTime.now();
    });

    try {
      final direct = const Distance().as(
        LengthUnit.Meter,
        widget.origin,
        widget.destination,
      );

      if (direct < 1) {
        throw const RoutingException(
          'The selected points are effectively identical.',
        );
      }

      final route = await RoutingService.getWalkingRoute(
        origin: widget.origin,
        destination: widget.destination,
      );

      if (!mounted) return;

      if (uid == null || FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const RoutingException('Account changed. Sign in again.');
      }

      if (route.distanceMeters <= 0 ||
          route.durationSeconds <= 0 ||
          route.distanceMeters > direct * 10 + 1000) {
        throw const RoutingException(
          'Unexpected route estimate. Try another connection.',
        );
      }

      setState(() => _route = route);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is RoutingException
              ? e.message
              : 'Unable to calculate walking connection.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ==========================================
  // CONNECTION HEADER
  // ==========================================

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: AppColors.accentYellow,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.directions_walk,
              color: AppColors.darkBlue,
              size: 30,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Walking Connection',
            style: TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Plan a walking connection between selected points.',
            style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.5),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // ORIGIN AND DESTINATION
  // ==========================================

  Widget _buildConnectionPoint({
    required IconData icon,
    required Color color,
    required String label,
    required String name,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConnectionCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your connection',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            _buildConnectionPoint(
              icon: Icons.trip_origin,
              color: const Color(0xFF2E7D32),
              label: 'WALKING ORIGIN',
              name: widget.originName,
            ),
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 5, bottom: 5),
              child: Container(width: 2, height: 25, color: AppColors.border),
            ),
            _buildConnectionPoint(
              icon: Icons.location_on_outlined,
              color: AppColors.secondaryRed,
              label: 'WALKING DESTINATION',
              name: widget.destinationName,
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // INFORMATION PANEL
  // ==========================================

  Widget _buildNotice({
    required IconData icon,
    required String title,
    required String message,
    bool warning = false,
    bool error = false,
  }) {
    final color = error
        ? AppColors.secondaryRed
        : warning
        ? const Color(0xFF92400E)
        : AppColors.primaryBlue;

    final background = error
        ? AppColors.secondaryRed.withValues(alpha: 0.07)
        : warning
        ? AppColors.warningLight
        : AppColors.lightBlue;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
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

  // ==========================================
  // ROUTE METRICS
  // ==========================================

  Widget _buildMetric({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primaryBlue.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primaryBlue),
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryBlue,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRouteSummary(RoadRoute route) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Walking route estimate',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildMetric(
                icon: Icons.route,
                label: 'Walking distance',
                value: route.formattedDistance,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetric(
                icon: Icons.schedule,
                label: 'Estimated time',
                value: route.formattedDuration,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ==========================================
  // ROUTE MAP PREVIEW
  // ==========================================

  Widget _buildRouteMap(RoadRoute route) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.map_outlined, color: AppColors.primaryBlue),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Walking route preview',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 350,
            child: FlutterMap(
              key: ObjectKey(route),
              options: MapOptions(
                initialCenter: widget.origin,
                initialZoom: 15,
                initialCameraFit: CameraFit.bounds(
                  bounds: LatLngBounds.fromPoints([
                    widget.origin,
                    widget.destination,
                    ...route.points,
                  ]),
                  padding: const EdgeInsets.all(35),
                  maxZoom: 17,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.travelpal.app',
                ),
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: route.points,
                      strokeWidth: 6,
                      color: AppColors.primaryBlue,
                      borderStrokeWidth: 2,
                      borderColor: Colors.white,
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: widget.origin,
                      width: 40,
                      height: 40,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF2E7D32),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: const Icon(
                          Icons.trip_origin,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                    Marker(
                      point: widget.destination,
                      width: 40,
                      height: 40,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.secondaryRed,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: const Icon(
                          Icons.location_on,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                  ],
                ),
                RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 18,
              runSpacing: 10,
              children: [
                _buildLegendItem(const Color(0xFF2E7D32), 'Origin'),
                _buildLegendItem(AppColors.secondaryRed, 'Destination'),
                _buildLegendItem(AppColors.primaryBlue, 'Walking route'),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Text(
              'Map: OpenStreetMap contributors\n'
              'Routing: HeiGIT/openrouteservice',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  // ==========================================
  // MAIN INTERFACE
  // ==========================================

  @override
  Widget build(BuildContext context) {
    final route = _route;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primaryBlue,
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.directions_walk, color: AppColors.accentYellow),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Walking Connection',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildHeader(),
                const SizedBox(height: 16),
                _buildConnectionCard(),
                const SizedBox(height: 16),
                _buildNotice(
                  icon: Icons.warning_amber_rounded,
                  title: 'Planning estimate only',
                  message:
                      'Recorded landmarks and pedestrian access '
                      'are not field verified. Follow local signs '
                      'and avoid restricted roads.',
                  warning: true,
                ),
                const SizedBox(height: 12),
                _buildNotice(
                  icon: Icons.privacy_tip_outlined,
                  title: 'Routing permission',
                  message:
                      'Calculating sends the selected coordinates '
                      "through TravelPal's backend to "
                      'HeiGIT/openrouteservice. Internet and '
                      'sign-in required.',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy ? null : _calculate,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accentYellow,
                    foregroundColor: AppColors.darkBlue,
                    minimumSize: const Size(0, 54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.directions_walk),
                  label: Text(
                    _busy ? 'Calculating...' : 'Calculate walking route',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  _buildNotice(
                    icon: Icons.error_outline,
                    title: 'Unable to calculate route',
                    message: _error!,
                    error: true,
                  ),
                ],
                if (route != null) ...[
                  const SizedBox(height: 24),
                  _buildRouteSummary(route),
                  const SizedBox(height: 16),
                  _buildRouteMap(route),
                  const SizedBox(height: 14),
                  _buildNotice(
                    icon: Icons.info_outline,
                    title: 'About this route',
                    message:
                        'Fixed-endpoint preview, not live '
                        'navigation or verified transfer guidance.',
                  ),
                ],
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
