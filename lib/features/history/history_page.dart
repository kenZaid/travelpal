import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/theme/app_colors.dart';
import 'history_data.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Travel History'),
      ),
      body: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Unable to verify your login session.'),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final user = snapshot.data;

          if (user == null) {
            return const Center(
              child: Text('Please log in to view your travel history.'),
            );
          }

          return _HistoryContent(
            key: ValueKey(user.uid),
            userId: user.uid,
          );
        },
      ),
    );
  }
}

class _HistoryContent extends StatefulWidget {
  final String userId;

  const _HistoryContent({
    super.key,
    required this.userId,
  });

  @override
  State<_HistoryContent> createState() => _HistoryContentState();
}

class _HistoryContentState extends State<_HistoryContent> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> _historyStream;

  final Set<String> _deletingIds = {};
  bool _cleaningHistory = false;
  bool _cleanupFailed = false;


  @override
  void initState() {
    super.initState();
    _historyStream = HistoryData.watchHistory();
    _cleanupHistory();
  }

  Future<void> _cleanupHistory() async {
    if (_cleaningHistory ||
        FirebaseAuth.instance.currentUser?.uid != widget.userId) {
      return;
    }

    setState(() {
      _cleaningHistory = true;
      _cleanupFailed = false;
    });

    try {
      await HistoryData.cleanupExpiredHistory(
        expectedUserId: widget.userId,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _cleanupFailed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _cleaningHistory = false;
        });
      }
    }
  }

  void _retry() {
    if (FirebaseAuth.instance.currentUser?.uid != widget.userId) {
      return;
    }

    setState(() {
      _historyStream = HistoryData.watchHistory();
    });
    _cleanupHistory();
  }

  String _formatDate(Timestamp timestamp) {
    final date = timestamp.toDate().toLocal();

    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  String _formatTime(Timestamp timestamp) {
    final date = timestamp.toDate().toLocal();

    final hour = date.hour % 12 == 0
        ? 12
        : date.hour % 12;

    final minute = date.minute.toString().padLeft(2, '0');

    final period = date.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

  IconData _transportIcon(String mode) {
    switch (mode.toLowerCase()) {
      case 'walking':
        return Icons.directions_walk;
      case 'motorcycle':
        return Icons.two_wheeler;
      case 'jeepney':
        return Icons.directions_bus;
      case 'tricycle':
        return Icons.electric_rickshaw;
      case 'private car':
        return Icons.directions_car;
      default:
        return Icons.navigation_outlined;
    }
  }

  Future<void> _deleteHistory({
    required String historyId,
    required String place,
  }) async {
    if (_deletingIds.contains(historyId)) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete History'),
          content: Text(
            'Remove $place from your travel history? '
            'This action cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              style: TextButton.styleFrom(
                foregroundColor: Colors.red,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (!mounted ||
        confirmed != true ||
        _deletingIds.contains(historyId)) {
      return;
    }

    setState(() {
      _deletingIds.add(historyId);
    });

    try {
      await HistoryData.deleteHistory(
        historyId: historyId,
        expectedUserId: widget.userId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('History record deleted.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to delete the history record. Please try again.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _deletingIds.remove(historyId);
        });
      }
    }
  }

  Widget _buildEmptyHistory() {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(28),
        child: Column(
          children: [
            Icon(
              Icons.history,
              size: 64,
              color: AppColors.primaryBlue,
            ),
            SizedBox(height: 16),
            Text(
              'No travel history yet.',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Complete a trip to start recording '
              'your adventures around Muntinlupa.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryCard(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();

    final place = data['place'] is String
        ? data['place'] as String
        : 'Unknown destination';

    final description = data['description'] is String
        ? data['description'] as String
        : '';

    final transportMode = data['transportMode'] is String
        ? data['transportMode'] as String
        : 'Unknown';

    final completedAt = data['completedAt'];

    final isDeleting = _deletingIds.contains(document.id);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const CircleAvatar(
              backgroundColor: AppColors.primaryBlue,
              child: Icon(
                Icons.place,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Row(
                    children: [
                      Icon(
                        Icons.check_circle,
                        size: 16,
                        color: Colors.green,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Completed',
                        style: TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _detailRow(
                    _transportIcon(transportMode),
                    transportMode,
                  ),
                  const SizedBox(height: 6),
                  if (completedAt is Timestamp) ...[
                    _detailRow(
                      Icons.calendar_today,
                      _formatDate(completedAt),
                    ),
                    const SizedBox(height: 6),
                    _detailRow(
                      Icons.access_time,
                      _formatTime(completedAt),
                    ),
                  ] else
                    const Text(
                      'Completion time unavailable.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (isDeleting)
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
            else
              IconButton(
                tooltip: 'Delete history',
                onPressed: () => _deleteHistory(
                  historyId: document.id,
                  place: place,
                ),
                icon: const Icon(
                  Icons.delete_outline,
                  color: Colors.redAccent,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(IconData icon, String label) {
    return Row(
      children: [
        Icon(
          icon,
          size: 17,
          color: AppColors.textSecondary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _historyStream,
      builder: (context, snapshot) {
        if (FirebaseAuth.instance.currentUser?.uid != widget.userId) {
          return const Center(
            child: Text('Your login session has changed.'),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off,
                    size: 50,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Unable to load your travel history.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _retry,
                    child: const Text('Try Again'),
                  ),
                ],
              ),
            ),
          );
        }

        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final records = snapshot.data!.docs;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Your Adventures',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryBlue,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              "Keep track of the places you've visited.",
              style: TextStyle(
                fontSize: 16,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Trips at least 30 days old are removed when '
              'history cleanup runs online.',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            if (_cleaningHistory) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (_cleanupFailed) ...[
              const SizedBox(height: 8),
              const Text(
                'History cleanup could not finish. Please try again.',
              ),
              TextButton(
                onPressed: _cleanupHistory,
                child: const Text('Retry cleanup'),
              ),
            ],
            const SizedBox(height: 24),
            if (records.isEmpty)
              _buildEmptyHistory()
            else ...[
              Text(
                '${records.length} completed '
                '${records.length == 1 ? 'trip' : 'trips'}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 12),
              ...records.map(_buildHistoryCard),
            ],
          ],
        );
      },
    );
  }
}