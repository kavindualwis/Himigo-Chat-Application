import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'preferences_service.dart';
import 'status_service.dart';

class FirebaseAuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  late PreferencesService _preferencesService;

  FirebaseAuthService() {
    _initializePreferences();
  }

  void _initializePreferences() {
    _preferencesService = PreferencesService();
  }

  // Get current user
  User? get currentUser => _auth.currentUser;

  // Stream of auth state changes
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // Register with email and password
  Future<UserCredential> registerWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      // Initialize preferences and save user data after registration
      await _preferencesService.init();
      await _preferencesService.saveUserData(
        userId: userCredential.user!.uid,
        email: userCredential.user!.email ?? '',
        name: '', // Will be set in enter name page
      );

      return userCredential;
    } on FirebaseAuthException catch (e) {
      throw _handleAuthException(e);
    }
  }

  // Login with email and password
  Future<UserCredential> loginWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final userCredential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      // Initialize preferences before saving
      await _preferencesService.init();

      // Get user profile from Firestore to retrieve saved avatar style
      final userProfile = await getUserProfile(userCredential.user!.uid);
      final name = userProfile?['name'] ?? '';
      final avatarStyle = userProfile?['avatarStyle'] ?? 'avataaars';
      final bio = userProfile?['bio'] ?? '';

      // Save user to preferences on successful login with avatar style from Firestore
      await _preferencesService.saveUserData(
        userId: userCredential.user!.uid,
        email: userCredential.user!.email ?? '',
        name: name,
        avatarStyle: avatarStyle,
        bio: bio,
      );

      return userCredential;
    } on FirebaseAuthException catch (e) {
      throw _handleAuthException(e);
    }
  }

  // Save user profile
  Future<void> saveUserProfile({
    required String uid,
    required String name,
    required String email,
    String avatarStyle = 'avataaars',
    String bio = '',
  }) async {
    try {
      await _firestore.collection('users').doc(uid).set({
        'name': name,
        'email': email,
        'uid': uid,
        'avatarStyle': avatarStyle,
        'bio': bio,
        'createdAt': FieldValue.serverTimestamp(),
        'lastSeen': FieldValue.serverTimestamp(),
        'isOnline': true,
      });

      // Initialize and update preferences with name
      await _preferencesService.init();
      await _preferencesService.saveUserData(
        userId: uid,
        email: email,
        name: name,
        avatarStyle: avatarStyle,
        bio: bio,
      );
    } catch (e) {
      throw Exception('Failed to save user profile: $e');
    }
  }

  // Get user profile
  Future<Map<String, dynamic>?> getUserProfile(String uid) async {
    try {
      final doc = await _firestore.collection('users').doc(uid).get();
      return doc.data();
    } catch (e) {
      throw Exception('Failed to get user profile: $e');
    }
  }

  // Update avatar style in Firestore
  Future<void> updateAvatarStyle(String uid, String avatarStyle) async {
    try {
      await _firestore.collection('users').doc(uid).update({
        'avatarStyle': avatarStyle,
      });
      // Also update preferences
      await _preferencesService.init();
      await _preferencesService.setAvatarStyle(avatarStyle);
      // Update all active statuses with new avatar style
      await StatusService().updateUserStatusesProfile(
        userId: uid,
        newAvatarStyle: avatarStyle,
      );
    } catch (e) {
      throw Exception('Failed to update avatar style: $e');
    }
  }

  // Update user profile (name and bio)
  Future<void> updateUserProfile({
    required String uid,
    required String name,
    String? bio,
  }) async {
    try {
      final updateData = <String, dynamic>{'name': name};
      if (bio != null) {
        updateData['bio'] = bio;
      }
      await _firestore.collection('users').doc(uid).update(updateData);
      // Also update preferences
      await _preferencesService.init();
      await _preferencesService.setUserName(name);
      if (bio != null) {
        await _preferencesService.setUserBio(bio);
      }
      // Update all active statuses with new name
      await StatusService().updateUserStatusesProfile(
        userId: uid,
        newUserName: name,
      );
    } catch (e) {
      throw Exception('Failed to update user profile: $e');
    }
  }

  // Update user online status
  Future<void> updateUserOnlineStatus(String uid, bool isOnline) async {
    try {
      print(
        'FirebaseAuthService: Setting user $uid online status to: $isOnline',
      );
      await _firestore.collection('users').doc(uid).update({
        'isOnline': isOnline,
        'lastSeen': FieldValue.serverTimestamp(),
      });
      print('FirebaseAuthService: Successfully updated online status');
    } catch (e) {
      print('FirebaseAuthService: Failed to update online status: $e');
    }
  }

  // Logout
  Future<void> logout() async {
    try {
      if (currentUser != null) {
        await updateUserOnlineStatus(currentUser!.uid, false);
      }
      await _preferencesService.init();
      await _preferencesService.clearUserData();
      await _auth.signOut();
    } catch (e) {
      throw Exception('Failed to logout: $e');
    }
  }

  // Reset password
  Future<void> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw _handleAuthException(e);
    }
  }

  // Handle Firebase auth exceptions
  String _handleAuthException(FirebaseAuthException e) {
    switch (e.code) {
      case 'weak-password':
        return 'The password provided is too weak.';
      case 'email-already-in-use':
        return 'An account already exists for that email.';
      case 'invalid-email':
        return 'The email address is invalid.';
      case 'operation-not-allowed':
        return 'Email/password accounts are not enabled.';
      case 'user-disabled':
        return 'The user account has been disabled.';
      case 'user-not-found':
        return 'No user found for that email.';
      case 'wrong-password':
        return 'Wrong password provided for that user.';
      case 'too-many-requests':
        return 'Too many login attempts. Please try again later.';
      default:
        return 'An authentication error occurred: ${e.message}';
    }
  }
}
