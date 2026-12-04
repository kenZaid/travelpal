
enum StopVerificationStatus {
  pending,
  verified,
}

class CommuteStopData {
  final String id;
  final String name;
  final String routeId;
  final int sequence;
  final double? latitude;
  final double? longitude;
  final StopVerificationStatus verificationStatus;
  final String? source;

  const CommuteStopData({
    required this.id,
    required this.name,
    required this.routeId,
    required this.sequence,
    this.latitude,
    this.longitude,
    this.verificationStatus = StopVerificationStatus.pending,
    this.source,
  });

  bool get hasVerifiedCoordinates =>
      verificationStatus == StopVerificationStatus.verified &&
      latitude != null &&
      longitude != null &&
      latitude! >= -90 &&
      latitude! <= 90 &&
      longitude! >= -180 &&
      longitude! <= 180;
}

class CommuteStopsData {
  static const String route411Id =
      'jeepney-411-alabang-tunasan';

  static const List<CommuteStopData> stops = [
    // =====================================================
    // STOP 1 - VTX TERMINAL
    // =====================================================
    CommuteStopData(
      id: '411_vtx',
      name: 'VTX, Alabang',
      routeId: route411Id,
      sequence: 1,
      latitude: 14.41572631041233,
      longitude: 121.04628349548608,
      verificationStatus: StopVerificationStatus.pending,
      source: 'User-provided Google Maps VTX Terminal pin: '
          'https://maps.app.goo.gl/393zwJzFLDwEMXGk8',
    ),

    // =====================================================
    // STOP 2 - SUPER 8 BAYANAN
    // =====================================================
    CommuteStopData(
      id: '411_super8_bayanan',
      name: 'Super 8 Bayanan',
      routeId: route411Id,
      sequence: 2,
      latitude: 14.409452560045365,
      longitude: 121.04723355346893,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 3 - SUMMITVILLE
    // =====================================================
    CommuteStopData(
      id: '411_summitville',
      name: 'Summitville',
      routeId: route411Id,
      sequence: 3,
      latitude: 14.404927059046322,
      longitude: 121.04680332058403,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 4 - INC LOKAL NG PUTATAN
    // =====================================================
    CommuteStopData(
      id: '411_inc_putatan',
      name: 'INC Lokal ng Putatan',
      routeId: route411Id,
      sequence: 4,
      latitude: 14.403172299948931,
      longitude: 121.04697938911661,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 5 - PUREGOLD PUTATAN
    // =====================================================
    CommuteStopData(
      id: '411_puregold_putatan',
      name: 'Puregold Putatan',
      routeId: route411Id,
      sequence: 5,
      latitude: 14.398314514956517,
      longitude: 121.04637579194821,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 6 - AGRO HOMES
    // =====================================================
    CommuteStopData(
      id: '411_agro_homes',
      name: 'Agro Homes',
      routeId: route411Id,
      sequence: 6,
      latitude: 14.397161001492396,
      longitude: 121.0449389598159,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 7 - LANDBANK PUTATAN
    // =====================================================
    CommuteStopData(
      id: '411_landbank_putatan',
      name: 'Landbank Putatan',
      routeId: route411Id,
      sequence: 7,
      latitude: 14.394329802972045,
      longitude: 121.04458692520903,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 8 - COUNTRY HOMES
    // =====================================================
    CommuteStopData(
      id: '411_country_homes',
      name: 'Country Homes',
      routeId: route411Id,
      sequence: 8,
      latitude: 14.390465607208144,
      longitude: 121.04294334029655,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 9 - POBLACION INTERSECTION
    // =====================================================
    CommuteStopData(
      id: '411_poblacion',
      name: 'Poblacion Intersection',
      routeId: route411Id,
      sequence: 9,
      latitude: 14.389342490591401,
      longitude: 121.04497800972743,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 10 - SUSANA HEIGHTS EXIT
    // =====================================================
    CommuteStopData(
      id: '411_susana_heights',
      name: 'Susana Heights Exit',
      routeId: route411Id,
      sequence: 10,
      latitude: 14.386832183879608,
      longitude: 121.04521163094465,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 11 - MUNTINLUPA CITY HALL OF JUSTICE
    // =====================================================
    CommuteStopData(
      id: '411_hall_of_justice',
      name: 'Muntinlupa City Hall of Justice',
      routeId: route411Id,
      sequence: 11,
      latitude: 14.386001984742434,
      longitude: 121.0447289623832,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 12 - PLANAS COMPOUND
    // =====================================================
    CommuteStopData(
      id: '411_planas',
      name: 'Planas Compound',
      routeId: route411Id,
      sequence: 12,
      latitude: 14.384710157345914,
      longitude: 121.04435921905053,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 13 - SANTO NIÑO VILLAGE
    // =====================================================
    CommuteStopData(
      id: '411_santo_nino',
      name: 'Santo Niño Village',
      routeId: route411Id,
      sequence: 13,
      latitude: 14.381559142528992,
      longitude: 121.04610241101253,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 14 - SM CENTER MUNTINLUPA
    // =====================================================
    CommuteStopData(
      id: '411_sm_center',
      name: 'SM Center Muntinlupa',
      routeId: route411Id,
      sequence: 14,
      latitude: 14.37785295620336,
      longitude: 121.04627290910267,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 15 - LYCEUM OF ALABANG
    // =====================================================
    CommuteStopData(
      id: '411_lyceum',
      name: 'Lyceum of Alabang',
      routeId: route411Id,
      sequence: 15,
      latitude: 14.373408322805409,
      longitude: 121.04833921473464,
      source: 'User-provided coordinates',
    ),

    // =====================================================
    // STOP 16 - VILLA CAROLINA I
    // Proposed final stop of Route 411.
    // =====================================================
    CommuteStopData(
      id: '411_villa_carolina',
      name: 'Villa Carolina I',
      routeId: route411Id,
      sequence: 16,
      latitude: 14.371141546168314,
      longitude: 121.04940585916455,
      source: 'User-provided coordinates; '
          'proposed final stop pending confirmation',
    ),
  ];

  // =====================================================
  // GET ALL STOPS FOR A SPECIFIC ROUTE
  // =====================================================
  static List<CommuteStopData> forRoute(String routeId) {
    final result = stops
        .where((stop) => stop.routeId == routeId)
        .toList();

    result.sort((a, b) => a.sequence.compareTo(b.sequence));
    return result;
  }

  // =====================================================
  // GET ONLY STOPS WITH VERIFIED GPS COORDINATES
  // =====================================================
  static List<CommuteStopData> verifiedForRoute(
    String routeId,
  ) {
    return forRoute(routeId)
        .where((stop) => stop.hasVerifiedCoordinates)
        .toList();
  }
}
