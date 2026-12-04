enum NavigationMode {
  walking,
  motorcycle,
  tricycle,
  jeepney,
  privateCar,
}

extension NavigationModeExtension on NavigationMode {
  String get label {
    switch (this) {
      case NavigationMode.walking:
        return 'Walking';
      case NavigationMode.motorcycle:
        return 'Motorcycle';
      case NavigationMode.tricycle:
        return 'Tricycle';
      case NavigationMode.jeepney:
        return 'Jeepney';
      case NavigationMode.privateCar:
        return 'Private Car';
    }
  }

  bool get avoidExpressways {
    switch (this) {
      case NavigationMode.walking:
      case NavigationMode.motorcycle:
      case NavigationMode.tricycle:
      case NavigationMode.jeepney:
        return true;
      case NavigationMode.privateCar:
        return false;
    }
  }

  bool get requiresVerifiedCommuteRoute {
    return this == NavigationMode.jeepney;
  }

  bool get requiresPedestrianAccess {
    return this == NavigationMode.walking;
  }

  bool get requiresLocalRoadRestrictions {
    return this == NavigationMode.tricycle;
  }
}
