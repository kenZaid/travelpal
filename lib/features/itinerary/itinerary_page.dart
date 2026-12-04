import 'dart:async';

import 'package:flutter/material.dart' hide NavigationMode;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import '../../core/theme/app_colors.dart';
import '../../core/services/connectivity_service.dart';
import '../../models/place_data.dart';
import 'itinerary_data.dart';
import '../commute/commute_page.dart';
import '../navigation/navigation_page.dart';
import '../navigation/navigation_mode.dart';
import '../../transport_route.dart';

class ItineraryPage extends StatefulWidget {
  const ItineraryPage({super.key});

  @override
  State<ItineraryPage> createState() => _ItineraryPageState();
}

class _ItineraryPageState extends State<ItineraryPage> {
  bool _isLoading = true;
  String? _errorMessage;
  bool _navigationTripActive = false;
  bool _isSaving = false;

  NetworkStatus _networkStatus = NetworkStatus.unknown;

  StreamSubscription<NetworkStatus>? _networkSubscription;

  int _networkRevision = 0;
  bool _reloadPending = false;

  bool get _readOnly =>
      _isLoading ||
      _errorMessage != null ||
      _networkStatus != NetworkStatus.connected ||
      ItineraryData.isUsingCache;

  bool get _actionsDisabled => _readOnly || _navigationTripActive || _isSaving;

