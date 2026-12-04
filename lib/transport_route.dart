
enum TransportType {
  jeepney,
  tricycle,
}

class TransportRoute {
  final String id;
  final String name;
  final TransportType type;

  final String origin;
  final String destination;

  final List<RouteStop> stops;

  // Fare is in Philippine pesos.
  // Null means the fare has not been verified yet.
  final double? fareMin;
  final double? fareMax;

  final String instructions;

  const TransportRoute({
    required this.id,
    required this.name,
    required this.type,
    required this.origin,
    required this.destination,
    required this.stops,
    this.fareMin,
    this.fareMax,
    required this.instructions,
  });
}

class RouteStop {
  final String name;
  final double latitude;
  final double longitude;

  const RouteStop({
    required this.name,
    required this.latitude,
    required this.longitude,
  });
}
