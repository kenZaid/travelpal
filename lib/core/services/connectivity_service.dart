
import 'package:connectivity_plus/connectivity_plus.dart';

enum NetworkStatus {
  unknown,
  offline,
  connected,
}

class ConnectivityService {
  ConnectivityService._();

  static final ConnectivityService instance =
      ConnectivityService._();

  final Connectivity _connectivity = Connectivity();

  NetworkStatus _resolveStatus(
    List<ConnectivityResult> results,
  ) {
    if (results.isEmpty) {
      return NetworkStatus.unknown;
    }

    final hasConnection = results.any(
      (result) => result != ConnectivityResult.none,
    );

    return hasConnection
        ? NetworkStatus.connected
        : NetworkStatus.offline;
  }

  Future<NetworkStatus> checkStatus() async {
    try {
      final results =
          await _connectivity.checkConnectivity();

      return _resolveStatus(results);
    } catch (_) {
      return NetworkStatus.unknown;
    }
  }

  Stream<NetworkStatus> get statusStream {
    return _connectivity.onConnectivityChanged
        .map(_resolveStatus)
        .distinct();
  }
}
