
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/services/local_storage_service.dart';
import '../../core/theme/app_colors.dart';
import '../../models/place.dart';
import '../../models/place_data.dart';

import '../auth/login_page.dart';
import '../itinerary/itinerary_data.dart';
import '../navigation/navigation_state.dart';
import '../places/place_details_page.dart';
import '../places/places_page.dart';
import '../profile/profile_page.dart';

import 'nearby_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _isLoggingOut = false;
  bool _openingProfile = false;

  bool get _busy =>
      _isLoggingOut || _openingProfile;

  // ============================================
  // FEATURED DESTINATIONS
  // ============================================

  static const _featuredIds = [
    'museo_ng_muntinlupa',
    'jamboree_lake',
    'river_park_filinvest',
    'festival_mall',
  ];

  List<Place> get _featuredPlaces {
    final result = <Place>[];

    for (final id in _featuredIds) {
      for (final place in PlaceData.places) {
        if (place.id == id) {
          result.add(place);
          break;
        }
      }
    }

    return result;
  }

  // ============================================
  // NAVIGATION HELPERS
  // ============================================

  void _openTab(int index) {
    if (_busy) return;

    NavigationState.tabIndex.value = index;
  }

  void _openNearby() {
    if (_busy) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const NearbyPage(),
      ),
    );
  }

  void _openCategory(String category) {
    if (_busy) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlacesPage(
          initialCategory: category,
        ),
      ),
    );
  }

  void _openPlace(Place place) {
    if (_busy) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaceDetailsPage(
          place: place,
        ),
      ),
    );
  }

  // ============================================
  // OPEN PROFILE
  // ============================================

  Future<void> _openProfile() async {
    if (_busy) return;

    final userId =
        FirebaseAuth.instance.currentUser?.uid;

    if (userId == null) return;

    setState(() => _openingProfile = true);

    try {
      final logoutRequested =
          await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => const ProfilePage(),
        ),
      );

      if (!mounted) return;

      if (logoutRequested == true &&
          FirebaseAuth.instance.currentUser?.uid ==
              userId) {
        await _logout(context);
      }
    } finally {
      if (mounted) {
        setState(() => _openingProfile = false);
      }
    }
  }

  // ============================================
  // EXISTING LOGOUT PROCEDURE
  // ============================================

  Future<void> _logout(BuildContext context) async {
    if (_isLoggingOut) return;

    setState(() {
      _isLoggingOut = true;
    });

    try {
      final shouldLogout = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Log out?'),
          content: const Text(
            'Are you sure you want to log out?\n\n'
            'TravelPal will attempt to remove locally '
            'cached personal data from this device.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Cancel'),
            ),

            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Log out'),
            ),
          ],
        ),
      );

      if (shouldLogout != true || !context.mounted) {
        return;
      }

      final userId =
          FirebaseAuth.instance.currentUser?.uid;

      bool cacheCleanupFailed = false;

      // Invalidate pending itinerary operations
      // before clearing persistent local storage.

      ItineraryData.clearMemory();

      // Clear account-specific persistent cache.

      if (userId != null) {
        try {
          await LocalStorageService.instance
              .clearUserCache(userId);
        } catch (_) {
          cacheCleanupFailed = true;
        }
      }

      // Prevent signing out a different account.

      if (FirebaseAuth.instance.currentUser?.uid !=
          userId) {
        return;
      }

      ItineraryData.clearMemory();

      NavigationState.destination.value = null;

      await FirebaseAuth.instance.signOut();

      if (FirebaseAuth.instance.currentUser == null) {
        ItineraryData.clearMemory();

        NavigationState.destination.value = null;
        NavigationState.tabIndex.value = 0;
      }

      if (!context.mounted) return;

      if (cacheCleanupFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Signed out, but some local cache data '
              'could not be removed.',
            ),
          ),
        );
      }

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => const LoginPage(),
        ),
        (route) => false,
      );
    } catch (_) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to log out. Please try again.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoggingOut = false;
        });
      }
    }
  }

  // ============================================
  // CATEGORY HELPERS
  // ============================================

  IconData _categoryIcon(String category) {
    switch (category) {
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

  Color _categoryColor(String category) {
    switch (category) {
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

  int _categoryCount(String category) {
    return PlaceData.places
        .where((place) => place.category == category)
        .length;
  }

  // ============================================
  // SECTION HEADINGS
  // ============================================

  Widget _sectionHeader(
    String title, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
        ),

        if (actionLabel != null)
          TextButton(
            onPressed: _busy ? null : onAction,
            child: Text(actionLabel),
          ),
      ],
    );
  }

  // ============================================
  // PERSONALIZED GREETING
  // ============================================

  Widget _buildGreeting() {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, snapshot) {
        final user =
            FirebaseAuth.instance.currentUser;

        final name =
            user?.displayName?.trim() ?? '';

        final firstName = name.isEmpty
            ? 'Explorer'
            : name.split(RegExp(r'\s+')).first;

        return Text(
          'Hello, $firstName!',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: AppColors.lightBlue,
          ),
        );
      },
    );
  }

  // ============================================
  // HERO SECTION
  // ============================================

  Widget _buildHero() {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.vertical(
          bottom: Radius.circular(28),
        ),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(28),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -30,
              right: -35,
              child: Container(
                width: 180,
                height: 180,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0x12FFFFFF),
                ),
              ),
            ),

            Positioned(
              bottom: -50,
              left: -45,
              child: Container(
                width: 150,
                height: 150,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0x0DFFFFFF),
                ),
              ),
            ),

            const Positioned(
              top: 45,
              right: 20,
              child: Icon(
                Icons.explore_outlined,
                size: 105,
                color: Color(0x18FFFFFF),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(
                22, 18, 22, 28,
              ),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  _buildGreeting(),

                  const SizedBox(height: 10),

                  const Text(
                    'Discover\nMuntinlupa',
                    style: TextStyle(
                      fontSize: 36,
                      height: 1.12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      color: Colors.white,
                    ),
                  ),

                  const SizedBox(height: 12),

                  const Text(
                    'Your city. Your journey. '
                    'Your adventure.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: Colors.white,
                    ),
                  ),

                  const SizedBox(height: 18),

                  Container(
                    padding:
                        const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x1FFFFFFF),
                      borderRadius:
                          BorderRadius.circular(30),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          color: AppColors.accentYellow,
                          size: 18,
                        ),

                        const SizedBox(width: 6),

                        Flexible(
                          child: Text(
                            '${PlaceData.places.length} '
                            'destinations to explore',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                              fontWeight:
                                  FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _openTab(2),
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            AppColors.accentYellow,
                        foregroundColor:
                            AppColors.textPrimary,
                        minimumSize:
                            const Size(0, 54),
                      ),
                      icon: const Icon(
                        Icons.explore_outlined,
                      ),
                      label: const Text(
                        'Start Exploring',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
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
  // QUICK ACTION CARD
  // ============================================

  Widget _quickAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(
          color: AppColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 14,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.lightBlue,
                  borderRadius:
                      BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  size: 25,
                  color: AppColors.primaryBlue,
                ),
              ),

              const SizedBox(height: 10),

              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth < 300 ? 2 : 4;

        final width =
            (constraints.maxWidth -
                ((columns - 1) * 10)) /
            columns;

        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SizedBox(
              width: width,
              child: _quickAction(
                icon: Icons.radar,
                label: 'Nearby',
                onTap: _openNearby,
              ),
            ),

            SizedBox(
              width: width,
              child: _quickAction(
                icon: Icons.map_outlined,
                label: 'City Map',
                onTap: () => _openTab(1),
              ),
            ),

            SizedBox(
              width: width,
              child: _quickAction(
                icon: Icons.directions_bus_outlined,
                label: 'Commute',
                onTap: () => _openTab(3),
              ),
            ),

            SizedBox(
              width: width,
              child: _quickAction(
                icon: Icons.calendar_month_outlined,
                label: 'Plan Trip',
                onTap: () => _openTab(4),
              ),
            ),
          ],
        );
      },
    );
  }

  // ============================================
  // DESTINATION PLACEHOLDER
  // ============================================

  Widget _destinationPlaceholder(Place place) {
    final color = _categoryColor(place.category);

    return Container(
      height: 130,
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
        child: Icon(
          _categoryIcon(place.category),
          size: 58,
          color: color,
        ),
      ),
    );
  }

  // ============================================
  // FEATURED DESTINATION CARD
  // ============================================

  Widget _featuredCard(Place place) {
    final color = _categoryColor(place.category);

    return SizedBox(
      width: 200,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _busy
              ? null
              : () => _openPlace(place),
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              _destinationPlaceholder(place),

              Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding:
                          const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(
                          alpha: 0.10,
                        ),
                        borderRadius:
                            BorderRadius.circular(20),
                      ),
                      child: Text(
                        place.category,
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),

                    const SizedBox(height: 9),

                    Text(
                      place.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),

                    const SizedBox(height: 8),

                    const Row(
                      children: [
                        Icon(
                          Icons.location_on_outlined,
                          color: AppColors.secondaryRed,
                          size: 15,
                        ),

                        SizedBox(width: 4),

                        Expanded(
                          child: Text(
                            'Muntinlupa City',
                            style: TextStyle(
                              fontSize: 11,
                              color:
                                  AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'View details',
                            style: TextStyle(
                              color:
                                  AppColors.primaryBlue,
                              fontSize: 12,
                              fontWeight:
                                  FontWeight.w600,
                            ),
                          ),
                        ),

                        const Icon(
                          Icons.arrow_forward,
                          size: 17,
                          color: AppColors.primaryBlue,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeaturedDestinations() {
    final places = _featuredPlaces;

    if (places.isEmpty) {
      return const Text(
        'No featured destinations available.',
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < places.length; i++) ...[
            _featuredCard(places[i]),

            if (i < places.length - 1)
              const SizedBox(width: 12),
          ],
        ],
      ),
    );
  }

  // ============================================
  // CATEGORY CARD
  // ============================================

  Widget _categoryCard(String category) {
    final color = _categoryColor(category);
    final count = _categoryCount(category);

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(
          color: AppColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _busy
            ? null
            : () => _openCategory(category),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(
                    alpha: 0.10,
                  ),
                  borderRadius:
                      BorderRadius.circular(12),
                ),
                child: Icon(
                  _categoryIcon(category),
                  color: color,
                  size: 23,
                ),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      category,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      '$count ${count == 1 ? 'place' : 'places'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategories() {
    const categories = [
      'Historical',
      'Recreational',
      'Culinary',
      'Lifestyle',
      'Transport',
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth >= 750
                ? 3
                : constraints.maxWidth >= 300
                    ? 2
                    : 1;

        final width =
            (constraints.maxWidth -
                ((columns - 1) * 12)) /
            columns;

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: categories.map((category) {
            return SizedBox(
              width: width,
              child: _categoryCard(category),
            );
          }).toList(),
        );
      },
    );
  }

  // ============================================
  // ITINERARY PROMOTION
  // ============================================

  Widget _buildItineraryBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.lightBlue,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.softBlue,
        ),
      ),
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.primaryBlue,
              borderRadius:
                  BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.event_available_outlined,
              color: Colors.white,
              size: 27,
            ),
          ),

          const SizedBox(height: 16),

          const Text(
            'Ready for your next adventure?',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              height: 1.3,
              color: AppColors.darkBlue,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Organize your destinations and create '
            'your own itinerary around Muntinlupa.',
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),

          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () => _openTab(4),
              icon: const Icon(
                Icons.calendar_month_outlined,
              ),
              label: const Text('Plan My Trip'),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // HISTORICAL DISCOVERIES
  // ============================================

  Widget _buildHistoricalBanner() {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _busy
            ? null
            : () => _openCategory('Historical'),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.warningLight,
                  borderRadius:
                      BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.history_edu_outlined,
                  color: AppColors.darkBlue,
                  size: 30,
                ),
              ),

              const SizedBox(width: 14),

              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Discover Our Heritage',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      'Explore ${_categoryCount('Historical')} '
                      'historical destinations.',
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),

              const Icon(
                Icons.chevron_right,
                color: AppColors.primaryBlue,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================
  // HOME DASHBOARD
  // ============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primaryBlue,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.explore,
              color: AppColors.accentYellow,
              size: 28,
            ),

            SizedBox(width: 8),

            Text(
              'TravelPal',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),

        actions: [
          IconButton(
            tooltip: 'My Profile',
            icon: const Icon(
              Icons.account_circle_outlined,
              size: 28,
            ),
            onPressed: _busy
                ? null
                : _openProfile,
          ),

          IconButton(
            tooltip: 'Log out',
            icon: _isLoggingOut
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.logout),
            onPressed: _busy
                ? null
                : () => _logout(context),
          ),

          const SizedBox(width: 6),
        ],
      ),

      body: SafeArea(
        top: false,
        bottom: false,
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: 1000,
              ),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.stretch,
                children: [
                  // ==========================
                  // HERO
                  // ==========================

                  _buildHero(),

                  Padding(
                    padding:
                        const EdgeInsets.fromLTRB(
                      16, 24, 16, 24,
                    ),
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.stretch,
                      children: [
                        // ======================
                        // QUICK ACTIONS
                        // ======================

                        _sectionHeader(
                          'Quick Actions',
                        ),

                        const SizedBox(height: 14),

                        _buildQuickActions(),

                        const SizedBox(height: 26),

                        // ======================
                        // FEATURED DESTINATIONS
                        // ======================

                        _sectionHeader(
                          'Featured Destinations',
                          actionLabel: 'See all',
                          onAction: () => _openTab(2),
                        ),

                        const SizedBox(height: 12),

                        _buildFeaturedDestinations(),

                        const SizedBox(height: 28),

                        // ======================
                        // DESTINATION CATEGORIES
                        // ======================

                        _sectionHeader(
                          'Explore by Category',
                        ),

                        const SizedBox(height: 14),

                        _buildCategories(),

                        const SizedBox(height: 28),

                        // ======================
                        // HISTORICAL DISCOVERIES
                        // ======================

                        _sectionHeader(
                          'Historical Discoveries',
                        ),

                        const SizedBox(height: 12),

                        _buildHistoricalBanner(),

                        const SizedBox(height: 24),

                        // ======================
                        // ITINERARY BANNER
                        // ======================

                        _buildItineraryBanner(),

                        const SizedBox(height: 24),

                        // ======================
                        // FOOTER
                        // ======================

                        const Center(
                          child: Text(
                            'TravelPal • Explore Muntinlupa',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),

                        const SizedBox(height: 8),

                        const Text(
                          'Confirm destination access, '
                          'opening hours and local conditions '
                          'before traveling.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
