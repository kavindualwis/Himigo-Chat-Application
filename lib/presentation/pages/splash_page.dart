import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../data/services/preferences_service.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({Key? key}) : super(key: key);

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    _checkLoginStatus();
  }

  Future<void> _checkLoginStatus() async {
    try {
      // Initialize preferences
      final preferencesService = PreferencesService();
      await preferencesService.init();

      await Future.delayed(const Duration(milliseconds: 500));

      if (!mounted) return;

      // Check if user is logged in
      final isLoggedIn = preferencesService.isLoggedIn();

      if (isLoggedIn) {
        // Check if user has set name
        final userName = preferencesService.getUserName();
        final userId = preferencesService.getUserId();

        // Only go to home if both name and userId exist
        if (userName != null &&
            userName.isNotEmpty &&
            userId != null &&
            userId.isNotEmpty) {
          // Navigate to home
          if (mounted) {
            Navigator.of(context).pushReplacementNamed('/home');
          }
        } else {
          // Navigate to enter name (user registered but hasn't set name yet)
          if (mounted) {
            Navigator.of(context).pushReplacementNamed('/enter-name');
          }
        }
      } else {
        // Navigate to login
        if (mounted) {
          Navigator.of(context).pushReplacementNamed('/login');
        }
      }
    } catch (e) {
      // On error, go to login
      if (mounted) {
        Navigator.of(context).pushReplacementNamed('/login');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppTheme.primaryGreen, AppTheme.accentGreen],
                ),
              ),
              child: const Icon(Icons.chat, size: 50, color: Colors.white),
            ),
            const SizedBox(height: 24),
            Text(
              'Himigo Chat',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppTheme.primaryGreen,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 48),
            const SizedBox(
              width: 40,
              height: 40,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(
                  AppTheme.primaryGreen,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
