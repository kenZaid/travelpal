
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'core/services/connectivity_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/login_page.dart';
import 'features/auth/register_page.dart';
import 'features/auth/welcome_page.dart';
import 'features/home/home_page.dart';
import 'features/map/map_page.dart';
import 'features/places/places_page.dart';
import 'features/commute/commute_page.dart';
import 'features/itinerary/itinerary_page.dart';
import 'features/history/history_page.dart';
import 'features/navigation/navigation_state.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const TravelPalApp());
}

class TravelPalApp extends StatelessWidget {
  const TravelPalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TravelPal',
      theme: AppTheme.lightTheme,
      home: const AuthGate(),
      routes: {
        '/login': (_) => const LoginPage(),
        '/register': (_) => const RegisterPage(),
        '/welcome': (_) => const WelcomePage(),
        '/home': (_) => const MainNavigationPage(),
      },
    );
  }
}

/// Decides which screen to show based on the Firebase auth state.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(),
            ),
          );
        }

        final user = snapshot.data;

        if (user != null && user.emailVerified) {
          return const WelcomePage();
        }

        return const LoginPage();
      },
    );
  }
}

class MainNavigationPage extends StatefulWidget {
  const MainNavigationPage({super.key});

  @override
  State<MainNavigationPage> createState() =>
      _MainNavigationPageState();
}

class _MainNavigationPageState extends State<MainNavigationPage> {
  int _currentIndex = 0;

  // Network connectivity state.
  NetworkStatus _networkStatus = NetworkStatus.unknown;

  StreamSubscription<NetworkStatus>? _networkSubscription;

  // Prevents an older initial check from overriding
  // a newer connectivity event.
  int _networkRevision = 0;

  final List<Widget> _pages = const [
    HomePage(),
    MapPage(),
    PlacesPage(),
    CommutePage(),
    ItineraryPage(),
    HistoryPage(),
  ];

  @override
  void initState() {
    super.initState();

    // Fresh start every time the main app opens.
    NavigationState.destination.value = null;
    NavigationState.tabIndex.value = 0;

    NavigationState.tabIndex.addListener(_onTabRequested);

    // Start monitoring network connectivity.
    _initializeConnectivity();
  }

  Future<void> _initializeConnectivity() async {
    final service = ConnectivityService.instance;

    // Listen for network changes.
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

    // Check the initial network status.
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
    NavigationState.tabIndex.removeListener(_onTabRequested);

    // Stop listening when the main navigation page closes.
    _networkSubscription?.cancel();

    super.dispose();
  }

  // Runs whenever any page asks to switch tabs.
  void _onTabRequested() {
    final requested = NavigationState.tabIndex.value;

    if (requested < 0 || requested >= _pages.length) {
      return;
    }

    if (mounted && requested != _currentIndex) {
      setState(() {
        _currentIndex = requested;
      });
    }
  }

  Widget _buildNetworkBanner() {
    if (_networkStatus != NetworkStatus.offline) {
      return const SizedBox.shrink();
    }

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFFFFF3CD),
          border: Border(
            top: BorderSide(
              color: Color(0xFFFFD966),
            ),
          ),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.wifi_off,
              color: Color(0xFF856404),
              size: 24,
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No network connection',
                    style: TextStyle(
                      color: Color(0xFF856404),
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'You can still browse locally available information. '
                    'Some online features may be unavailable.',
                    style: TextStyle(
                      color: Color(0xFF856404),
                      fontSize: 12,
                      height: 1.4,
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: _pages[_currentIndex],
          ),

          // Visible across all six main navigation tabs.
          _buildNetworkBanner(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          NavigationState.tabIndex.value = index;
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.place_outlined),
            selectedIcon: Icon(Icons.place),
            label: 'Places',
          ),
          NavigationDestination(
            icon: Icon(Icons.directions_bus_outlined),
            selectedIcon: Icon(Icons.directions_bus),
            label: 'Commute',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note),
            label: 'Itinerary',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'History',
          ),
        ],
      ),
    );
  }
}
