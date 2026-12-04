
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/place.dart';
import '../../models/place_data.dart';
import 'place_details_page.dart';

class PlacesPage extends StatefulWidget {
  final String initialCategory;

  const PlacesPage({
    super.key,
    this.initialCategory = 'All',
  });

  @override
  State<PlacesPage> createState() => _PlacesPageState();
}

class _PlacesPageState extends State<PlacesPage> {
  final TextEditingController _search =
      TextEditingController();

  String _category = 'All';
  String _query = '';

  static const _categories = [
    'All',
    'Historical',
    'Recreational',
    'Culinary',
    'Lifestyle',
    'Transport',
  ];

  @override
  void initState() {
    super.initState();

    if (_categories.contains(widget.initialCategory)) {
      _category = widget.initialCategory;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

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

  void _resetFilters() {
    _search.clear();

    setState(() {
      _query = '';
      _category = 'All';
    });
  }

  List<Place> get _filteredPlaces {
    return PlaceData.places.where((place) {
      final matchesCategory =
          _category == 'All' ||
          place.category == _category;

      final searchable =
          '${place.name} ${place.category} '
          '${place.description} ${place.address}'
              .toLowerCase();

      return matchesCategory &&
          searchable.contains(_query);
    }).toList();
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        20, 12, 20, 24,
      ),
      decoration: const BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.vertical(
          bottom: Radius.circular(24),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Discover Muntinlupa',
            style: TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Explore local attractions, heritage, '
            'food, and lifestyle destinations.',
            style: TextStyle(
              color: AppColors.lightBlue,
              fontSize: 14,
              height: 1.5,
            ),
          ),

          const SizedBox(height: 18),

          TextField(
            controller: _search,
            onChanged: (value) {
              setState(() {
                _query = value.trim().toLowerCase();
              });
            },
            decoration: InputDecoration(
              hintText: 'Search destinations',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _search.clear();

                        setState(() {
                          _query = '';
                        });
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ),
      child: Row(
        children: _categories.map((category) {
          final selected = _category == category;

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: Icon(
                category == 'All'
                    ? Icons.apps
                    : _categoryIcon(category),
                size: 17,
                color: selected
                    ? AppColors.darkBlue
                    : AppColors.textSecondary,
              ),
              label: Text(category),
              selected: selected,
              selectedColor: AppColors.accentYellow,
              showCheckmark: false,
              onSelected: (_) {
                setState(() {
                  _category = category;
                });
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildResultHeader(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        16, 8, 16, 8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  '$count ${count == 1 ? 'destination' : 'destinations'}',
                  style: const TextStyle(
                    color: AppColors.primaryBlue,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  'Showing $count of '
                  '${PlaceData.places.length} places',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),

          if (_category != 'All' || _query.isNotEmpty)
            TextButton.icon(
              onPressed: _resetFilters,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Reset'),
            ),
        ],
      ),
    );
  }

  Widget _buildNotice() {
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: 16,
      ),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            color: AppColors.darkBlue,
            size: 20,
          ),

          SizedBox(width: 10),

          Expanded(
            child: Text(
              'Confirm destination access, opening '
              'hours, and entrances before visiting.',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: 48,
        horizontal: 24,
      ),
      child: Column(
        children: [
          Container(
            width: 90,
            height: 90,
            decoration: const BoxDecoration(
              color: AppColors.lightBlue,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.search_off,
              color: AppColors.primaryBlue,
              size: 44,
            ),
          ),

          const SizedBox(height: 20),

          const Text(
            'No matching destinations',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Try another keyword or select '
            'a different category.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondary,
            ),
          ),

          const SizedBox(height: 18),

          OutlinedButton.icon(
            onPressed: _resetFilters,
            icon: const Icon(Icons.refresh),
            label: const Text('Reset Filters'),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceCard(Place place) {
    final color = _categoryColor(place.category);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  PlaceDetailsPage(place: place),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              Container(
                width: 88,
                height: 100,
                decoration: BoxDecoration(
                  borderRadius:
                      BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      color.withValues(alpha: 0.08),
                      color.withValues(alpha: 0.20),
                    ],
                  ),
                ),
                child: Icon(
                  _categoryIcon(place.category),
                  color: color,
                  size: 40,
                ),
              ),

              const SizedBox(width: 14),

              Expanded(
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
                        place.category.isEmpty
                            ? 'Uncategorized'
                            : place.category,
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      place.name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      place.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),

                    const SizedBox(height: 10),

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

                    const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'View destination',
                            style: TextStyle(
                              color:
                                  AppColors.primaryBlue,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),

                        Icon(
                          Icons.arrow_forward,
                          size: 18,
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

  @override
  Widget build(BuildContext context) {
    final places = _filteredPlaces;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore Destinations'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: 1000,
          ),
          child: CustomScrollView(
            keyboardDismissBehavior:
                ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: _buildHeader(),
              ),

              const SliverToBoxAdapter(
                child: SizedBox(height: 18),
              ),

              SliverToBoxAdapter(
                child: _buildCategoryFilters(),
              ),

              SliverToBoxAdapter(
                child: _buildResultHeader(
                  places.length,
                ),
              ),

              SliverToBoxAdapter(
                child: _buildNotice(),
              ),

              if (places.isEmpty)
                SliverToBoxAdapter(
                  child: _buildEmptyState(),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        return _buildPlaceCard(
                          places[index],
                        );
                      },
                      childCount: places.length,
                    ),
                  ),
                ),

              const SliverToBoxAdapter(
                child: SizedBox(height: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
