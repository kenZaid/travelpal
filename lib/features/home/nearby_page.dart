import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../models/place.dart';
import '../../models/place_data.dart';
import '../places/place_details_page.dart';
import '../navigation/navigation_state.dart';

class NearbyPage extends StatefulWidget {
  const NearbyPage({super.key});
  @override
  State<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends State<NearbyPage> with WidgetsBindingObserver {
  Position? _position;
  double _radius = 5;
  bool _loading = false;
  bool _tracking = false;
  String? _error;
  bool _openingDetails = false;
  int _generation = 0;
  StreamSubscription<Position>? _subscription;
  Timer? _freshnessTimer;
  List<List<List<List<double>>>>? _boundary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _stop();
    }
  }

  bool _valid(Position p) {
    final age = DateTime.now().difference(p.timestamp);
    return p.latitude.isFinite && p.latitude.abs() <= 90 &&
        p.longitude.isFinite && p.longitude.abs() <= 180 &&
        p.accuracy.isFinite && p.accuracy > 0 && p.accuracy <= 50 &&
        !age.isNegative && age <= const Duration(seconds: 30);
  }

  Future<List<List<List<List<double>>>>> _loadBoundary() async {
    final json = jsonDecode(await rootBundle.loadString(
      'assets/maps/muntinlupa_boundary.geojson',
    )) as Map<String, dynamic>;
    final polygons = <List<List<List<double>>>>[];
    for (final feature in json['features'] as List) {
      final geometry = feature['geometry'];
      if (geometry == null) continue;
      final type = geometry['type'];
      if (type != 'Polygon' && type != 'MultiPolygon') continue;
      final raw = geometry['coordinates'] as List;
      for (final polygon in (type == 'Polygon' ? [raw] : raw)) {
        final rings = <List<List<double>>>[];
        for (final ring in polygon as List) {
          final points = <List<double>>[];
          for (final point in ring as List) {
            final x = (point[0] as num).toDouble();
            final y = (point[1] as num).toDouble();
            if (!x.isFinite || !y.isFinite || x.abs() > 180 || y.abs() > 90) {
              throw const FormatException('Invalid boundary coordinate');
            }
            points.add([x, y]);
          }
          if (points.length < 4 || points.first[0] != points.last[0] ||
              points.first[1] != points.last[1]) {
            throw const FormatException('Invalid boundary ring');
          }
          rings.add(points);
        }
        if (rings.isEmpty) throw const FormatException('Empty polygon');
        polygons.add(rings);
      }
    }
    if (polygons.isEmpty) throw const FormatException('Missing city boundary');
    return polygons;
  }

  bool _inRing(double lat, double lng, List<List<double>> ring) {
    var inside = false;
    for (int i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final a = ring[i];
      final b = ring[j];
      if ((a[1] > lat) != (b[1] > lat) &&
          lng < (b[0] - a[0]) * (lat - a[1]) / (b[1] - a[1]) + a[0]) {
        inside = !inside;
      }
    }
    return inside;
  }

  bool _insideCity(double lat, double lng) => _boundary?.any((polygon) =>
      _inRing(lat, lng, polygon.first) &&
      !polygon.skip(1).any((ring) => _inRing(lat, lng, ring))) ?? false;

  void _stop({String? message}) {
    _generation++;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    _freshnessTimer?.cancel();
    _freshnessTimer = null;
    if (mounted) {
      setState(() {
        _tracking = false;
        _loading = false;
        _position = null;
        _error = message;
      });
    }
  }

  Future<void> _locate() async {
    if (_loading || _tracking || _openingDetails) return;
    final generation = ++_generation;
    setState(() { _loading = true; _position = null; _error = null; });
    try {
      final boundary = _boundary ?? await _loadBoundary();
      if (!mounted || generation != _generation) return;
      _boundary = boundary;
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Enable location services first.');
      }
      if (!mounted || generation != _generation) return;
      var permission = await Geolocator.checkPermission();
      if (!mounted || generation != _generation) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted || generation != _generation) return;
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw StateError('Allow location access in your device or browser settings.');
      }
      setState(() { _tracking = true; _loading = false; });
      _subscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 0),
      ).listen((position) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _position = null;
          if (!_valid(position)) {
            _error = 'Waiting for a recent, accurate location (within 50 m).';
          } else if (!_insideCity(position.latitude, position.longitude)) {
            _error = 'Your estimated location is outside the Muntinlupa boundary.';
          } else {
            _position = position;
            _error = null;
          }
        });
      }, onError: (Object error) {
        if (mounted && generation == _generation) {
          _stop(message: 'Location tracking failed. Start tracking again.');
        }
      }, onDone: () {
        if (mounted && generation == _generation) {
          _stop(message: 'Location tracking ended. Start tracking again.');
        }
      });
      _freshnessTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (!mounted || generation != _generation) return;
        final p = _position;
        if (p != null && !_valid(p)) {
          setState(() {
            _position = null;
            _error = 'Location is stale. Waiting for a fresh GPS update.';
          });
        }
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        _stop(message: error is StateError ? error.message.toString() :
            'Unable to load city boundary or start location tracking.');
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _freshnessTimer?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _details(Place place) async {
    if (_openingDetails) return;
    _openingDetails = true;
    _stop();
    final before = NavigationState.destination.value;
    final tabBefore = NavigationState.tabIndex.value;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaceDetailsPage(place: place)));
    _openingDetails = false;
    if (!mounted) return;
    if (NavigationState.tabIndex.value == 1 && (tabBefore != 1 || NavigationState.destination.value != before)) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final position = _position;
    final results = <_NearbyResult>[];
    if (position != null) {
      for (final place in PlaceData.places) {
        if (!_insideCity(place.latitude, place.longitude)) continue;
        final distance = Geolocator.distanceBetween(position.latitude, position.longitude, place.latitude, place.longitude);
        if (distance <= _radius * 1000) {
          results.add(_NearbyResult(place, distance, Geolocator.bearingBetween(position.latitude, position.longitude, place.latitude, place.longitude)));
        }
      }
      results.sort((a,b) => a.distance.compareTo(b.distance));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Nearby Places')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Discover nearby destinations', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const Text('Distances are straight-line estimates, not road or walking routes.'),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _loading || _tracking ? () => _stop() : _locate, icon: Icon(_tracking || _loading ? Icons.stop : Icons.my_location), label: Text(_tracking || _loading ? 'Stop Tracking' : 'Start Live Tracking')),
        if (_tracking) const Text('Live tracking active • Waiting for device updates when needed.'),
        const Text('Discovery is limited to the bundled Muntinlupa boundary. Tracking stops when opening details or leaving the page.'),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 12),
        const Text('Search radius'),
        Wrap(spacing: 8, children: [for (final radius in [1.0,3.0,5.0,10.0]) ChoiceChip(label: Text('${radius.toInt()} km'), selected: _radius == radius, onSelected: (_) => setState(() => _radius = radius))]),
        if (position != null) ...[
          Text('Latest GPS fix: ${position.timestamp.toLocal()} • ±${position.accuracy.round()} m'),
          const Text('Updates automatically when the device supplies fresh GPS fixes. Radar is north-up, not a live compass.'),
          const SizedBox(height: 12),
          Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340), child: AspectRatio(aspectRatio: 1, child: CustomPaint(painter: _RadarPainter(results, _radius * 1000, Theme.of(context).colorScheme.primary))))),
          const Text('Blue center: your location • Green dots: destinations', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Text('${results.length} destinations within ${_radius.toInt()} km', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (results.isEmpty) const Text('No recorded destinations within this radius. Try a larger radius.'),
          for (final result in results) Card(child: ListTile(leading: const Icon(Icons.place), title: Text(result.place.name), subtitle: Text('${result.distance < 1000 ? '${result.distance.round()} m' : '${(result.distance / 1000).toStringAsFixed(2)} km'} away'), trailing: const Icon(Icons.chevron_right), onTap: () => _details(result.place))),
        ] else if (!_loading && !_tracking) const Text('Start live tracking to discover nearby recorded destinations.'),
      ]),
    );
  }
}

