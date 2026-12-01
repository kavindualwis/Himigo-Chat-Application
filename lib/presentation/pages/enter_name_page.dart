import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/services/firebase_auth_service.dart';
import '../widgets/auth_widgets.dart';

class EnterNamePage extends StatefulWidget {
  const EnterNamePage({Key? key}) : super(key: key);

  @override
  State<EnterNamePage> createState() => _EnterNamePageState();
}

class _EnterNamePageState extends State<EnterNamePage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _authService = FirebaseAuthService();
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _handleContinue() async {
    if (_formKey.currentState!.validate()) {
      setState(() {
        _isLoading = true;
      });

      try {
        final user = _authService.currentUser;
        if (user != null) {
          await _authService.saveUserProfile(
            uid: user.uid,
            name: _nameController.text.trim(),
            email: user.email ?? '',
          );
        }

        if (mounted) {
          Navigator.of(context).pushReplacementNamed('/home');
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error: ${e.toString()}'),
              backgroundColor: Colors.red,
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final isMobile = screenSize.width < 600;

    return Scaffold(
      backgroundColor: AppTheme.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 24 : 40,
            vertical: 20,
          ),
          child: Column(
            children: [
              SizedBox(height: isMobile ? 60 : 80),
              // Decorative element
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppTheme.primaryGreen, AppTheme.accentGreen],
                  ),
                ),
                child: const Icon(
                  Icons.person_add,
                  size: 40,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: isMobile ? 40 : 60),
              Text(
                AppStrings.enterName,
                style: GoogleFonts.poppins(
                  fontSize: isMobile ? 28 : 36,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.darkText,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: isMobile ? 12 : 16),
              Text(
                'We\'d love to know your name to personalize your chat experience',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: AppTheme.lightText,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: isMobile ? 48 : 64),
              Form(
                key: _formKey,
                child: CustomTextField(
                  label: AppStrings.fullName,
                  hint: AppStrings.enterNameHint,
                  controller: _nameController,
                  prefixIcon: const Icon(Icons.edit_outlined),
                  validator: (value) {
                    if (value?.isEmpty ?? true) {
                      return AppStrings.nameRequired;
                    }
                    if (value!.trim().length < 2) {
                      return 'Name must be at least 2 characters';
                    }
                    return null;
                  },
                ),
              ),
              SizedBox(height: isMobile ? 48 : 64),
              CustomButton(
                text: AppStrings.continueButton,
                onPressed: _handleContinue,
                isLoading: _isLoading,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
