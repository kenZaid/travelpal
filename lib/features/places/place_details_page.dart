
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/services/connectivity_service.dart';
import '../../models/place.dart';
import '../itinerary/itinerary_data.dart';
import '../navigation/navigation_state.dart';

class PlaceDetailsPage extends StatefulWidget {
  final Place place;

  const PlaceDetailsPage({
    super.key,
    required this.place,
  });

  @override
  State<PlaceDetailsPage> createState() =>
      _PlaceDetailsPageState();
}

class _PlaceDetailsPageState
    extends State<PlaceDetailsPage> {
  NetworkStatus _networkStatus =
      NetworkStatus.unknown;

  StreamSubscription<NetworkStatus>?
      _networkSubscription;

  int _networkRevision = 0;

  bool _isAdding = false;

  Place get place => widget.place;

  bool get _isOnline =>
      _networkStatus == NetworkStatus.connected;

  bool get _actionsDisabled =>
      !_isOnline || _isAdding;

  // ============================================
  // CONNECTIVITY MONITORING
  // ============================================

  @override
  void initState() {
    super.initState();
    _initializeConnectivity();
  }

  Future<void> _initializeConnectivity() async {
    final service = ConnectivityService.instance;

    _networkSubscription = service.statusStream.listen(
      (status) {
        _networkRevision++;
        _updateNetworkStatus(status);
      },
      onError: (Object error) {
        _networkRevision++;
        _updateNetworkStatus(NetworkStatus.unknown);
      },
    );

    final revision = _networkRevision;

    final initialStatus = await service.checkStatus();

    if (!mounted || revision != _networkRevision) {
      return;
    }

    _updateNetworkStatus(initialStatus);
  }

  void _updateNetworkStatus(NetworkStatus status) {
    if (!mounted || status == _networkStatus) {
      return;
    }

    setState(() {
      _networkStatus = status;
    });
  }

  @override
  void dispose() {
    _networkSubscription?.cancel();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  Future<bool> _confirmConnection() async {
    final revision = _networkRevision;

    final status =
        await ConnectivityService.instance.checkStatus();

    if (!mounted) return false;

    if (revision == _networkRevision) {
      _updateNetworkStatus(status);
    }

    if (!_isOnline) {
      _showMessage(
        'An internet connection is required '
        'for this action.',
      );

      return false;
    }

    return true;
  }

  // ============================================
  // DESTINATION NAVIGATION
  // ============================================

  Future<void> _goHere() async {
    if (_actionsDisabled) return;

    if (!await _confirmConnection()) return;

    if (!mounted || _actionsDisabled) return;

    NavigationState.destination.value = place;
    NavigationState.tabIndex.value = 1;

    Navigator.of(context).popUntil(
      (route) => route.isFirst,
    );
  }

  // ============================================
  // ADD TO ITINERARY
  // ============================================

  Future<void> _addToItinerary() async {
    if (_actionsDisabled) return;

    setState(() {
      _isAdding = true;
    });

    try {
      if (!await _confirmConnection()) return;

      if (!mounted) return;

      final now = DateTime.now();

      final today = DateTime(
        now.year,
        now.month,
        now.day,
      );

      final date = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: today.add(
          const Duration(days: 365),
        ),
        initialDate: today,
      );

      if (date == null || !mounted) {
        return;
      }

      if (!await _confirmConnection()) return;

      if (!mounted) return;

      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
      );

      if (time == null || !mounted) {
        return;
      }

      if (!await _confirmConnection()) return;

      if (!mounted) return;

      final formattedTime = time.format(context);

      await ItineraryData.addPlace(
        place: place.name,
        description: place.description,
        date: date,
        time: formattedTime,
      );

      if (!mounted) return;

      _showMessage(
        'Added to itinerary successfully!',
      );
    } on StateError catch (error) {
      if (!mounted) return;

      _showMessage(error.message);
    } catch (_) {
      if (!mounted) return;

      _showMessage(
        'Unable to confirm the addition. '
        'Refresh your itinerary before retrying.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _isAdding = false;
        });
      }
    }
  }

  // ============================================
  // CATEGORY DESIGN
  // ============================================

  IconData get _categoryIcon {
    switch (place.category) {
      case 'Historical':
        return Icons.account_balance_outlined;
      case 'Recreational':
        return Icons.park_outlined;
      case 'Culinary':
        return Icons.restaurant;
      case 'Lifestyle':
        return Icons.shopping_bag_outlined;
      case 'Transport':
        return Icons.directions_bus_outlined;
      default:
        return Icons.location_on_outlined;
    }
  }

  Color get _categoryColor {
    switch (place.category) {
      case 'Historical':
        return AppColors.historical;
      case 'Recreational':
        return AppColors.recreational;
      case 'Culinary':
        return AppColors.culinary;
      case 'Lifestyle':
        return AppColors.lifestyle;
      case 'Transport':
        return AppColors.transport;
      default:
        return AppColors.primaryBlue;
    }
  }

  // ============================================
  // OFFLINE NOTICE
  // ============================================

  Widget _buildOfflineNotice() {
    if (_isOnline) {
      return const SizedBox.shrink();
    }

    final isOffline =
        _networkStatus == NetworkStatus.offline;

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.warningLight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.accentYellow,
          ),
        ),
        child: Row(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.wifi_off,
              color: Color(0xFF856404),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    isOffline
                        ? 'Offline destination information'
                        : 'Connection not confirmed',
                    style: const TextStyle(
                      color: Color(0xFF856404),
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 6),

                  const Text(
                    'You are viewing locally available '
                    'information. Reconnect to access '
                    'navigation and itinerary actions.',
                    style: TextStyle(
                      color: Color(0xFF856404),
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================
  // DESTINATION IMAGE / PLACEHOLDER
  // ============================================

  Widget _buildImagePlaceholder(String message) {
    final color = _categoryColor;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.08),
            color.withValues(alpha: 0.20),
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment:
                MainAxisAlignment.center,
            children: [
              Icon(
                _categoryIcon,
                size: 76,
                color: color,
              ),

              const SizedBox(height: 14),

              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceImage() {
    final hasImage =
        place.imageUrl.trim().isNotEmpty;

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        width: double.infinity,
        height: 230,
        child: !hasImage
            ? _buildImagePlaceholder(
                'Destination photograph pending',
              )
            : !_isOnline
                ? _buildImagePlaceholder(
                    'Destination image unavailable offline',
                  )
                : Image.network(
                    place.imageUrl,
                    fit: BoxFit.cover,
                    semanticLabel: place.name,
                    loadingBuilder: (
                      context,
                      child,
                      loadingProgress,
                    ) {
                      if (loadingProgress == null) {
                        return child;
                      }

                      return const Center(
                        child: CircularProgressIndicator(),
                      );
                    },
                    errorBuilder: (
                      context,
                      error,
                      stackTrace,
                    ) {
                      return _buildImagePlaceholder(
                        'Unable to load destination image',
                      );
                    },
                  ),
      ),
    );
  }

  Widget _buildCategory() {
    final color = _categoryColor;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _categoryIcon,
            color: color,
            size: 16,
          ),

          const SizedBox(width: 6),

          Text(
            place.category.trim().isEmpty
                ? 'Uncategorized'
                : place.category,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // DESTINATION HEADER
  // ============================================

  Widget _buildDestinationHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPlaceImage(),

        const SizedBox(height: 20),

        _buildCategory(),

        const SizedBox(height: 12),

        Text(
          place.name,
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            height: 1.2,
            letterSpacing: -0.5,
            color: AppColors.textPrimary,
          ),
        ),

        const SizedBox(height: 12),

        Row(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.location_on_outlined,
              color: AppColors.secondaryRed,
              size: 22,
            ),

            const SizedBox(width: 8),

            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    place.address.trim().isNotEmpty
                        ? place.address
                        : 'Muntinlupa City',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),

                  if (place.address.trim().isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Specific address not yet available.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ============================================
  // REUSABLE INFORMATION CARD
  // ============================================

  Widget _buildInfoCard({
    required IconData icon,
    required String title,
    required String content,
    required String fallback,
  }) {
    final hasContent = content.trim().isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.lightBlue,
                    borderRadius:
                        BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: AppColors.primaryBlue,
                    size: 23,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            Text(
              hasContent ? content : fallback,
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: AppColors.textSecondary,
                fontStyle: hasContent
                    ? FontStyle.normal
                    : FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================
  // GEOGRAPHIC COORDINATES
  // ============================================

  Widget _coordinateValue(
    String label,
    double value,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textSecondary,
          ),
        ),

        const SizedBox(height: 6),

        SelectableText(
          value.toStringAsFixed(6),
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.darkBlue,
          ),
        ),
      ],
    );
  }

  Widget _buildCoordinates() {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(
          Icons.my_location,
          color: AppColors.primaryBlue,
        ),
        title: const Text(
          'Geographic Coordinates',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: const Text(
          'View stored destination location',
          style: TextStyle(
            fontSize: 12,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          18, 4, 18, 18,
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.lightBlue,
              borderRadius: BorderRadius.circular(12),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 240) {
                  return Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      _coordinateValue(
                        'Latitude',
                        place.latitude,
                      ),

                      const SizedBox(height: 16),

                      _coordinateValue(
                        'Longitude',
                        place.longitude,
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(
                      child: _coordinateValue(
                        'Latitude',
                        place.latitude,
                      ),
                    ),

                    Expanded(
                      child: _coordinateValue(
                        'Longitude',
                        place.longitude,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 12),

          const Text(
            'Stored destination coordinates. '
            'Exact entrances and access points '
            'may differ.',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // VISITOR INFORMATION
  // ============================================

  Widget _buildVisitorNotice() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Row(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            color: AppColors.darkBlue,
          ),

          SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  'Before You Visit',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),

                SizedBox(height: 6),

                Text(
                  'Confirm opening hours, visitor access, '
                  'entrances, and local conditions '
                  'before traveling.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocalDataNotice() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.lightBlue,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Row(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.storage,
            color: AppColors.primaryBlue,
          ),

          SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  'Available Offline',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.darkBlue,
                  ),
                ),

                SizedBox(height: 6),

                Text(
                  'Locally stored destination information '
                  'can be viewed without an internet '
                  'connection.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // DESTINATION ACTIONS
  // ============================================

  Widget _buildActions() {
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(
          16, 12, 16, 12,
        ),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(
              color: AppColors.border,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Color(0x08000000),
              blurRadius: 12,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 1000,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final goButton = FilledButton.icon(
                      onPressed: _actionsDisabled
                          ? null
                          : _goHere,
                      icon: const Icon(Icons.navigation),
                      label: const Text('Go Here'),
                    );

                    final itineraryButton =
                        OutlinedButton.icon(
                      onPressed: _actionsDisabled
                          ? null
                          : _addToItinerary,
                      icon: _isAdding
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(
                              Icons.calendar_month_outlined,
                            ),
                      label: Text(
                        _isAdding
                            ? 'Adding...'
                            : 'Add to Itinerary',
                      ),
                    );

                    if (constraints.maxWidth < 420) {
                      return Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.stretch,
                        children: [
                          goButton,

                          const SizedBox(height: 10),

                          itineraryButton,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: goButton),

                        const SizedBox(width: 12),

                        Expanded(child: itineraryButton),
                      ],
                    );
                  },
                ),

                if (!_isOnline) ...[
                  const SizedBox(height: 10),

                  const Text(
                    'Reconnect to enable these actions.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================
  // DESTINATION DETAILS PAGE
  // ============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Destination Details'),
      ),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 1000,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.stretch,
                children: [
                  _buildOfflineNotice(),

                  _buildDestinationHeader(),

                  const SizedBox(height: 24),

                  _buildInfoCard(
                    icon: Icons.info_outline,
                    title: 'About This Destination',
                    content: place.description,
                    fallback:
                        'Destination description '
                        'is not yet available.',
                  ),

                  _buildInfoCard(
                    icon: Icons.history_edu_outlined,
                    title: 'History',
                    content: place.history,
                    fallback:
                        'Detailed historical information '
                        'is not yet available.',
                  ),

                  _buildInfoCard(
                    icon: Icons.access_time,
                    title: 'Opening Hours',
                    content: place.openingHours,
                    fallback:
                        'Opening hours are not yet available. '
                        'Confirm before visiting.',
                  ),

                  _buildCoordinates(),

                  const SizedBox(height: 8),

                  _buildVisitorNotice(),

                  const SizedBox(height: 12),

                  _buildLocalDataNotice(),

                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildActions(),
    );
  }
}
