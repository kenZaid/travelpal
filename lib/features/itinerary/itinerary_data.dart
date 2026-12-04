import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/services/connectivity_service.dart';
import '../../core/services/local_storage_service.dart';

class ItineraryData {
  static final List<Map<String, dynamic>> _items = [];

  static final ValueNotifier<int> changes =
      ValueNotifier<int>(0);

  static const String _cacheCategory = 'itinerary';

  static final LocalStorageService _storage =
      LocalStorageService.instance;

  static String? _ownerId;

  static bool _isUsingCache = false;

  static DateTime? _lastSyncedAt;

  static bool _cacheAvailable = false;

  static int _revision = 0;

  static Future<void> _queue = Future<void>.value();

  static List<Map<String, dynamic>> get items {
    _ensureAccount();
    return _items;
  }

  static bool get isUsingCache {
    _ensureAccount();
    return _isUsingCache;
  }

  static DateTime? get lastSyncedAt {
    _ensureAccount();
    return _lastSyncedAt;
  }

  static bool get cacheAvailable {
    _ensureAccount();
    return _cacheAvailable;
  }

  static void _ensureAccount() {
    final currentId =
        FirebaseAuth.instance.currentUser?.uid;

    if (_ownerId != currentId) {
      _items.clear();
      _ownerId = currentId;
      _isUsingCache = false;
      _lastSyncedAt = null;
      _cacheAvailable = false;
      _revision++;
    }
  }

  static String _requireUser() {
    _ensureAccount();

    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw StateError(
        'No user is currently logged in.',
      );
    }

