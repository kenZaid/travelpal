
import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // ============================================
  // OFFICIAL BRAND COLORS
  // ============================================

  static const Color primaryBlue = Color(0xFF1565C0);
  static const Color accentYellow = Color(0xFFFFC107);
  static const Color secondaryRed = Color(0xFFD32F2F);

  // ============================================
  // SUPPORTING BLUE COLORS
  // ============================================

  static const Color darkBlue = Color(0xFF0D47A1);
  static const Color lightBlue = Color(0xFFE3F2FD);
  static const Color softBlue = Color(0xFFBBDEFB);

  // ============================================
  // BACKGROUND AND SURFACES
  // ============================================

  static const Color background = Color(0xFFF7F9FC);
  static const Color surface = Colors.white;
  static const Color surfaceVariant = Color(0xFFF0F4F8);
  static const Color border = Color(0xFFE0E6ED);
  static const Color divider = Color(0xFFE8EDF2);

  // ============================================
  // TEXT COLORS
  // ============================================

  static const Color textPrimary = Color(0xFF1A1A1A);
  static const Color textSecondary = Color(0xFF616161);
  static const Color textMuted = Color(0xFF757575);
  static const Color textOnPrimary = Colors.white;

  // ============================================
  // STATUS COLORS
  // ============================================

  static const Color success = Color(0xFF2E7D32);
  static const Color successLight = Color(0xFFE8F5E9);

  static const Color warning = Color(0xFFF57C00);
  static const Color warningLight = Color(0xFFFFF8E1);

  static const Color error = secondaryRed;
  static const Color errorLight = Color(0xFFFFEBEE);

  static const Color info = primaryBlue;
  static const Color infoLight = lightBlue;

  // ============================================
  // DESTINATION CATEGORY COLORS
  // ============================================

  static const Color historical = primaryBlue;
  static const Color recreational = success;
  static const Color culinary = warning;
  static const Color lifestyle = Color(0xFF7B1FA2);
  static const Color transport = Color(0xFF455A64);

  // ============================================
  // BRAND GRADIENT
  // ============================================

  static const LinearGradient primaryGradient =
      LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      primaryBlue,
      darkBlue,
    ],
  );
}
