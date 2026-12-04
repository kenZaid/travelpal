
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class HistoryData {
  static const Duration _retentionPeriod = Duration(days: 30);

  static const int _cleanupBatchSize = 100;

  static CollectionReference<Map<String, dynamic>> _collection(
    String userId,
  ) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('history');
  }

  static String _requireUserId() {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw StateError('No user is currently logged in.');
    }

    return user.uid;
  }

  static void _validateSession(String expectedUserId) {
    if (FirebaseAuth.instance.currentUser?.uid != expectedUserId) {
      throw StateError('Your login session has changed.');
    }
  }

  // Retrieves completed trips, newest first.
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchHistory() {
    final userId = _requireUserId();

    return _collection(userId)
        .orderBy('completedAt', descending: true)
        .snapshots();
  }

  // Deletes a selected history record.
  static Future<void> deleteHistory({
    required String historyId,
    required String expectedUserId,
  }) async {
    final userId = _requireUserId();

    _validateSession(expectedUserId);

    if (historyId.trim().isEmpty || historyId.contains('/')) {
      throw ArgumentError('Invalid history ID.');
    }

    await _collection(userId).doc(historyId).delete();
  }

  // Deletes completed trips that are at least 30 days old.
  // Only the authenticated user's records are affected.
  static Future<int> cleanupExpiredHistory({
    required String expectedUserId,
  }) async {
    final userId = _requireUserId();

    _validateSession(expectedUserId);

    final cutoffDate = DateTime.now()
        .toUtc()
        .subtract(_retentionPeriod);

    final cutoffTimestamp = Timestamp.fromDate(cutoffDate);

    int deletedCount = 0;

    while (true) {
      _validateSession(expectedUserId);

      final snapshot = await _collection(userId)
          .where(
            'completedAt',
            isLessThanOrEqualTo: cutoffTimestamp,
          )
          .orderBy('completedAt')
          .limit(_cleanupBatchSize)
          .get(
            const GetOptions(source: Source.server),
          );

      _validateSession(expectedUserId);

      if (snapshot.docs.isEmpty) {
        break;
      }

      final batch = FirebaseFirestore.instance.batch();

      for (final document in snapshot.docs) {
        batch.delete(document.reference);
      }

      _validateSession(expectedUserId);

      await batch.commit();

      deletedCount += snapshot.docs.length;

      if (snapshot.docs.length < _cleanupBatchSize) {
        break;
      }
    }

    return deletedCount;
  }
}
