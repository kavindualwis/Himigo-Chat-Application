import 'package:shared_preferences/shared_preferences.dart';

class PreferencesService {
  static const String _userIdKey = 'user_id';
  static const String _userEmailKey = 'user_email';
  static const String _userNameKey = 'user_name';
  static const String _isLoggedInKey = 'is_logged_in';
  static const String _avatarStyleKey = 'avatar_style';
  static const String _userBioKey = 'user_bio';

  late SharedPreferences _prefs;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // Save user data
  Future<void> saveUserData({
    required String userId,
    required String email,
    required String name,
    String avatarStyle = 'avataaars',
    String bio = '',
  }) async {
    await Future.wait([
      _prefs.setString(_userIdKey, userId),
      _prefs.setString(_userEmailKey, email),
      _prefs.setString(_userNameKey, name),
      _prefs.setString(_avatarStyleKey, avatarStyle),
      _prefs.setString(_userBioKey, bio),
      _prefs.setBool(_isLoggedInKey, true),
    ]);
  }

  // Get user ID
  String? getUserId() {
    return _prefs.getString(_userIdKey);
  }

  // Get user email
  String? getUserEmail() {
    return _prefs.getString(_userEmailKey);
  }

  // Get user name
  String? getUserName() {
    return _prefs.getString(_userNameKey);
  }

  // Get avatar style
  String getAvatarStyle() {
    return _prefs.getString(_avatarStyleKey) ?? 'avataaars';
  }

  // Update avatar style
  Future<void> setAvatarStyle(String style) async {
    await _prefs.setString(_avatarStyleKey, style);
  }

  // Update user name
  Future<void> setUserName(String name) async {
    await _prefs.setString(_userNameKey, name);
  }

  // Get user bio
  String? getUserBio() {
    return _prefs.getString(_userBioKey);
  }

  // Update user bio
  Future<void> setUserBio(String bio) async {
    await _prefs.setString(_userBioKey, bio);
  }

  // Check if user is logged in
  bool isLoggedIn() {
    return _prefs.getBool(_isLoggedInKey) ?? false;
  }

  // Clear user data on logout
  Future<void> clearUserData() async {
    await Future.wait([
      _prefs.remove(_userIdKey),
      _prefs.remove(_userEmailKey),
      _prefs.remove(_userNameKey),
      _prefs.remove(_avatarStyleKey),
      _prefs.remove(_userBioKey),
      _prefs.setBool(_isLoggedInKey, false),
    ]);
  }
}
