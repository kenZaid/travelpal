import '../../transport_route.dart';

// TravelPal commuting routes.
// RouteStop entries require verified stop coordinates before being used for
// proximity-based destination matching. Do not add guessed coordinates.
const List<TransportRoute> commuteRoutes = [
  TransportRoute(
    id: 'jeepney-411-alabang-tunasan',
    name: 'Modern Jeepney 411 — Alabang to Tunasan',
    type: TransportType.jeepney,
    origin: 'VTX Arrivals, Alabang',
    destination: 'Villa Carolina I, Tunasan',
    stops: [],
    fareMin: null,
    fareMax: null,
    instructions:
        '1. Go to VTX Arrivals in Alabang and look for Modern Jeepney '
        'Route 411 bound for Tunasan / Villa Carolina I. '
        '2. Before boarding, confirm the destination sign and ask the '
        'driver whether the vehicle passes your intended drop-off point. '
        '3. Published route listings mention these points along the '
        'Alabang–Tunasan corridor: Super 8 Bayanan, Nav\'s Building / '
        'Summitville, Puregold Putatan / Landbank Putatan, Poblacion '
        'Intersection, Muntinlupa City Hall of Justice, SM Center '
        'Muntinlupa, Tunasan Intersection, and Villa Carolina I. '
        'These are selected listed points, not a complete or '
        'GPS-verified stop sequence. '
        '4. Tell the driver your destination and confirm where it is '
        'safe and permitted to get off. '
        '5. The current fare is not yet verified. Ask the driver or '
        'check the applicable official fare matrix before paying. '
        'TravelPal does not yet provide a verified walking connection '
        'from this route to a specific tourist destination.',
  ),
  TransportRoute(
    id: 't433',
    name: 'Jeepney T433 (reference)',
    type: TransportType.jeepney,
    origin: 'Alabang',
    destination: 'Sucat via Cupang',
    stops: [],
    instructions: 'Unverified directory reference. Current service, terminal, permitted route, stops and fare must be confirmed locally. Not a navigation recommendation.',
  ),
  TransportRoute(
    id: 't409',
    name: 'Jeepney T409 (reference)',
    type: TransportType.jeepney,
    origin: 'Alabang',
    destination: 'Katarungan Village',
    stops: [],
    instructions: 'Unverified directory reference. Current service, terminal, permitted route, stops and fare must be confirmed locally. Not a navigation recommendation.',
  ),
  TransportRoute(
    id: '410',
    name: 'Jeepney 410 (reference)',
    type: TransportType.jeepney,
    origin: 'Alabang',
    destination: 'Buencamino',
    stops: [],
    instructions: 'Unverified directory reference. Current service, terminal, permitted route, stops and fare must be confirmed locally. Not a navigation recommendation.',
  ),
  TransportRoute(
    id: 'tricycle-cupang',
    name: 'Alabang Proper / Cupang (historical reference)',
    type: TransportType.tricycle,
    origin: 'Alabang Proper',
    destination: 'Cupang',
    stops: [],
    instructions: 'Unverified directory reference. Current service, terminal, permitted route, stops and fare must be confirmed locally. Not a navigation recommendation.',
  ),
  TransportRoute(
    id: 'tricycle-rizal',
    name: 'Rizal Village (historical reference)',
    type: TransportType.tricycle,
    origin: 'Rizal Village',
    destination: 'Local service area — confirm locally',
    stops: [],
    instructions: 'Unverified directory reference. Current service, terminal, permitted route, stops and fare must be confirmed locally. Not a navigation recommendation.',
  ),
  TransportRoute(
    id: 'tricycle-san-jose',
    name: 'San Jose Village (historical reference)',
    type: TransportType.tricycle,
    origin: 'San Jose Village',
    destination: 'Local service area — confirm locally',
    stops: [],
    instructions: 'Unverified directory reference. Current service, terminal, permitted route, stops and fare must be confirmed locally. Not a navigation recommendation.',
  ),
];