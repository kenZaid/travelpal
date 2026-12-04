import 'package:flutter/foundation.dart';

import '../../models/place.dart';

// Keeps the "current destination" and the "current tab" in one place
// so different pages can share them.
class NavigationState {
  NavigationState._();

  // The place the user is currently travelling to (null = none).
  static final ValueNotifier<Place?> destination =
      ValueNotifier<Place?>(null);

  // Which bottom tab is selected (0 = Home, 1 = Map, ...).
  static final ValueNotifier<int> tabIndex = ValueNotifier<int>(0);
}