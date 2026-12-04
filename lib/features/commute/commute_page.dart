import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/connectivity_service.dart';

import 'package:geolocator/geolocator.dart';

import '../../core/theme/app_colors.dart';
import '../../transport_route.dart';
import '../../models/place_data.dart';
import '../../models/place.dart';

import 'package:latlong2/latlong.dart' hide Path;

import 'commute_data.dart';
import 'commute_stops_data.dart';
import '../navigation/navigation_page.dart';
import 'walking_connection_page.dart';

enum PassengerCategory { regular, student, senior, pwd }

class CommutePage extends StatefulWidget {
  final String? destinationName;
  final TransportType? initialTransport;

  const CommutePage({super.key, this.destinationName, this.initialTransport});

  @override
  State<CommutePage> createState() => _CommutePageState();
}

class _CommutePageState extends State<CommutePage> {
  TransportType _selectedType = TransportType.jeepney;
  String? _selectedRouteId;
  PassengerCategory _passengerCategory = PassengerCategory.regular;
  int _passengerCount = 1;
  String _manualFare = '';
  bool _applyDiscount = false;
  bool _showTouristDestinations = true;
  String? _selectedPlaceId;
  String? _boardingId;
  String? _dropId;
  Position? _originFix;
  bool _locating = false;
  String? _locationMessage;
  NetworkStatus _networkStatus = NetworkStatus.unknown;
  StreamSubscription<NetworkStatus>? _networkSubscription;
  int _networkRevision = 0;

  Future<void> _initializeConnectivity() async {
    final service = ConnectivityService.instance;
    _networkSubscription = service.statusStream.listen(
      (status) {
        _networkRevision++;
        if (mounted) setState(() => _networkStatus = status);
      },
      onError: (Object error) {
        _networkRevision++;
        if (mounted) setState(() => _networkStatus = NetworkStatus.unknown);
      },
    );
    final revision = _networkRevision;
    final status = await service.checkStatus();
    if (mounted && revision == _networkRevision) {
      setState(() => _networkStatus = status);
    }
  }

  @override
  void dispose() {
    _networkSubscription?.cancel();
    super.dispose();
  }

  Widget _buildLocalReferenceNotice() {
    final offline = _networkStatus == NetworkStatus.offline;
    return Card(
      child: ListTile(
        leading: Icon(
          offline ? Icons.wifi_off : Icons.info_outline,
          color: offline ? AppColors.secondaryRed : AppColors.primaryBlue,
        ),
        title: Text(
          offline ? 'Offline commute reference' : 'Local commute reference',
        ),
        subtitle: Text(
          offline
              ? 'Saved route descriptions, recorded landmarks and fare calculations remain available. Online routing is unavailable.'
              : 'Route descriptions and landmarks are bundled with the app. Confirm current service and fares locally.',
        ),
      ),
    );
  }

