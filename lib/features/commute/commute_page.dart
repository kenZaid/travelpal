import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../transport_route.dart';
import '../../models/place_data.dart';
import '../../models/place.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'commute_data.dart';
import 'commute_stops_data.dart';
import '../navigation/navigation_page.dart';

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
  bool _showTouristDestinations = true;
  String? _selectedPlaceId;

  // A nearby stop is only a possible connection, not proof of service.
  static const double _nearbyStopMeters = 400;

  @override
  void initState() {
    super.initState();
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
        return distance.as(LengthUnit.Meter, destination,
            LatLng(lat, lng)) <= _nearbyStopMeters;
      }) || route.stops.any((stop) => distance.as(
          LengthUnit.Meter, destination,
          LatLng(stop.latitude, stop.longitude)) <= _nearbyStopMeters);
    }).toList();
  }

  String _typeLabel(TransportType type) =>
      type == TransportType.jeepney ? 'Jeepney' : 'Tricycle';

  IconData _typeIcon(TransportType type) =>
      type == TransportType.jeepney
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
      appBar: AppBar(title: const Text('Commute Guide')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Plan your commute',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryBlue,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Choose your destination or browse public transport routes.',
              style: TextStyle(fontSize: 16, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _buildGuideTab(
                    label: 'General Routes',
                    icon: Icons.directions_bus_outlined,
                    selected: !_showTouristDestinations,
                    onTap: () => setState(() => _showTouristDestinations = false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildGuideTab(
                    label: 'Tourist Destinations',
                    icon: Icons.place_outlined,
                    selected: _showTouristDestinations,
                    onTap: () => setState(() => _showTouristDestinations = true),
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
                Expanded(child: _buildTransportOption(TransportType.tricycle)),
              ],
            ),
            if (_selectedType == TransportType.tricycle) ...[
              const SizedBox(height: 16),
              _buildTricycleFareCard(),
            ],
            const SizedBox(height: 24),
            _buildFareCalculator(routes, selectedRoute),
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

  Widget _buildGuideTab({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected
          ? AppColors.primaryBlue.withValues(alpha: 0.12)
          : Theme.of(context).cardColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          child: Column(
            children: [
              Icon(icon, color: AppColors.primaryBlue),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? AppColors.primaryBlue : null,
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
          onChanged: (id) => setState(() => _selectedPlaceId = id),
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
                      const Icon(Icons.location_on_outlined,
                          color: AppColors.primaryBlue),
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
          Row(children: [
            Expanded(child: _buildTransportOption(TransportType.jeepney)),
            const SizedBox(width: 12),
            Expanded(child: _buildTransportOption(TransportType.tricycle)),
          ]),
          const SizedBox(height: 12),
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
          const Text(
            'Fare information',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Destination-specific fares are not verified. Use General Routes '
            'for available fare estimates.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => NavigationPage(destination: place),
                  ),
                );
              },
              icon: const Icon(Icons.navigation_outlined),
              label: const Text('Start Navigation'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Direct destination guidance only. Follow safe, accessible roads '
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
    final discountRate = _passengerCategory == PassengerCategory.regular
        ? 0.0
        : 0.20;
    final rawMin = selectedRoute?.fareMin ?? selectedRoute?.fareMax;
    final rawMax = selectedRoute?.fareMax ?? selectedRoute?.fareMin;
    final hasFare = rawMin != null && rawMax != null;
    final minTotal = hasFare
        ? rawMin * (1 - discountRate) * _passengerCount
        : null;
    final maxTotal = hasFare
        ? rawMax * (1 - discountRate) * _passengerCount
        : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.calculate_outlined, color: AppColors.primaryBlue),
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
              'Select an available route to estimate the total fare.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              key: ValueKey(_selectedType),
              initialValue: routes.any((r) => r.id == _selectedRouteId)
                  ? _selectedRouteId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Origin → Destination',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.route),
              ),
              hint: Text(routes.isEmpty ? 'No routes available' : 'Select route'),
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
                  setState(() => _passengerCategory = category);
                }
              },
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
                Text('$_passengerCount',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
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
            if (selectedRoute == null)
              const Text('Select a route to view its fare estimate.')
            else if (!hasFare) ...[
              const Text(
                'Fare not yet verified',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryBlue,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'This route does not have a verified fare in the app yet. '
                'Please ask the driver or check the official fare matrix. '
                'A total cannot be calculated until a fare is available.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ] else ...[
              const Text(
                'Estimated total fare',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 4),
              Text(
                minTotal == maxTotal
                    ? _money(minTotal!)
                    : '${_money(minTotal!)} – ${_money(maxTotal!)}',
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryBlue,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${_categoryLabel(_passengerCategory)} • '
                '$_passengerCount passenger${_passengerCount == 1 ? '' : 's'}'
                '${discountRate > 0 ? ' • 20% discount applied' : ''}',
                style: const TextStyle(color: AppColors.textSecondary),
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
            const Text('Important fare information',
                style: TextStyle(fontWeight: FontWeight.bold)),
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
            Icon(_typeIcon(_selectedType),
                size: 48, color: AppColors.primaryBlue),
            const SizedBox(height: 12),
            Text(
              '${_typeLabel(_selectedType)} routes',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text('Route information is being prepared.',
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteCard(TransportRoute route) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_typeIcon(route.type), color: AppColors.primaryBlue),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    route.name,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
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
                  color: AppColors.textSecondary),
            ),
            const Divider(height: 24),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Route details'),
              children: [Text(route.instructions)],
            ),
            if (route.stops.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Stops',
                  style: TextStyle(fontWeight: FontWeight.bold)),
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
      color: isSelected
          ? AppColors.primaryBlue.withValues(alpha: 0.12)
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            _selectedType = type;
            _selectedRouteId = null;
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
          child: Column(
            children: [
              Icon(_typeIcon(type), size: 36, color: AppColors.primaryBlue),
              const SizedBox(height: 8),
              Text(
                _typeLabel(type),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isSelected ? AppColors.primaryBlue : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}