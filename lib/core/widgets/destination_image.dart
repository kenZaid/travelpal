
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../../models/place.dart';

class DestinationImage extends StatelessWidget {
  final Place place;
  final double height;
  final double width;
  final BoxFit fit;
  final BorderRadius borderRadius;

  const DestinationImage({
    super.key,
    required this.place,
    this.height = 160,
    this.width = double.infinity,
    this.fit = BoxFit.cover,
    this.borderRadius = BorderRadius.zero,
  });

  String get _assetPath {
    return 'assets/images/destinations/${place.id}.jpg';
  }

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

  Widget _buildPlaceholder() {
    final color = _categoryColor;

    return Container(
      width: width,
      height: height,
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
          _categoryIcon,
          color: color,
          size: height < 100 ? 32 : 58,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: width,
        height: height,
        child: Image.asset(
          _assetPath,
          width: width,
          height: height,
          fit: fit,
          semanticLabel: place.name,
          errorBuilder: (context, error, stackTrace) {
            return _buildPlaceholder();
          },
        ),
      ),
    );
  }
}
