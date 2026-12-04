import 'package:firebase_auth/firebase_auth.dart';

import 'local_storage_service.dart';

class CachedRouteInfo {
  final String destinationId;
  final String destinationName;
  final String mode;
  final String provider;
  final double distanceMeters;
  final double durationSeconds;
  final DateTime savedAt;

  const CachedRouteInfo({
    required this.destinationId,
    required this.destinationName,
    required this.mode,
    required this.provider,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.savedAt,
  });

  String get formattedDistance {
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m';
    }

    return '${(distanceMeters / 1000).toStringAsFixed(2)} km';
  }

  String get formattedDuration {
    final minutes = (durationSeconds / 60).ceil();

    if (minutes < 60) {
      return '$minutes min';
    }

    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;

    return '$hours hr $remainingMinutes min';
  }

  String get attribution {
    if (provider == 'openrouteservice') {
      return 'openrouteservice.org by HeiGIT | '
          'OpenStreetMap contributors';
    }

    if (provider == 'osrm') {
      return 'OSRM | OpenStreetMap contributors';
    }

    return 'Route provider unavailable';
  }

  String get disclaimer {
    if (mode == 'motorcycle') {
      return 'Previously calculated car-based estimate. '
          'Motorcycle access and expressway avoidance '
          'are not independently verified. '
          'Not live navigation.';
    }

    if (mode == 'walking') {
      return 'Previously calculated walking estimate. '
          'Pedestrian access is not independently '
          'verified. Not live navigation.';
    }

    return 'Previously calculated driving estimate. '
        'Not a live route or traffic estimate.';
  }
}

class RouteCacheService {
  RouteCacheService._();

  static final RouteCacheService instance =
      RouteCacheService._();

  final LocalStorageService _storage =
      LocalStorageService.instance;

  static const Duration maximumCacheAge =
      Duration(days: 7);

  // Persistent provider-result storage remains disabled
  // until the applicable provider terms are confirmed.
  static const bool _allowOpenRouteServiceStorage = false;
  static const bool _allowOsrmStorage = false;

  bool _providerStorageAllowed(String provider) {
    switch (provider) {
      case 'openrouteservice':
        return _allowOpenRouteServiceStorage;

      case 'osrm':
        return _allowOsrmStorage;

      default:
        return false;
    }
  }

  bool _validMode(String mode) {
    return const {
      'walking',
      'motorcycle',
      'driving',
    }.contains(mode);
  }

  bool _validProviderForMode(
    String mode,
    String provider,
  ) {
    if (mode == 'walking' || mode == 'motorcycle') {
      return provider == 'openrouteservice';
    }

    if (mode == 'driving') {
      return provider == 'osrm';
    }

    return false;
  }

  String _category(
    String destinationId,
    String mode,
  ) {
    return 'route_summary.$mode.$destinationId';
  }

  bool _validEstimate(
    double distanceMeters,
    double durationSeconds,
  ) {
    return distanceMeters.isFinite &&
        durationSeconds.isFinite &&
        distanceMeters > 0 &&
        durationSeconds > 0;
  }

  // Save only a route summary.
  // Never store the user's GPS coordinates,
  // route geometry, credentials, or access tokens.
  Future<bool> saveRoute({
    required String expectedUserId,
    required String destinationId,
    required String destinationName,
    required String mode,
    required String provider,
    required double distanceMeters,
    required double durationSeconds,
  }) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null || user.uid != expectedUserId) {
      return false;
    }

    if (destinationId.trim().isEmpty ||
        destinationName.trim().isEmpty ||
        !_validMode(mode) ||
        !_validProviderForMode(mode, provider) ||
        !_validEstimate(
          distanceMeters,
          durationSeconds,
        )) {
      return false;
    }

    if (!_providerStorageAllowed(provider)) {
      return false;
    }

    try {
      await _storage.saveUserData(
        userId: expectedUserId,
        category: _category(destinationId, mode),
        data: {
          'destinationId': destinationId,
          'destinationName': destinationName,
          'mode': mode,
          'provider': provider,
          'distanceMeters': distanceMeters,
          'durationSeconds': durationSeconds,
        },
      );

      return FirebaseAuth.instance.currentUser?.uid ==
          expectedUserId;
    } catch (_) {
      // A cache failure must not interrupt navigation.
      return false;
    }
  }

  // Read a previous route estimate for the
  // same account, destination, and transport mode.
  Future<CachedRouteInfo?> readRoute({
    required String expectedUserId,
    required String destinationId,
    required String mode,
  }) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null ||
        user.uid != expectedUserId ||
        destinationId.trim().isEmpty ||
        !_validMode(mode)) {
      return null;
    }

    final category = _category(destinationId, mode);

    try {
      final snapshot = await _storage.readUserData(
        userId: expectedUserId,
        category: category,
      );

      if (snapshot == null) {
        return null;
      }

      final savedAt = snapshot['savedAt'];
      final data = snapshot['data'];

      if (savedAt is! DateTime ||
          data is! Map<String, dynamic>) {
        return null;
      }

      final age = DateTime.now().difference(savedAt);

      if (age.isNegative || age > maximumCacheAge) {
        await _storage.removeUserData(
          userId: expectedUserId,
          category: category,
        );

        return null;
      }

      final provider = data['provider'];
      final destinationName = data['destinationName'];
      final distance = data['distanceMeters'];
      final duration = data['durationSeconds'];

      if (data['destinationId'] != destinationId ||
          data['mode'] != mode ||
          provider is! String ||
          destinationName is! String ||
          destinationName.trim().isEmpty ||
          distance is! num ||
          duration is! num) {
        return null;
      }

      if (!_validProviderForMode(mode, provider) ||
          !_providerStorageAllowed(provider) ||
          !_validEstimate(
            distance.toDouble(),
            duration.toDouble(),
          )) {
        return null;
      }

      if (FirebaseAuth.instance.currentUser?.uid !=
          expectedUserId) {
        return null;
      }

      return CachedRouteInfo(
        destinationId: destinationId,
        destinationName: destinationName,
        mode: mode,
        provider: provider,
        distanceMeters: distance.toDouble(),
        durationSeconds: duration.toDouble(),
        savedAt: savedAt,
      );
    } catch (_) {
      // Missing or corrupted cache must not crash the app.
      return null;
    }
  }

  Future<void> removeRoute({
    required String expectedUserId,
    required String destinationId,
    required String mode,
  }) async {
    if (FirebaseAuth.instance.currentUser?.uid !=
        expectedUserId) {
      return;
    }

    if (destinationId.trim().isEmpty ||
        !_validMode(mode)) {
      return;
    }

    await _storage.removeUserData(
      userId: expectedUserId,
      category: _category(destinationId, mode),
    );
  }
}