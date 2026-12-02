import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'core/constants/app_colors.dart';
import 'core/database/database_helper.dart';
import 'core/storage/local_file_manager.dart';
import 'screens/home_screen.dart';
import 'screens/closet_screen.dart';
import 'screens/weather_outfit_screen.dart';
import 'screens/clothes_add_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Bound decoded image cache to avoid OOM when rendering 50+ transparent PNGs.
  PaintingBinding.instance.imageCache.maximumSize = 120;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 * 1024 * 1024;

  // 1. Initialize local SQLite database schema (Hybrid Local-First)
  try {
    await DatabaseHelper.instance.database;
    debugPrint("SmartCloset: SQLite Database initialized successfully.");
  } catch (e) {
    debugPrint("SmartCloset: Database initialization notice: $e");
  }

  // 2. Ensure sandbox file directory exists
  try {
    await LocalFileManager.instance.init();
    debugPrint("SmartCloset: Local file sandbox initialized.");
  } catch (e) {
    debugPrint("SmartCloset: Sandbox initialization notice: $e");
  }

  runApp(const ProviderScope(child: SmartClosetApp()));
}

class SmartClosetApp extends StatelessWidget {
  const SmartClosetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Closet',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const MainNavigationScreen(),
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(
        onNavigateToCloset: () {
          setState(() {
            _currentIndex = 1;
          });
        },
      ),
      const ClosetScreen(),
      const WeatherOutfitScreen(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const ClothesAddScreen()),
          );
        },
        backgroundColor: AppColors.primary,
        elevation: 2,
        child: const Icon(Icons.add_a_photo_rounded, color: Colors.white),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.miniEndFloat,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: "홈",
          ),
          NavigationDestination(
            icon: Icon(Icons.checkroom_outlined),
            selectedIcon: Icon(Icons.checkroom_rounded),
            label: "옷장",
          ),
          NavigationDestination(
            icon: Icon(Icons.wb_sunny_outlined),
            selectedIcon: Icon(Icons.wb_sunny_rounded),
            label: "날씨 코디",
          ),
        ],
      ),
    );
  }
}
