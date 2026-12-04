
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ItineraryData {
  static final List<Map<String, dynamic>> items = [];

  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static CollectionReference<Map<String, dynamic>> get _collection {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw StateError('No user is currently logged in.');
    }

    return FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('itinerary');
  }

  static Future<void> loadPlaces() async {
    final snapshot = await _collection.get();

    items.clear();

    for (final doc in snapshot.docs) {
      final data = doc.data();

      items.add({
        'id': doc.id,
        'place': data['place'],
        'description': data['description'],
        'date': (data['date'] as Timestamp).toDate(),
        'time': data['time'],
      });
    }

    changes.value++;
  }

  static Future<void> addPlace({
    required String place,
    required String description,
    required DateTime date,
    required String time,
  }) async {
    if (containsPlace(place)) {
      throw StateError('This place is already in your itinerary.');
    }

    final doc = await _collection.add({
      'place': place,
      'description': description,
      'date': Timestamp.fromDate(date),
      'time': time,
    });

    items.add({
      'id': doc.id,
      'place': place,
      'description': description,
      'date': date,
      'time': time,
    });

    changes.value++;
  }

  static Future<void> updatePlace({
    required int index,
    required DateTime date,
    required String time,
  }) async {
    final item = items[index];
    final id = item['id'] as String;

    await _collection.doc(id).update({
      'date': Timestamp.fromDate(date),
      'time': time,
    });

    item['date'] = date;
    item['time'] = time;

    changes.value++;
  }

  static Future<void> removePlace(int index) async {
    final item = items[index];
    final id = item['id'] as String;

    await _collection.doc(id).delete();

    items.removeAt(index);

    changes.value++;
  }

  // Moves a completed itinerary entry to Travel History.
  static Future<void> completeTrip({
    required String itineraryId,
    required String transportMode,
    required String expectedUserId,
  }) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null || user.uid != expectedUserId) {
      throw StateError('Your login session has changed.');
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
      throw ArgumentError('Invalid transportation mode.');
    }

    final firestore = FirebaseFirestore.instance;

    final userRef = firestore
        .collection('users')
        .doc(user.uid);

    final itineraryRef = userRef
        .collection('itinerary')
        .doc(itineraryId);

    final historyRef = userRef
        .collection('history')
        .doc(itineraryId);

    final expiresAt = DateTime.now()
        .toUtc()
        .add(const Duration(days: 30));

    await firestore.runTransaction<void>((transaction) async {
      final itinerarySnapshot =
          await transaction.get(itineraryRef);

      final historySnapshot =
          await transaction.get(historyRef);

      // A previous successful completion is not duplicated.
      if (historySnapshot.exists) {
        if (itinerarySnapshot.exists) {
          throw StateError(
            'Conflicting trip records. Please reload your itinerary.',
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
        throw StateError('Invalid itinerary data.');
      }

      transaction.set(historyRef, {
        'itineraryId': itineraryId,
        'place': data['place'],
        'description': data['description'],
        'plannedDate': data['date'],
        'plannedTime': data['time'],
        'transportMode': transportMode,
        'status': 'completed',
        'completedAt': FieldValue.serverTimestamp(),
        'expiresAt': Timestamp.fromDate(expiresAt),
      });

      // Both operations succeed together or neither is applied.
      transaction.delete(itineraryRef);
    });

    if (FirebaseAuth.instance.currentUser?.uid !=
        expectedUserId) {
      return;
    }

    items.removeWhere(
      (item) => item['id'] == itineraryId,
    );

    changes.value++;
  }

  static bool containsPlace(String place) {
    return items.any(
      (item) => item['place'] == place,
    );
  }
}