  Future<void> _useMyLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _originFix = null;
      _locationMessage = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Enable location services first.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('Allow location access to find nearby landmarks.');
      }
      final fix = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 25),
        ),
      );
      if (!fix.accuracy.isFinite ||
          fix.accuracy <= 0 ||
          fix.accuracy > 50 ||
          DateTime.now().difference(fix.timestamp).abs() >
              const Duration(seconds: 30)) {
        throw StateError(
          'Location is not recent or accurate enough. Try again.',
        );
      }
      if (!mounted) return;
      setState(() => _originFix = fix);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _locationMessage = e is StateError
            ? e.message.toString()
            : 'Unable to obtain location. Try again.',
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  double _landmarkDistance(CommuteStopData stop, LatLng point) =>
      const Distance().as(
        LengthUnit.Meter,
        point,
        LatLng(stop.latitude!, stop.longitude!),
      );

  CommuteStopData? _nearestLandmark(String routeId, LatLng point) {
    final stops = CommuteStopsData.forRoute(routeId).where((stop) {
      final lat = stop.latitude;
      final lng = stop.longitude;
      return lat != null &&
          lng != null &&
          lat.isFinite &&
          lng.isFinite &&
          lat.abs() <= 90 &&
          lng.abs() <= 180;
    }).toList();
    stops.sort(
      (a, b) =>
          _landmarkDistance(a, point).compareTo(_landmarkDistance(b, point)),
    );
    return stops.isEmpty ? null : stops.first;
  }

  String _distanceLabel(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(2)} km';

  Widget _buildLandmarkGuide(Place place, List<TransportRoute> routes) {
    final target = LatLng(place.latitude, place.longitude);
    final fix = _originFix;
    final origin = fix == null ? null : LatLng(fix.latitude, fix.longitude);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Location-based commute guide',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Distances are straight-line estimates, not walking routes. Recorded landmarks are not confirmed boarding or drop-off stops.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _locating ? null : _useMyLocation,
              icon: const Icon(Icons.my_location),
              label: Text(
                _locating ? 'Getting location...' : 'Use My Location',
              ),
            ),
            if (_locationMessage != null) Text(_locationMessage!),
            if (fix != null)
              Text(
                'Location snapshot: ${fix.timestamp.toLocal().toString().split('.').first} • accuracy ±${fix.accuracy.round()} m. Refresh if you move.',
              ),
            if (routes.isEmpty)
              Text(
                _selectedType == TransportType.tricycle
                    ? 'Ask at a local TODA terminal whether it serves your destination. Confirm the permitted route, drop-off and fare before boarding.'
                    : 'No recorded nearby connection. Ask locally for available jeepney services.',
              ),
            for (final route in routes) ...[
              const Divider(),
              Text(
                route.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              _buildLandmarkPair(route, target, origin),
            ],
          ],
        ),
      ),
    );
  }

  Widget _walkingLink(
    String from,
    LatLng origin,
    String to,
    LatLng destination, {
    DateTime? gpsTimestamp,
  }) {
    return OutlinedButton.icon(
      onPressed: _networkStatus == NetworkStatus.offline
          ? null
          : () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => WalkingConnectionPage(
                    originName: from,
                    origin: origin,
                    destinationName: to,
                    destination: destination,
                    gpsTimestamp: gpsTimestamp,
                  ),
                ),
              );
            },
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primaryBlue,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      icon: const Icon(Icons.directions_walk),
      label: Text('Walk: $from → $to'),
    );
  }

  Widget _buildLandmarkPair(
    TransportRoute route,
    LatLng target,
    LatLng? origin,
  ) {
    final drop = _nearestLandmark(route.id, target);
    final board = origin == null ? null : _nearestLandmark(route.id, origin);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (board != null && origin != null)
          Text(
            'Nearest recorded origin landmark: ${board.name} (${_distanceLabel(_landmarkDistance(board, origin))})',
          ),
        if (drop != null)
          Text(
            'Nearest recorded destination landmark: ${drop.name} (${_distanceLabel(_landmarkDistance(drop, target))})',
          ),
        if (board != null && drop != null && board.sequence >= drop.sequence)
          const Text(
            'The listed forward stop order does not support this pair. Reverse service or a different connection must be confirmed.',
          )
        else if (board != null && drop != null)
          const Text(
            'Possible forward connection only. Confirm service direction and safe boarding and drop-off with the driver.',
          ),
        if (board != null && !board.hasVerifiedCoordinates ||
            drop != null && !drop.hasVerifiedCoordinates)
          const Text('Landmark verification pending.'),
        if (board != null &&
            origin != null &&
            _originFix != null &&
            DateTime.now().difference(_originFix!.timestamp).abs() <=
                const Duration(seconds: 30))
          _walkingLink(
            'Location snapshot',
            origin,
            board.name,
            LatLng(board.latitude!, board.longitude!),
            gpsTimestamp: _originFix!.timestamp,
          ),
        if (drop != null)
          _walkingLink(
            drop.name,
            LatLng(drop.latitude!, drop.longitude!),
            'Selected destination',
            target,
          ),
        if (origin == null)
          const Text('Use My Location to compare origin landmarks.'),
      ],
    );
  }

  // A nearby stop is only a possible connection, not proof of service.
  static const double _nearbyStopMeters = 400;

  @override
  void initState() {
    super.initState();
    unawaited(_initializeConnectivity());
    _selectedType = widget.initialTransport ?? TransportType.jeepney;
    if (widget.destinationName != null) {
      _showTouristDestinations = true;
      for (final place in PlaceData.places) {
        if (place.name == widget.destinationName) {
          _selectedPlaceId = place.id;
          break;
        }
      }
    }
  }

  List<TransportRoute> _possibleRoutesFor(Place place) {
    const distance = Distance();
    final destination = LatLng(place.latitude, place.longitude);
    return commuteRoutes.where((route) {
      if (route.type != _selectedType) return false;
      return CommuteStopsData.forRoute(route.id).any((stop) {
            final lat = stop.latitude;
            final lng = stop.longitude;
            if (lat == null || lng == null) return false;
            return distance.as(
                  LengthUnit.Meter,
                  destination,
                  LatLng(lat, lng),
                ) <=
                _nearbyStopMeters;
          }) ||
          route.stops.any(
            (stop) =>
                distance.as(
                  LengthUnit.Meter,
                  destination,
                  LatLng(stop.latitude, stop.longitude),
                ) <=
                _nearbyStopMeters,
          );
    }).toList();
  }

  String _typeLabel(TransportType type) =>
      type == TransportType.jeepney ? 'Jeepney' : 'Tricycle';

  IconData _typeIcon(TransportType type) => type == TransportType.jeepney
      ? Icons.directions_bus
      : Icons.electric_rickshaw;

  String _categoryLabel(PassengerCategory category) {
    switch (category) {
      case PassengerCategory.regular:
        return 'Regular';
      case PassengerCategory.student:
        return 'Student';
      case PassengerCategory.senior:
        return 'Senior Citizen';
      case PassengerCategory.pwd:
        return 'PWD';
    }
  }

  String _money(double value) => '₱${value.toStringAsFixed(2)}';

  String _fareText(TransportRoute route) {
    final min = route.fareMin;
    final max = route.fareMax;
    if (min == null && max == null) return 'Fare: Not yet verified';
    if (min != null && max != null && min != max) {
      return 'Fare: ${_money(min)} – ${_money(max)}';
    }
    return 'Fare: ${_money(min ?? max!)}';
  }

  @override
  Widget build(BuildContext context) {
    final routes = commuteRoutes
        .where((route) => route.type == _selectedType)
        .toList();
    final selectedRoutes = routes
        .where((route) => route.id == _selectedRouteId)
        .toList();
    final selectedRoute = selectedRoutes.isEmpty ? null : selectedRoutes.first;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primaryBlue,
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.directions_bus_outlined, color: AppColors.accentYellow),
            SizedBox(width: 10),
            Text(
              'Commute Guide',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildCommuteHero(),
            const SizedBox(height: 12),
            _buildLocalReferenceNotice(),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _buildGuideTab(
                    label: 'General Routes',
                    icon: Icons.directions_bus_outlined,
                    selected: !_showTouristDestinations,
                    onTap: () =>
                        setState(() => _showTouristDestinations = false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildGuideTab(
                    label: 'Tourist Destinations',
                    icon: Icons.place_outlined,
                    selected: _showTouristDestinations,
                    onTap: () =>
                        setState(() => _showTouristDestinations = true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            if (_showTouristDestinations)
              _buildTouristGuide()
            else ...[
              const Text(
                'Choose your transportation',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _buildTransportOption(TransportType.jeepney)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildTransportOption(TransportType.tricycle),
                  ),
                ],
              ),
              if (_selectedType == TransportType.tricycle) ...[
                const SizedBox(height: 16),
                _buildTricycleFareCard(),
              ],
              const SizedBox(height: 24),
              _buildFareCalculator(routes, selectedRoute),
              _buildSegmentPlanner(selectedRoute),
              _buildTransferReference(),
              _buildWalkingTransferPlanner(),
              const SizedBox(height: 28),
              const Text(
                'Available routes',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              if (routes.isEmpty)
                _buildEmptyState()
              else
                ...routes.map(_buildRouteCard),
              const SizedBox(height: 8),
              const Text(
                'Fares are estimates and may change. Always confirm with '
                'the driver and check the posted fare matrix.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCommuteHero() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(30),
            ),
            child: const Text(
              'EXPLORE MUNTINLUPA',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Icon(
            Icons.directions_bus_filled_outlined,
            size: 42,
            color: AppColors.accentYellow,
          ),
          const SizedBox(height: 12),
          const Text(
            'Plan your commute',
            style: TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Explore local transport routes, plan connections, '
            'and estimate your travel budget.',
            style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildFareResult({
    required String oneWay,
    required String roundTrip,
    required String source,
    required String passengerSummary,
    required bool discounted,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: AppColors.accentYellow,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'ESTIMATED TRAVEL BUDGET',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'One-way group budget',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            oneWay,
            style: const TextStyle(
              color: AppColors.accentYellow,
              fontSize: 32,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          const Divider(color: Colors.white24),
          const SizedBox(height: 10),
          const Text(
            'Round-trip group budget',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            roundTrip,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Text(
            'Assumes the same fare both ways.',
            style: TextStyle(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  passengerSummary,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                if (discounted) ...[
                  const SizedBox(height: 6),
                  const Text(
                    '20% discount assumed',
                    style: TextStyle(
                      color: AppColors.accentYellow,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'Source: $source',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentPlanner(TransportRoute? route) {
    if (route == null) return const SizedBox.shrink();
    final stops = CommuteStopsData.forRoute(route.id);
    final boardMatches = stops.where((s) => s.id == _boardingId);
    final board = boardMatches.isEmpty ? null : boardMatches.first;
    final dropMatches = stops.where((s) => s.id == _dropId);
    final drop = dropMatches.isEmpty ? null : dropMatches.first;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Boarding and drop-off planner',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Text(
              'Recorded landmarks only. Confirm safe stops and current service with the operator.',
            ),
            const SizedBox(height: 12),
            if (stops.isEmpty)
              const Text(
                'No recorded stop sequence for this reference. Ask the operator for boarding and drop-off locations.',
              )
            else ...[
              DropdownButtonFormField<String>(
                key: ValueKey('board-${route.id}'),
                initialValue: board?.id,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Origin / boarding landmark',
                  border: OutlineInputBorder(),
                ),
                items: stops
                    .map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(s.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (id) => setState(() => _boardingId = id),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('drop-${route.id}'),
                initialValue: drop?.id,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Destination / drop-off landmark',
                  border: OutlineInputBorder(),
                ),
                items: stops
                    .map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(s.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (id) => setState(() => _dropId = id),
              ),
              if (board != null && drop != null) ...[
                const SizedBox(height: 12),
                if (board.sequence >= drop.sequence)
                  const Text(
                    'This pair is not supported by the recorded forward sequence. Confirm reverse service or select another pair.',
                  )
                else ...[
                  const Text(
                    'Possible forward connection (unverified)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final stop in stops.where(
                    (s) =>
                        s.sequence >= board.sequence &&
                        s.sequence <= drop.sequence,
                  ))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Text('${stop.sequence}'),
                      title: Text(stop.name),
                      subtitle: Text(
                        stop.id == board.id
                            ? 'Possible boarding landmark'
                            : stop.id == drop.id
                            ? 'Possible drop-off landmark'
                            : 'Intermediate landmark',
                      ),
                    ),
                  const Text(
                    'No verified walking connection or segment fare. Enter the fare quoted for your selected segment.',
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  String? _walkFromId;
  String? _walkToId;
  Widget _buildWalkingTransferPlanner() {
    final stops = CommuteStopsData.stops
        .where(
          (s) =>
              s.latitude != null &&
              s.longitude != null &&
              s.latitude!.isFinite &&
              s.longitude!.isFinite &&
              s.latitude!.abs() <= 90 &&
              s.longitude!.abs() <= 180,
        )
        .toList();
    final from = stops.where((s) => s.id == _walkFromId).firstOrNull;
    final to = stops.where((s) => s.id == _walkToId).firstOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Walking between landmarks',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Text(
              'Select two recorded landmarks. This does not confirm an authorized transport transfer.',
            ),
            DropdownButtonFormField<String>(
              initialValue: from?.id,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Walking origin'),
              items: stops
                  .map(
                    (s) => DropdownMenuItem(
                      value: s.id,
                      child: Text(s.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (id) => setState(() => _walkFromId = id),
            ),
            DropdownButtonFormField<String>(
              initialValue: to?.id,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Walking destination',
              ),
              items: stops
                  .map(
                    (s) => DropdownMenuItem(
                      value: s.id,
                      child: Text(s.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (id) => setState(() => _walkToId = id),
            ),
            if (from != null && to != null && from.id != to.id)
              _walkingLink(
                from.name,
                LatLng(from.latitude!, from.longitude!),
                to.name,
                LatLng(to.latitude!, to.longitude!),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransferReference() => const Card(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Transfer reference',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('VTX, Alabang'),
            subtitle: Text(
              'Recorded Route 411 origin. Ask terminal staff about onward services.',
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('SM Center Muntinlupa'),
            subtitle: Text(
              'Recorded Route 411 landmark. Confirm any onward connection locally.',
            ),
          ),
          Text(
            'These are reference locations, not verified transfers. No automatic multi-leg route is available.',
          ),
        ],
      ),
    ),
  );

  Widget _buildGuideTab({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? AppColors.primaryBlue : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          child: Column(
            children: [
              Icon(
                icon,
                color: selected
                    ? AppColors.accentYellow
                    : AppColors.primaryBlue,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTouristGuide() {
    final selected = PlaceData.places.where(
      (place) => place.id == _selectedPlaceId,
    );
    final Place? place = selected.isEmpty ? null : selected.first;
    final possibleRoutes = place == null
        ? <TransportRoute>[]
        : _possibleRoutesFor(place);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Where are you going?',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: AppColors.primaryBlue,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Select a place to check nearby route landmarks.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 18),
        DropdownButtonFormField<String>(
          key: const ValueKey('tourist-destination-dropdown'),
          initialValue: _selectedPlaceId,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Tourist destination',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.place_outlined),
          ),
          hint: const Text('Select a destination'),
          items: PlaceData.places.map((place) {
            return DropdownMenuItem<String>(
              value: place.id,
              child: Text(place.name, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
          onChanged: (id) => setState(() {
            _selectedPlaceId = id;
            _selectedRouteId = null;
            _boardingId = null;
            _dropId = null;
            _manualFare = '';
          }),
        ),
        const SizedBox(height: 16),
        if (place == null)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text('Select a destination to see its commute guide.'),
            ),
          )
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        color: AppColors.primaryBlue,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          place.name,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _buildTransportOption(TransportType.jeepney)),
              const SizedBox(width: 12),
              Expanded(child: _buildTransportOption(TransportType.tricycle)),
            ],
          ),
          const SizedBox(height: 12),
          _buildLandmarkGuide(place, possibleRoutes),
          const SizedBox(height: 16),
          const Text(
            'Public transport connections',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (possibleRoutes.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No nearby route match',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'No recorded landmark for this transport type is within 400 m. '
                      'This does not mean transport is unavailable. Ask locally.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            const Text(
              'Nearby landmarks only. Confirm boarding and drop-off with the driver.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            ...possibleRoutes.map(_buildRouteCard),
          ],
          const SizedBox(height: 16),
          _buildFareCalculator(possibleRoutes, null),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _networkStatus == NetworkStatus.offline
                  ? null
                  : () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => NavigationPage(destination: place),
                        ),
                      );
                    },
              icon: const Icon(Icons.navigation_outlined),
              label: const Text('Open Destination Map'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'General road guidance only, not a verified public transport route. Follow safe, accessible roads '
            'and confirm public transport directions locally.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }

  Widget _buildFareCalculator(
    List<TransportRoute> routes,
    TransportRoute? selectedRoute,
  ) {
    final matches = routes.where((r) => r.id == _selectedRouteId);
    final route = matches.isEmpty ? null : matches.first;
    final fareRoute = selectedRoute ?? route;
    final manual = double.tryParse(_manualFare.trim());
    final manualEntered = _manualFare.trim().isNotEmpty;
    final manualValid =
        manual != null && manual.isFinite && manual > 0 && manual <= 100000;
    final rawMin = manualEntered
        ? (manualValid ? manual : null)
        : fareRoute?.fareMin ?? fareRoute?.fareMax;
    final rawMax = manualEntered
        ? (manualValid ? manual : null)
        : fareRoute?.fareMax ?? fareRoute?.fareMin;
    final discountRate =
        _passengerCategory != PassengerCategory.regular && _applyDiscount
        ? 0.20
        : 0.0;
    final hasFare = rawMin != null && rawMax != null;
    final minTotal = rawMin == null
        ? null
        : rawMin * (1 - discountRate) * _passengerCount;
    final maxTotal = rawMax == null
        ? null
        : rawMax * (1 - discountRate) * _passengerCount;
    String range(double low, double high) =>
        low == high ? _money(low) : '${_money(low)} – ${_money(high)}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.calculate_outlined,
                  color: AppColors.primaryBlue,
                  size: 30,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Fare Estimation',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Select a route or enter the regular one-way fare per passenger. Manual input overrides route data.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              key: ValueKey(
                'fare-route-${_selectedType.name}-$_showTouristDestinations-${_selectedPlaceId ?? ""}',
              ),
              initialValue: routes.any((r) => r.id == _selectedRouteId)
                  ? _selectedRouteId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Origin → Destination',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.route),
              ),
              hint: Text(
                routes.isEmpty ? 'No routes available' : 'Select route',
              ),
              items: routes
                  .map(
                    (route) => DropdownMenuItem<String>(
                      value: route.id,
                      child: Text(
                        '${route.origin} → ${route.destination}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: routes.isEmpty
                  ? null
                  : (id) => setState(() => _selectedRouteId = id),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: ValueKey(
                'manual-fare-${_selectedType.name}-${_selectedPlaceId ?? ""}',
              ),
              initialValue: _manualFare,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Regular one-way fare per passenger',
                prefixText: '₱ ',
                border: const OutlineInputBorder(),
                helperText: 'Optional user-entered estimate',
                errorText: manualEntered && !manualValid
                    ? 'Enter a valid amount from above 0 to 100000.'
                    : null,
              ),
              onChanged: (value) => setState(() => _manualFare = value),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<PassengerCategory>(
              initialValue: _passengerCategory,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Passenger category',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person_outline),
              ),
              items: PassengerCategory.values
                  .map(
                    (category) => DropdownMenuItem(
                      value: category,
                      child: Text(_categoryLabel(category)),
                    ),
                  )
                  .toList(),
              onChanged: (category) {
                if (category != null) {
                  setState(() {
                    _passengerCategory = category;
                    _applyDiscount = false;
                  });
                }
              },
            ),
            if (_passengerCategory != PassengerCategory.regular)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Apply 20% discount'),
                subtitle: const Text(
                  'Only if eligible and applicable to this fare.',
                ),
                value: _applyDiscount,
                onChanged: (value) =>
                    setState(() => _applyDiscount = value ?? false),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Number of passengers',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove passenger',
                  onPressed: _passengerCount > 1
                      ? () => setState(() => _passengerCount--)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text(
                  '$_passengerCount',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                IconButton(
                  tooltip: 'Add passenger',
                  onPressed: _passengerCount < 20
                      ? () => setState(() => _passengerCount++)
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            const Divider(height: 24),
            if (!hasFare)
              const Text(
                'No usable fare available. Enter a regular one-way fare to calculate your budget.',
              )
            else ...[
              _buildFareResult(
                oneWay: range(minTotal!, maxTotal!),
                roundTrip: range(minTotal * 2, maxTotal * 2),
                source: manualEntered
                    ? 'User-entered estimate'
                    : 'Recorded route fare; confirm locally',
                passengerSummary:
                    '${_categoryLabel(_passengerCategory)} - $_passengerCount passenger(s)',
                discounted: discountRate > 0,
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Estimate only. Discount eligibility and applicable fare '
              'rules must be confirmed with the operator. '
              'For mixed passenger categories, calculate separately.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTricycleFareCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.info_outline, color: AppColors.primaryBlue),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tricycle Fare Guide',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              '₱12.00',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryBlue,
              ),
            ),
            const Text(
              'Reference regular fare from existing app data '
              '(verify current ordinance and TODA matrix)',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const Divider(height: 24),
            const Text(
              'Important fare information',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              '• Route-specific fares may differ based on the official '
              'TODA fare matrix.\n'
              '• Eligible students, senior citizens, and persons with '
              'disabilities may receive a 20% discount under applicable rules.\n'
              '• Special-trip fares depend on the route and applicable fare rules.\n'
              '• Check the fare matrix posted at the terminal or inside '
              'the tricycle.',
              style: TextStyle(color: AppColors.textSecondary, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(
              _typeIcon(_selectedType),
              size: 48,
              color: AppColors.primaryBlue,
            ),
            const SizedBox(height: 12),
            Text(
              '${_typeLabel(_selectedType)} routes',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Route information is being prepared.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteCard(TransportRoute route) {
    final landmarks = CommuteStopsData.forRoute(route.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.primaryBlue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    _typeIcon(route.type),
                    color: AppColors.primaryBlue,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    route.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('${route.origin}  →  ${route.destination}'),
            const SizedBox(height: 8),
            Text(
              _fareText(route),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textSecondary,
              ),
            ),
            const Divider(height: 24),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Route details'),
              children: [Text(route.instructions)],
            ),
            if (landmarks.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Recorded landmarks (offline reference)'),
                children: [
                  const Text(
                    'Listed forward order only. Confirm service direction and safe boarding or drop-off locally.',
                  ),
                  for (final stop in landmarks)
                    ListTile(
                      dense: true,
                      leading: Text('${stop.sequence}'),
                      title: Text(stop.name),
                      subtitle: Text(
                        stop.hasVerifiedCoordinates
                            ? 'Coordinates verified; service not confirmed'
                            : 'Landmark verification pending',
                      ),
                    ),
                ],
              ),
            if (route.stops.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Stops',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              ...route.stops.map(
                (stop) => Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('• ${stop.name}'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTransportOption(TransportType type) {
    final isSelected = _selectedType == type;
    return Card(
      color: isSelected ? AppColors.primaryBlue : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isSelected ? AppColors.primaryBlue : AppColors.border,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            _selectedType = type;
            _selectedRouteId = null;
            _boardingId = null;
            _dropId = null;
            _manualFare = '';
            _applyDiscount = false;
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
          child: Column(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.accentYellow
                      : AppColors.primaryBlue.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  _typeIcon(type),
                  size: 34,
                  color: AppColors.primaryBlue,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _typeLabel(type),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isSelected ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