class _NearbyResult {
  final Place place;
  final double distance;
  final double bearing;
  const _NearbyResult(this.place, this.distance, this.bearing);
}

class _RadarPainter extends CustomPainter {
  final List<_NearbyResult> results;
  final double radius;
  final Color color;
  _RadarPainter(this.results, this.radius, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final extent = math.min(size.width, size.height) / 2 - 24;
    if (extent <= 0) return;
    final ring = Paint()..color = color.withValues(alpha: .35)..style = PaintingStyle.stroke;
    for (var i = 1; i <= 4; i++) { canvas.drawCircle(center, extent * i / 4, ring); }
    canvas.drawLine(center - Offset(extent, 0), center + Offset(extent, 0), ring);
    canvas.drawLine(center - Offset(0, extent), center + Offset(0, extent), ring);
    final label = TextPainter(text: TextSpan(text: 'N', style: TextStyle(color: color, fontWeight: FontWeight.bold)), textDirection: TextDirection.ltr)..layout();
    label.paint(canvas, Offset(center.dx - label.width / 2, center.dy - extent - 20));
    final dot = Paint()..color = Colors.green;
    for (final result in results) {
      final angle = result.bearing * math.pi / 180;
      final distance = result.distance / radius * extent;
      canvas.drawCircle(center + Offset(math.sin(angle) * distance, -math.cos(angle) * distance), 5, dot);
    }
    canvas.drawCircle(center, 7, Paint()..color = color);
  }
  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => true;
}