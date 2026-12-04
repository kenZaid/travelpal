import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class RoutingAuthService {
  static const String baseUrl =
      'https://travelpal-routing.diazcharleskenneth-bsit.workers.dev';

  static const Duration _timeout = Duration(seconds: 20);

  static Future<bool> testAuthentication() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw const RoutingAuthException(
        'Please log in to TravelPal first.',
      );
    }

    try {
      final token = await user.getIdToken(true).timeout(_timeout);

      if (token == null || token.isEmpty) {
        throw const RoutingAuthException(
          'Unable to obtain Firebase ID token.',
        );
      }

      final response = await http.get(
        Uri.parse('$baseUrl/auth-check'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      ).timeout(_timeout);

      if (response.statusCode == 401) {
        throw const RoutingAuthException(
          'Backend rejected the Firebase ID token.',
        );
      }

      if (response.statusCode != 200) {
        throw RoutingAuthException(
          'Backend returned HTTP ${response.statusCode}.',
        );
      }

      final data =
          jsonDecode(response.body) as Map<String, dynamic>;

      if (data['authenticated'] != true ||
          data['uid'] != user.uid) {
        throw const RoutingAuthException(
          'Backend authentication could not be confirmed.',
        );
      }

      return true;
    } on TimeoutException {
      throw const RoutingAuthException(
        'Authentication request timed out.',
      );
    } on RoutingAuthException {
      rethrow;
    } on FirebaseAuthException {
      throw const RoutingAuthException(
        'Firebase authentication failed. Please log in again.',
      );
    } catch (_) {
      throw const RoutingAuthException(
        'Unable to connect to the routing backend.',
      );
    }
  }
}

class RoutingAuthException implements Exception {
  final String message;

  const RoutingAuthException(this.message);

  @override
  String toString() => message;
}
