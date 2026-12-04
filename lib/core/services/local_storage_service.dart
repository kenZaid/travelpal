
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalStorageService {
  LocalStorageService._();

  static final LocalStorageService instance =
      LocalStorageService._();

  final SharedPreferencesAsync _preferences =
      SharedPreferencesAsync();

  static const String _prefix = 'travelpal_cache_v1';

  void _validateUser(String userId) {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (userId.isEmpty ||
        currentUser == null ||
        currentUser.uid != userId) {
      throw StateError(
        'Your login session has changed.',
      );
    }
  }

  String _buildKey(String userId, String category) {
    if (userId.isEmpty || category.isEmpty) {
      throw ArgumentError('Invalid cache key.');
    }

    return '$_prefix.${Uri.encodeComponent(userId)}.'
        '${Uri.encodeComponent(category)}';
  }

  // Save an account-specific JSON snapshot.
  Future<void> saveUserData({
    required String userId,
    required String category,
    required Map<String, dynamic> data,
  }) async {
    _validateUser(userId);

    final key = _buildKey(userId, category);

    final payload = jsonEncode({
      'version': 1,
      'userId': userId,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
      'data': data,
    });

    await _preferences.setString(key, payload);

    // Remove a snapshot if the login session changed
    // while the write was in progress.
    if (FirebaseAuth.instance.currentUser?.uid != userId) {
      await _preferences.remove(key);

      throw StateError(
        'Your login session has changed.',
      );
    }
  }

  // Read a previously saved account-specific snapshot.
  Future<Map<String, dynamic>?> readUserData({
    required String userId,
    required String category,
  }) async {
    _validateUser(userId);

    final key = _buildKey(userId, category);
    final storedValue = await _preferences.getString(key);

    _validateUser(userId);

    if (storedValue == null || storedValue.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(storedValue);

      if (decoded is! Map<String, dynamic>) {
        return null;
      }

      if (decoded['version'] != 1 ||
          decoded['userId'] != userId ||
          decoded['data'] is! Map<String, dynamic> ||
          decoded['savedAt'] is! String) {
        return null;
      }

      final savedAt = DateTime.tryParse(
        decoded['savedAt'] as String,
      );

      if (savedAt == null) {
        return null;
      }

      return {
        'savedAt': savedAt.toLocal(),
        'data': Map<String, dynamic>.from(
          decoded['data'] as Map,
        ),
      };
    } on FormatException {
      // Invalid or corrupted JSON should not crash the app.
      return null;
    }
  }

  // Remove one cache category belonging to the current user.
  Future<void> removeUserData({
    required String userId,
    required String category,
  }) async {
    _validateUser(userId);

    await _preferences.remove(
      _buildKey(userId, category),
    );
  }

  // Clear TravelPal cache entries for the specified account.
  // Call this before Firebase sign-out.
  Future<void> clearUserCache(String userId) async {
    _validateUser(userId);

    final userPrefix =
        '$_prefix.${Uri.encodeComponent(userId)}.';

    final keys = await _preferences.getKeys();

    _validateUser(userId);

    for (final key in keys) {
      if (key.startsWith(userPrefix)) {
        await _preferences.remove(key);
      }
    }
  }
}
