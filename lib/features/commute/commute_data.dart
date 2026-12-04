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
];