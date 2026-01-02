import 'package:ar_measurement/screens/homescreen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'bloc/app_state_bloc.dart';
import 'bloc/app_state_event.dart';
import 'bloc/recent_floor_plans_bloc.dart';
import 'bloc/recent_floor_plans_event.dart';
import 'bloc/upload_bloc.dart';
import 'bloc/room_plans_bloc.dart';
import 'widgets/usdz_path_updater_widget.dart';
import 'services/preferences_service.dart';
import 'services/device_detection_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize preferences
  await PreferencesService.initialize();

  runApp(const ARMeasurementApp());
}

class ARMeasurementApp extends StatelessWidget {
  const ARMeasurementApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => AppStateBloc()..add(LoadDeviceCapabilities()),
        ),
        BlocProvider(
          create: (context) =>
              RecentFloorPlansBloc()..add(const LoadRecentFloorPlans()),
        ),
        BlocProvider(
          create: (context) => UploadBloc(),
        ),
        BlocProvider(
          create: (context) => RoomPlansBloc(),
        ),
      ],
      child: MaterialApp(
        title: 'AR House Measurement',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF6366F1),
            brightness: Brightness.light,
          ),
          appBarTheme: const AppBarTheme(
            centerTitle: true,
            elevation: 0,
            scrolledUnderElevation: 0,
          ),
          cardTheme: CardThemeData(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF6366F1),
            brightness: Brightness.dark,
          ),
          appBarTheme: const AppBarTheme(
            centerTitle: true,
            elevation: 0,
            scrolledUnderElevation: 0,
          ),
          cardTheme: CardThemeData(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        routes: {
          '/': (context) => const SplashContent(),
          '/home': (context) => const HomeScreen(),
          '/usdz-updater': (context) => const UsdzPathUpdaterWidget(),
        },
      ),
    );
  }
}

class SplashContent extends StatefulWidget {
  const SplashContent({super.key});

  @override
  State<SplashContent> createState() => _SplashContentState();
}

class _SplashContentState extends State<SplashContent> {
  bool _hasLiDAR = false;
  bool _isChecking = true;

  @override
  void initState() {
    super.initState();
    _checkLiDARSupport();
  }

  Future<void> _checkLiDARSupport() async {
    try {
      final capabilities = await DeviceDetectionService.getDeviceCapabilities();
      if (mounted) {
        setState(() {
          _hasLiDAR = capabilities.hasLiDAR;
          _isChecking = false;
        });

        // Only navigate to home screen if LiDAR is supported
        if (_hasLiDAR) {
          // Wait for splash duration then navigate
          Future.delayed(const Duration(seconds: 3), () {
            if (mounted) {
              Navigator.of(context).pushReplacementNamed('/home');
            }
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasLiDAR = false;
          _isChecking = false;
        });
        // Don't navigate if there's an error checking capabilities
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A1A), // Matte black
      body: Stack(
        children: [
          // Centered logo
          Center(
            child: Image.asset(
              'assets/icons/logo.png',
              width: 300,
              height: 300,
              fit: BoxFit.contain,
            ),
          ),
          // Message at bottom if LiDAR is not supported
          if (!_isChecking && !_hasLiDAR)
            Positioned(
              bottom: 40,
              left: 0,
              right: 0,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: const Text(
                  'LiDAR not supported on this device. Features will not work.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