  bool _allowAction() {
    if (!_actionsDisabled) return true;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Connect and refresh your itinerary before continuing.'),
      ),
    );

    return false;
  }

  @override
  void initState() {
    super.initState();

    ItineraryData.changes.addListener(_onItineraryChanged);

    _loadItinerary();
    _watchNetwork();
  }

  @override
  void dispose() {
    _networkSubscription?.cancel();

    ItineraryData.changes.removeListener(_onItineraryChanged);

    super.dispose();
  }

  void _onItineraryChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _watchNetwork() async {
    final service = ConnectivityService.instance;

    _networkSubscription = service.statusStream.listen(
      _networkChanged,
      onError: (Object error) {
        _networkChanged(NetworkStatus.unknown);
      },
    );

    final revision = _networkRevision;

    final status = await service.checkStatus();

    if (mounted && revision == _networkRevision) {
      _networkChanged(status);
    }
  }

  void _networkChanged(NetworkStatus status) {
    _networkRevision++;

    if (!mounted || status == _networkStatus) {
      return;
    }

    setState(() {
      _networkStatus = status;
    });

    if (_isLoading || _isSaving || _navigationTripActive) {
      _reloadPending = true;
    } else {
      _loadItinerary();
    }
  }

  Future<void> _loadItinerary() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await ItineraryData.loadPlaces();
    } catch (_) {
      _errorMessage =
          'Unable to load your itinerary. '
          'Connect to the internet and try again.';
    }

    if (!mounted) return;

    setState(() {
      _isLoading = false;
    });

    await _processPendingReload();
  }

  Future<void> _processPendingReload() async {
    if (!mounted ||
        !_reloadPending ||
        _isLoading ||
        _isSaving ||
        _navigationTripActive) {
      return;
    }

    _reloadPending = false;

    await _loadItinerary();
  }

  Widget _storageNotice() {
    final synced = ItineraryData.lastSyncedAt;

    final cached = ItineraryData.isUsingCache;

    final offline = _networkStatus == NetworkStatus.offline;

    final String label;

    if (offline || cached) {
      label = 'Offline / cached itinerary — read-only';
    } else if (_readOnly) {
      label = 'Connection not confirmed — read-only';
    } else {
      label = 'Server itinerary';
    }

    final Color backgroundColor = _readOnly
        ? const Color(0xFFFFF3CD)
        : const Color(0xFFEAF4FF);

    final Color foregroundColor = _readOnly
        ? const Color(0xFF856404)
        : AppColors.primaryBlue;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            _readOnly ? Icons.cloud_off : Icons.cloud_done_outlined,
            color: foregroundColor,
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: foregroundColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),

                if (synced != null) ...[
                  const SizedBox(height: 6),

                  Text(
                    'Last server refresh: '
                    '${_formatDate(synced)} '
                    '${TimeOfDay.fromDateTime(synced).format(context)}',
                    style: TextStyle(color: foregroundColor, fontSize: 12),
                  ),
                ],

                if (_readOnly) ...[
                  const SizedBox(height: 6),

                  Text(
                    'Reconnect and refresh to modify '
                    'or start a trip.',
                    style: TextStyle(color: foregroundColor, fontSize: 12),
                  ),
                ],

                if (!ItineraryData.cacheAvailable) ...[
                  const SizedBox(height: 6),

                  Text(
                    'Persistent offline copy not confirmed.',
                    style: TextStyle(color: foregroundColor, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _arrangeItinerary() async {
    if (!_allowAction()) return;
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;
    final original = ItineraryData.items
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final coordinates = {
      for (final place in PlaceData.places) place.name: place.position,
    };
    if (original.any((item) => !coordinates.containsKey(item['place']))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Some destinations have no recorded coordinates.'),
        ),
      );
      return;
    }
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final item in original) {
      final day = _formatDate((item['date'] as DateTime).toLocal());
      groups.putIfAbsent(day, () => []).add(item);
    }
    final proposed = <Map<String, dynamic>>[];
    final distance = Distance();
    double length(List<Map<String, dynamic>> entries) {
      double total = 0;
      for (var i = 1; i < entries.length; i++) {
        total += distance.as(
          LengthUnit.Meter,
          coordinates[entries[i - 1]['place']]!,
          coordinates[entries[i]['place']]!,
        );
      }
      return total;
    }

    double before = 0;
    double after = 0;
    for (final group in groups.values) {
      final remaining = group.toList();
      final ordered = [remaining.removeAt(0)];
      while (remaining.isNotEmpty) {
        final start = coordinates[ordered.last['place']]!;
        remaining.sort((a, b) {
          final comparison = distance
              .as(LengthUnit.Meter, start, coordinates[a['place']]!)
              .compareTo(
                distance.as(LengthUnit.Meter, start, coordinates[b['place']]!),
              );
          return comparison != 0
              ? comparison
              : (a['id'] as String).compareTo(b['id'] as String);
        });
        ordered.add(remaining.removeAt(0));
      }
      final originalLength = length(group);
      final proposedLength = length(ordered);
      before += originalLength;
      after += proposedLength < originalLength
          ? proposedLength
          : originalLength;
      proposed.addAll(proposedLength < originalLength ? ordered : group);
    }
    if (original.length < 2 || after >= before) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No shorter same-day sequence found from the current first stops.',
          ),
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Suggested visit order'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Straight-line distance between same-day stops: ${(before / 1000).toStringAsFixed(2)} km to ${(after / 1000).toStringAsFixed(2)} km.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'First stop each day stays fixed. Dates and times remain unchanged. Review appointment conflicts before applying. This is not a road route.',
                ),
                for (var i = 0; i < proposed.length; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Text('${i + 1}'),
                    title: Text(proposed[i]['place'] as String),
                    subtitle: Text(
                      "${_formatDate(proposed[i]['date'] as DateTime)} • ${proposed[i]['time']}",
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Apply order'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        !_allowAction() ||
        FirebaseAuth.instance.currentUser?.uid != userId)
      return;
    await _saveArrangement(userId, proposed);
  }

  Future<void> _saveArrangement(
    String userId,
    List<Map<String, dynamic>> proposed,
  ) async {
    setState(() => _isSaving = true);
    try {
      await ItineraryData.saveVisitOrder(
        expectedUserId: userId,
        reviewedItems: proposed,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Visit order saved.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to confirm visit order. Refresh before retrying.',
          ),
        ),
      );
      _reloadPending = true;
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
        await _processPendingReload();
      }
    }
  }

  Future<void> _moveVisit(int index, int offset) async {
    if (!_allowAction()) return;
    final userId = FirebaseAuth.instance.currentUser?.uid;
    final proposed = ItineraryData.items
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final target = index + offset;
    if (userId == null ||
        target < 0 ||
        target >= proposed.length ||
        _formatDate(proposed[index]['date'] as DateTime) !=
            _formatDate(proposed[target]['date'] as DateTime))
      return;
    final item = proposed.removeAt(index);
    proposed.insert(target, item);
    await _saveArrangement(userId, proposed);
  }

  Future<void> _showAddPlaceDialog() async {
    if (!_allowAction()) return;

    String? selectedPlace;
    DateTime? selectedDate;
    TimeOfDay? selectedTime;

    bool submitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Add Place'),

              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      decoration: const InputDecoration(labelText: 'Place'),

                      isExpanded: true,

                      items: PlaceData.places.map((place) {
                        return DropdownMenuItem<String>(
                          value: place.name,
                          child: Text(
                            place.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),

                      onChanged: submitting
                          ? null
                          : (value) {
                              setDialogState(() {
                                selectedPlace = value;
                              });
                            },
                    ),

                    const SizedBox(height: 16),

                    ListTile(
                      contentPadding: EdgeInsets.zero,

                      leading: const Icon(Icons.calendar_today),

                      title: Text(
                        selectedDate == null
                            ? 'Select Date'
                            : _formatDate(selectedDate!),
                      ),

                      onTap: submitting
                          ? null
                          : () async {
                              final date = await showDatePicker(
                                context: context,
                                firstDate: DateTime.now(),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 365),
                                ),
                                initialDate: selectedDate ?? DateTime.now(),
                              );

                              if (date != null && dialogContext.mounted) {
                                setDialogState(() {
                                  selectedDate = date;
                                });
                              }
                            },
                    ),

                    ListTile(
                      contentPadding: EdgeInsets.zero,

                      leading: const Icon(Icons.access_time),

                      title: Text(
                        selectedTime == null
                            ? 'Select Time'
                            : selectedTime!.format(context),
                      ),

                      onTap: submitting
                          ? null
                          : () async {
                              final time = await showTimePicker(
                                context: context,
                                initialTime: selectedTime ?? TimeOfDay.now(),
                              );

                              if (time != null && dialogContext.mounted) {
                                setDialogState(() {
                                  selectedTime = time;
                                });
                              }
                            },
                    ),
                  ],
                ),
              ),

              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () {
                          Navigator.pop(dialogContext);
                        },
                  child: const Text('Cancel'),
                ),

                ElevatedButton(
                  onPressed:
                      !submitting &&
                          selectedPlace != null &&
                          selectedDate != null &&
                          selectedTime != null
                      ? () async {
                          if (!_allowAction()) return;

                          if (ItineraryData.containsPlace(selectedPlace!)) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'This place is already '
                                  'in your itinerary.',
                                ),
                              ),
                            );

                            return;
                          }

                          final selectedPlaceData = PlaceData.places.firstWhere(
                            (place) => place.name == selectedPlace,
                          );

                          final formattedTime = selectedTime!.format(context);

                          setDialogState(() {
                            submitting = true;
                          });

                          setState(() {
                            _isSaving = true;
                          });

                          try {
                            await ItineraryData.addPlace(
                              place: selectedPlaceData.name,
                              description: selectedPlaceData.description,
                              date: selectedDate!,
                              time: formattedTime,
                            );

                            if (!mounted || !dialogContext.mounted) {
                              return;
                            }

                            Navigator.pop(dialogContext);

                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text('Place added to your itinerary!'),
                              ),
                            );
                          } catch (e) {
                            if (!mounted) return;

                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Unable to confirm addition. '
                                  'Refresh before retrying. $e',
                                ),
                              ),
                            );
                          } finally {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                submitting = false;
                              });
                            }

                            if (mounted) {
                              setState(() {
                                _isSaving = false;
                              });

                              await _processPendingReload();
                            }
                          }
                        }
                      : null,

                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Add'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showEditDialog(int index) async {
    if (!_allowAction()) return;

    final item = ItineraryData.items[index];

    final itemId = item['id'] as String;

    DateTime selectedDate = item['date'] as DateTime;

    String selectedTime = item['time'] as String;

    TimeOfDay timeOfDay = _parseTime(selectedTime);

    bool submitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text('Edit ${item['place']}'),

              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,

                    leading: const Icon(Icons.calendar_today),

                    title: Text(_formatDate(selectedDate)),

                    onTap: submitting
                        ? null
                        : () async {
                            final date = await showDatePicker(
                              context: context,
                              firstDate: DateTime(2000),
                              lastDate: DateTime.now().add(
                                const Duration(days: 365),
                              ),
                              initialDate: selectedDate,
                            );

                            if (date != null && dialogContext.mounted) {
                              setDialogState(() {
                                selectedDate = date;
                              });
                            }
                          },
                  ),

                  ListTile(
                    contentPadding: EdgeInsets.zero,

                    leading: const Icon(Icons.access_time),

                    title: Text(timeOfDay.format(context)),

                    onTap: submitting
                        ? null
                        : () async {
                            final time = await showTimePicker(
                              context: context,
                              initialTime: timeOfDay,
                            );

                            if (time != null && dialogContext.mounted) {
                              setDialogState(() {
                                timeOfDay = time;
                                selectedTime = time.format(context);
                              });
                            }
                          },
                  ),
                ],
              ),

              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () {
                          Navigator.pop(dialogContext);
                        },
                  child: const Text('Cancel'),
                ),

                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!_allowAction()) return;

                          final currentIndex = ItineraryData.items.indexWhere(
                            (entry) => entry['id'] == itemId,
                          );

                          if (currentIndex < 0) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'This itinerary entry is '
                                  'no longer available.',
                                ),
                              ),
                            );

                            return;
                          }

                          setDialogState(() {
                            submitting = true;
                          });

                          setState(() {
                            _isSaving = true;
                          });

                          try {
                            await ItineraryData.updatePlace(
                              index: currentIndex,
                              date: selectedDate,
                              time: selectedTime,
                            );

                            if (!mounted || !dialogContext.mounted) {
                              return;
                            }

                            Navigator.pop(dialogContext);

                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Itinerary updated successfully!',
                                ),
                              ),
                            );
                          } catch (e) {
                            if (!mounted) return;

                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Unable to confirm update. '
                                  'Refresh before retrying. $e',
                                ),
                              ),
                            );
                          } finally {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                submitting = false;
                              });
                            }

                            if (mounted) {
                              setState(() {
                                _isSaving = false;
                              });

                              await _processPendingReload();
                            }
                          }
                        },

                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _deletePlace(int index) async {
    if (!_allowAction()) return;

    final item = ItineraryData.items[index];

    final itemId = item['id'] as String;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Remove Place?'),

          content: Text('Remove ${item['place']} from your itinerary?'),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),

            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Remove'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) return;

    if (!_allowAction()) return;

    final currentIndex = ItineraryData.items.indexWhere(
      (entry) => entry['id'] == itemId,
    );

    if (currentIndex < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This itinerary entry is no longer available.'),
        ),
      );

      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      await ItineraryData.removePlace(currentIndex);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Place removed from itinerary.')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to confirm deletion. '
            'Refresh before retrying. $e',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });

        await _processPendingReload();
      }
    }
  }

  void _showCommuteOptions(String placeName, String itineraryId) {
    if (!_allowAction()) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,

      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),

            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'How would you like to go?',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),

                const SizedBox(height: 6),

                Text(
                  'Destination: $placeName',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),

                const SizedBox(height: 18),

                _commuteOptionTile(
                  icon: Icons.directions_bus_outlined,
                  title: 'Jeepney',
                  subtitle:
                      'View available route information; '
                      'fares not yet verified',
                  onTap: () => _openCommuteGuide(
                    sheetContext,
                    placeName,
                    TransportType.jeepney,
                  ),
                ),

                _commuteOptionTile(
                  icon: Icons.electric_rickshaw,
                  title: 'Tricycle',
                  subtitle:
                      'View fare guidance; '
                      'confirm the route with the driver',
                  onTap: () => _openCommuteGuide(
                    sheetContext,
                    placeName,
                    TransportType.tricycle,
                  ),
                ),

                _commuteOptionTile(
                  icon: Icons.directions_walk,
                  title: 'Walking',
                  subtitle:
                      'View a walking route from '
                      'your current location',
                  onTap: () => _openTripNavigation(
                    sheetContext,
                    placeName,
                    itineraryId,
                    NavigationMode.walking,
                  ),
                ),

                _commuteOptionTile(
                  icon: Icons.two_wheeler,
                  title: 'Motorcycle',
                  subtitle:
                      'Car-based road estimate; highway '
                      'and tollway avoidance requested',
                  onTap: () => _openTripNavigation(
                    sheetContext,
                    placeName,
                    itineraryId,
                    NavigationMode.motorcycle,
                  ),
                ),

                _commuteOptionTile(
                  icon: Icons.directions_car,
                  title: 'Private Car',
                  subtitle:
                      'Estimated driving route, '
                      'distance and travel time',
                  onTap: () => _openTripNavigation(
                    sheetContext,
                    placeName,
                    itineraryId,
                    NavigationMode.privateCar,
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  'TravelPal has not yet verified routes '
                  'to this destination. Confirm boarding '
                  'and drop-off points before traveling.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _commuteOptionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),

      child: ListTile(
        leading: Icon(icon, color: AppColors.primaryBlue),

        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),

        subtitle: Text(subtitle),

        trailing: const Icon(Icons.chevron_right),

        onTap: onTap,
      ),
    );
  }

  void _openCommuteGuide(
    BuildContext sheetContext,
    String placeName,
    TransportType transport,
  ) {
    if (!_allowAction()) {
      Navigator.pop(sheetContext);
      return;
    }

    Navigator.pop(sheetContext);

    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CommutePage(
          destinationName: placeName,
          initialTransport: transport,
        ),
      ),
    );
  }

  Future<void> _openTripNavigation(
    BuildContext sheetContext,
    String placeName,
    String itineraryId,
    NavigationMode mode,
  ) async {
    if (!_allowAction()) {
      Navigator.pop(sheetContext);
      return;
    }

    final userId = FirebaseAuth.instance.currentUser?.uid;

    final matches = PlaceData.places.where((place) => place.name == placeName);

    Navigator.pop(sheetContext);

    if (userId == null || matches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please sign in and select '
            'an available destination.',
          ),
        ),
      );

      return;
    }

    final exists = ItineraryData.items.any((item) => item['id'] == itineraryId);

    if (!exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This itinerary entry is no longer available.'),
        ),
      );

      return;
    }

    final destination = matches.first;

    setState(() {
      _navigationTripActive = true;
    });

    try {
      final completed = await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (_) => NavigationPage(destination: destination, mode: mode),
        ),
      );

      if (completed != true) return;

      if (!mounted || FirebaseAuth.instance.currentUser?.uid != userId) {
        return;
      }

      await ItineraryData.completeTrip(
        itineraryId: itineraryId,
        transportMode: mode.label,
        expectedUserId: userId,
      );

      if (!mounted || FirebaseAuth.instance.currentUser?.uid != userId) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Trip completed and saved to Travel History!'),
        ),
      );
    } catch (_) {
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != userId) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to confirm trip saving. '
            'Reload your itinerary before trying again.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _navigationTripActive = false;
        });

        await _processPendingReload();
      }
    }
  }

  TimeOfDay _parseTime(String time) {
    final parts = time.trim().split(RegExp(r'\s+'));

    final timeParts = parts.first.split(':');

    if (timeParts.length != 2) {
      return TimeOfDay.now();
    }

    final parsedHour = int.tryParse(timeParts[0]);

    final minute = int.tryParse(timeParts[1]);

    if (parsedHour == null || minute == null) {
      return TimeOfDay.now();
    }

    int hour = parsedHour;

    if (parts.length > 1) {
      final period = parts[1].toUpperCase();

      if (period == 'PM' && hour != 12) {
        hour += 12;
      }

      if (period == 'AM' && hour == 12) {
        hour = 0;
      }
    }

    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return TimeOfDay.now();
    }

    return TimeOfDay(hour: hour, minute: minute);
  }

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day}/${date.year}';
  }

  Widget _buildErrorState() {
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

            Text(_errorMessage!, textAlign: TextAlign.center),

            const SizedBox(height: 16),

            ElevatedButton.icon(
              onPressed: _loadItinerary,
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: const Color(0xFFEAF4FF),
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Icon(
                Icons.event_note_outlined,
                size: 44,
                color: AppColors.primaryBlue,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Your next adventure awaits!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _readOnly
                  ? 'No destinations were included in your last saved itinerary.'
                  : 'Add your favorite destinations and start planning your trip around Muntinlupa.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripHeader(int count) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryBlue, Color(0xFF0D47A1)],
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.event_available_outlined,
                color: AppColors.accentYellow,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'PLAN YOUR ADVENTURE',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'My Travel Plan',
            style: TextStyle(
              color: Colors.white,
              fontSize: 29,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Organize your destinations and make every trip memorable.',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                    color: AppColors.accentYellow,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    count == 1 ? 'Planned destination' : 'Planned destinations',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItineraryCard(int index, Map<String, dynamic> item) {
    final place = item['place'] as String;
    final description = item['description'] as String;
    final date = item['date'] as DateTime;
    final time = item['time'] as String;
    final itemId = item['id'] as String;

    final items = ItineraryData.items;
    final firstOfDay =
        index == 0 ||
        _formatDate(items[index - 1]['date'] as DateTime) != _formatDate(date);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (firstOfDay)
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_month_outlined,
                  color: AppColors.primaryBlue,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Text(
                  _formatDate(date),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryBlue,
                  ),
                ),
              ],
            ),
          ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 42,
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: AppColors.primaryBlue,
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (index < items.length - 1)
                      Expanded(
                        child: Container(
                          width: 2,
                          color: const Color(0xFFCFDFF2),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Card(
                  margin: const EdgeInsets.only(bottom: 14),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'PLANNED DESTINATION',
                                    style: TextStyle(
                                      fontSize: 10,
                                      letterSpacing: 0.7,
                                      color: AppColors.primaryBlue,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    place,
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              enabled: !_actionsDisabled,
                              onSelected: (value) {
                                if (!_allowAction()) return;
                                final currentIndex = ItineraryData.items
                                    .indexWhere(
                                      (entry) => entry['id'] == itemId,
                                    );
                                if (currentIndex < 0) return;
                                if (value == 'up') {
                                  _moveVisit(currentIndex, -1);
                                }
                                if (value == 'down') {
                                  _moveVisit(currentIndex, 1);
                                }
                                if (value == 'edit') {
                                  _showEditDialog(currentIndex);
                                }
                                if (value == 'delete') {
                                  _deletePlace(currentIndex);
                                }
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: 'up',
                                  enabled:
                                      index > 0 &&
                                      _formatDate(
                                            items[index - 1]['date']
                                                as DateTime,
                                          ) ==
                                          _formatDate(date),
                                  child: const Text('Move earlier'),
                                ),
                                PopupMenuItem(
                                  value: 'down',
                                  enabled:
                                      index + 1 < items.length &&
                                      _formatDate(
                                            items[index + 1]['date']
                                                as DateTime,
                                          ) ==
                                          _formatDate(date),
                                  child: const Text('Move later'),
                                ),
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: Row(
                                    children: [
                                      Icon(Icons.edit_outlined),
                                      SizedBox(width: 8),
                                      Text('Edit'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      Icon(Icons.delete_outline),
                                      SizedBox(width: 8),
                                      Text('Delete'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F6FF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Wrap(
                            spacing: 14,
                            runSpacing: 8,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.calendar_today_outlined,
                                    size: 16,
                                    color: AppColors.primaryBlue,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(_formatDate(date)),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.schedule,
                                    size: 16,
                                    color: AppColors.primaryBlue,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(time),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _actionsDisabled
                                ? null
                                : () => _showCommuteOptions(place, itemId),
                            icon: const Icon(Icons.navigation_outlined),
                            label: const Text('Go Here'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final itinerary = ItineraryData.items;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.event_note_outlined, color: AppColors.accentYellow),
            SizedBox(width: 10),
            Text('My Itinerary'),
          ],
        ),

        actions: [
          IconButton(
            tooltip: 'Refresh itinerary',

            icon: const Icon(Icons.refresh),

            onPressed: _isLoading || _isSaving || _navigationTripActive
                ? null
                : _loadItinerary,
          ),
        ],
      ),

      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
          ? _buildErrorState()
          : ListView(
              padding: const EdgeInsets.all(16),

              children: [
                _buildTripHeader(itinerary.length),
                const SizedBox(height: 16),

                _storageNotice(),

                const SizedBox(height: 16),

                if (_isSaving) ...[
                  const LinearProgressIndicator(),

                  const SizedBox(height: 12),

                  const Text(
                    'Saving itinerary changes...',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),

                  const SizedBox(height: 12),
                ],

                if (itinerary.length >= 2) ...[
                  OutlinedButton.icon(
                    onPressed: _actionsDisabled ? null : _arrangeItinerary,
                    icon: const Icon(Icons.alt_route),
                    label: const Text('Arrange by proximity'),
                  ),
                  const Text('Visit order is separate from scheduled times.'),
                  const SizedBox(height: 12),
                ],
                if (itinerary.isEmpty) _buildEmptyState(),

                ...itinerary.asMap().entries.map((entry) {
                  return _buildItineraryCard(entry.key, entry.value);
                }),

                const SizedBox(height: 12),

                SizedBox(
                  width: double.infinity,

                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accentYellow,
                      foregroundColor: const Color(0xFF173B65),
                    ),
                    onPressed: _actionsDisabled ? null : _showAddPlaceDialog,

                    icon: const Icon(Icons.add),

                    label: const Text('Add Place'),
                  ),
                ),
              ],
            ),
    );
  }
}