    return user.uid;
  }

  static void _validateSession(
    String userId,
    int revision,
  ) {
    if (FirebaseAuth.instance.currentUser?.uid != userId ||
        _ownerId != userId ||
        _revision != revision) {
      throw StateError(
        'Your login session has changed.',
      );
    }
  }

  static Future<void> _serialize(
    Future<void> Function() operation,
  ) {
    final result = _queue.then((_) => operation());

    _queue = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return result;
  }

  static CollectionReference<Map<String, dynamic>>
      _collectionFor(String userId) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('itinerary');
  }

  static void _notifyChanges() {
    changes.value++;
  }

  static Future<void> _requireOnline() async {
    final status =
        await ConnectivityService.instance.checkStatus();

    if (status == NetworkStatus.offline) {
      throw StateError(
        'An internet connection is required for this action.',
      );
    }
  }

  static Map<String, dynamic> _decodeServerItem(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();

    if (data['place'] is! String ||
        data['description'] is! String ||
        data['date'] is! Timestamp ||
        data['time'] is! String) {
      throw StateError('Invalid itinerary data.');
    }

    return {
      'id': doc.id,
      'place': data['place'],
      'description': data['description'],
      'date': (data['date'] as Timestamp).toDate(),
      'time': data['time'],
      'visitOrder': data['visitOrder'] is int ? data['visitOrder'] : null,
    };
  }

  static Future<void> _saveCache(
    String userId,
    int revision,
  ) async {
    _validateSession(userId, revision);

    final serializedItems = _items.map((item) {
      return {
        'id': item['id'],
        'place': item['place'],
        'description': item['description'],
        'date': (item['date'] as DateTime)
            .toIso8601String(),
        'time': item['time'],
        'visitOrder': item['visitOrder'],
      };
    }).toList();

    try {
      await _storage.saveUserData(
        userId: userId,
        category: _cacheCategory,
        data: {
          'items': serializedItems,
          'lastSyncedAt':
              _lastSyncedAt?.toIso8601String(),
        },
      );

      _validateSession(userId, revision);

      _cacheAvailable = true;
    } catch (_) {
      _validateSession(userId, revision);

      _cacheAvailable = false;

      // Attempt to remove an outdated snapshot.
      try {
        await _storage.removeUserData(
          userId: userId,
          category: _cacheCategory,
        );
      } catch (_) {
        // Cloud data remains authoritative.
      }
    }
  }

  static Future<bool> _loadCache(
    String userId,
    int revision,
  ) async {
    final cached = await _storage.readUserData(
      userId: userId,
      category: _cacheCategory,
    );

    _validateSession(userId, revision);

    if (cached == null) {
      return false;
    }

    final data = cached['data'];

    if (data is! Map<String, dynamic>) {
      return false;
    }

    final rawItems = data['items'];

    if (rawItems is! List) {
      return false;
    }

    final restoredItems = <Map<String, dynamic>>[];

    for (final rawItem in rawItems) {
      if (rawItem is! Map) {
        return false;
      }

      final id = rawItem['id'];
      final place = rawItem['place'];
      final description = rawItem['description'];
      final rawDate = rawItem['date'];
      final time = rawItem['time'];

      if (id is! String ||
          id.isEmpty ||
          id.contains('/') ||
          place is! String ||
          description is! String ||
          rawDate is! String ||
          time is! String) {
        return false;
      }

      final date = DateTime.tryParse(rawDate);

      if (date == null) {
        return false;
      }

      restoredItems.add({
        'id': id,
        'place': place,
        'description': description,
        'date': date,
        'time': time,
        'visitOrder': rawItem['visitOrder'] is int ? rawItem['visitOrder'] : null,
      });
    }

    final rawSyncDate = data['lastSyncedAt'];

    final syncDate = rawSyncDate is String
        ? DateTime.tryParse(rawSyncDate)
        : null;

    _validateSession(userId, revision);

    _items
      ..clear()
      ..addAll(restoredItems);
    _sortItems(_items);

    _lastSyncedAt = syncDate?.toLocal();

    _isUsingCache = true;
    _cacheAvailable = true;

    _notifyChanges();

    return true;
  }

  static Future<void> _loadFromServer(
    String userId,
    int revision,
  ) async {
    final snapshot = await _collectionFor(userId)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 12));

    _validateSession(userId, revision);

    if (snapshot.metadata.isFromCache ||
        snapshot.metadata.hasPendingWrites) {
      throw StateError(
        'Confirmed server data is unavailable.',
      );
    }

    final loadedItems = snapshot.docs
        .map(_decodeServerItem)
        .toList();

    _items
      ..clear()
      ..addAll(loadedItems);
    _sortItems(_items);

    _lastSyncedAt = DateTime.now();
    _isUsingCache = false;

    await _saveCache(userId, revision);

    _validateSession(userId, revision);

    _notifyChanges();
  }

  static Future<void> loadPlaces() {
    final userId = _requireUser();
    final revision = _revision;

    return _serialize(() async {
      _validateSession(userId, revision);

      final status =
          await ConnectivityService.instance.checkStatus();

      _validateSession(userId, revision);

      if (status != NetworkStatus.offline) {
        try {
          await _loadFromServer(userId, revision);
          return;
        } on FirebaseException catch (error) {
          // Do not bypass explicit access restrictions.
          if (error.code == 'permission-denied' ||
              error.code == 'unauthenticated') {
            _items.clear();
            _isUsingCache = false;
            _cacheAvailable = false;
            _lastSyncedAt = null;

            try {
              await _storage.removeUserData(
                userId: userId,
                category: _cacheCategory,
              );
            } catch (_) {}

            _notifyChanges();
            rethrow;
          }

          if (error.code != 'unavailable' &&
              error.code != 'deadline-exceeded' &&
              error.code != 'network-request-failed') {
            rethrow;
          }
        } on TimeoutException {
          // Attempt persistent cache retrieval.
        }
      }

      _validateSession(userId, revision);

      final restored =
          await _loadCache(userId, revision);

      if (!restored) {
        _items.clear();
        _isUsingCache = false;
        _cacheAvailable = false;
        _lastSyncedAt = null;

        _notifyChanges();

        throw StateError(
          'No saved offline itinerary is available. '
          'Connect to the internet and try again.',
        );
      }
    });
  }

  static DateTime _day(Map<String, dynamic> item) {
    final date = (item['date'] as DateTime).toLocal();
    return DateTime(date.year, date.month, date.day);
  }

  static void _sortItems(List<Map<String, dynamic>> entries) {
    entries.sort((a, b) {
      final day = _day(a).compareTo(_day(b));
      if (day != 0) return day;
      final order = (a['visitOrder'] as int? ?? 2147483647)
          .compareTo(b['visitOrder'] as int? ?? 2147483647);
      if (order != 0) return order;
      return (a['id'] as String).compareTo(b['id'] as String);
    });
  }

  // Save a reviewed visit sequence without changing appointments.
  static Future<void> saveVisitOrder({
    required String expectedUserId,
    required List<Map<String, dynamic>> reviewedItems,
  }) {
    final userId = _requireUser();
    final revision = _revision;
    final reviewed = reviewedItems.map((item) => Map<String, dynamic>.from(item)).toList();
    if (userId != expectedUserId || reviewed.length < 2 || reviewed.length > 450) {
      throw StateError('Invalid itinerary arrangement.');
    }
    return _serialize(() async {
      _validateSession(userId, revision);
      await _requireOnline();
      await _loadFromServer(userId, revision);
      final ids = reviewed.map((item) => item['id']).toSet();
      if (ids.length != reviewed.length || _items.length != reviewed.length ||
          _items.any((item) => !ids.contains(item['id']))) {
        throw StateError('Itinerary changed. Review the arrangement again.');
      }
      final collection = _collectionFor(userId);
      await FirebaseFirestore.instance.runTransaction<void>((transaction) async {
        for (final item in reviewed) {
          final doc = await transaction.get(collection.doc(item['id'] as String));
          final data = doc.data();
          if (data == null || data['place'] != item['place'] ||
              data['time'] != item['time'] || data['date'] is! Timestamp ||
              !(data['date'] as Timestamp).toDate().isAtSameMomentAs(item['date'] as DateTime) ||
              data['visitOrder'] != item['visitOrder']) {
            throw StateError('Itinerary changed. Review the arrangement again.');
          }
        }
        _validateSession(userId, revision);
        for (var i = 0; i < reviewed.length; i++) {
          transaction.update(collection.doc(reviewed[i]['id'] as String), {'visitOrder': i});
        }
      });
      _validateSession(userId, revision);
      await _loadFromServer(userId, revision);
    });
  }

  static Future<void> addPlace({
    required String place,
    required String description,
    required DateTime date,
    required String time,
  }) {
    final userId = _requireUser();
    final revision = _revision;

    return _serialize(() async {
      _validateSession(userId, revision);

      await _requireOnline();

      _validateSession(userId, revision);

      // Refresh before checking for duplicates.
      await _loadFromServer(userId, revision);

      if (containsPlace(place)) {
        throw StateError(
          'This place is already in your itinerary.',
        );
      }

      await _collectionFor(userId).add({
        'place': place,
        'description': description,
        'date': Timestamp.fromDate(date),
        'time': time,
      });

      _validateSession(userId, revision);

      await _loadFromServer(userId, revision);
    });
  }

  static Future<void> updatePlace({
    required int index,
    required DateTime date,
    required String time,
  }) {
    final userId = _requireUser();
    final revision = _revision;

    final id = _items[index]['id'] as String;

    return _serialize(() async {
      _validateSession(userId, revision);

      await _requireOnline();

      _validateSession(userId, revision);

      if (_isUsingCache) {
        throw StateError(
          'Reload your itinerary online before editing.',
        );
      }

      await _collectionFor(userId).doc(id).update({
        'date': Timestamp.fromDate(date),
        'time': time,
        'visitOrder': FieldValue.delete(),
      });

      _validateSession(userId, revision);

      await _loadFromServer(userId, revision);
    });
  }

  static Future<void> removePlace(int index) {
    final userId = _requireUser();
    final revision = _revision;

    final id = _items[index]['id'] as String;

    return _serialize(() async {
      _validateSession(userId, revision);

      await _requireOnline();

      _validateSession(userId, revision);

      if (_isUsingCache) {
        throw StateError(
          'Reload your itinerary online before deleting.',
        );
      }

      await _collectionFor(userId).doc(id).delete();

      _validateSession(userId, revision);

      await _loadFromServer(userId, revision);
    });
  }

  // Moves a completed itinerary entry to Travel History.
  static Future<void> completeTrip({
    required String itineraryId,
    required String transportMode,
    required String expectedUserId,
  }) {
    final userId = _requireUser();
    final revision = _revision;

    if (userId != expectedUserId) {
      throw StateError(
        'Your login session has changed.',
      );
    }

    if (itineraryId.trim().isEmpty ||
        itineraryId.contains('/')) {
      throw ArgumentError('Invalid itinerary ID.');
    }

    const supportedModes = {
      'Walking',
      'Motorcycle',
      'Jeepney',
      'Tricycle',
      'Private Car',
    };

    if (!supportedModes.contains(transportMode)) {
      throw ArgumentError(
        'Invalid transportation mode.',
      );
    }

    return _serialize(() async {
      _validateSession(userId, revision);

      await _requireOnline();

      _validateSession(userId, revision);

      final firestore = FirebaseFirestore.instance;

      final userRef = firestore
          .collection('users')
          .doc(userId);

      final itineraryRef = userRef
          .collection('itinerary')
          .doc(itineraryId);

      final historyRef = userRef
          .collection('history')
          .doc(itineraryId);

      final expiresAt = DateTime.now()
          .toUtc()
          .add(const Duration(days: 30));

      await firestore.runTransaction<void>(
        (transaction) async {
          _validateSession(userId, revision);

          final itinerarySnapshot =
              await transaction.get(itineraryRef);

          final historySnapshot =
              await transaction.get(historyRef);

          _validateSession(userId, revision);

          // A previous successful completion
          // must not be duplicated.
          if (historySnapshot.exists) {
            if (itinerarySnapshot.exists) {
              throw StateError(
                'Conflicting trip records. '
                'Please reload your itinerary.',
              );
            }

            return;
          }

          if (!itinerarySnapshot.exists) {
            throw StateError(
              'This itinerary entry is no longer available.',
            );
          }

          final data = itinerarySnapshot.data();

          if (data == null ||
              data['place'] is! String ||
              data['description'] is! String ||
              data['date'] is! Timestamp ||
              data['time'] is! String) {
            throw StateError(
              'Invalid itinerary data.',
            );
          }

          transaction.set(historyRef, {
            'itineraryId': itineraryId,
            'place': data['place'],
            'description': data['description'],
            'plannedDate': data['date'],
            'plannedTime': data['time'],
            'transportMode': transportMode,
            'status': 'completed',
            'completedAt':
                FieldValue.serverTimestamp(),
            'expiresAt':
                Timestamp.fromDate(expiresAt),
          });

          transaction.delete(itineraryRef);
        },
      );

      _validateSession(userId, revision);

      await _loadFromServer(userId, revision);
    });
  }

  static bool containsPlace(String place) {
    _ensureAccount();

    return _items.any(
      (item) => item['place'] == place,
    );
  }

  static void clearMemory() {
    _revision++;

    _items.clear();

    _ownerId = null;
    _isUsingCache = false;
    _cacheAvailable = false;
    _lastSyncedAt = null;

    _notifyChanges();
  }
}