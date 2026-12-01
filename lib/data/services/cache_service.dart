import 'package:cloud_firestore/cloud_firestore.dart';

/// Simple in-memory cache for user data to avoid repeated Firestore queries
class CacheService {
  static final CacheService _instance = CacheService._internal();

  final Map<String, Map<String, dynamic>> _userCache = {};
  final Map<String, String> _decryptedMessageCache = {};

  factory CacheService() {
    return _instance;
  }

  CacheService._internal();

  /// Get cached user data, or fetch from Firestore if not cached
  /// Set [forceRefresh] to true to always fetch fresh data from Firestore
  Future<Map<String, dynamic>> getUserData(
    String userId, {
    bool forceRefresh = false,
  }) async {
    // Check cache first (unless force refresh)
    if (!forceRefresh && _userCache.containsKey(userId)) {
      return _userCache[userId]!;
    }

    // Fetch from Firestore if not in cache or force refresh
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .get();

      if (doc.exists) {
        final data = doc.data() as Map<String, dynamic>?;
        if (data != null) {
          _userCache[userId] = data;
          return data;
        }
      }
    } catch (e) {
      print('Error fetching user data: $e');
    }

    return {};
  }

  /// Cache a decrypted message to avoid repeated decryption
  void cacheDecryptedMessage(String key, String decryptedContent) {
    _decryptedMessageCache[key] = decryptedContent;
  }

  /// Get cached decrypted message
  String? getCachedDecryptedMessage(String key) {
    return _decryptedMessageCache[key];
  }

  /// Cache conversation last message plaintext
  void cacheConversationPlaintext(String conversationId, String plaintext) {
    _decryptedMessageCache['conv_$conversationId'] = plaintext;
  }

  /// Get cached conversation plaintext (synchronous)
  String? getCachedConversationPlaintext(String conversationId) {
    return _decryptedMessageCache['conv_$conversationId'];
  }

  /// Get cached user data synchronously (returns null if not cached)
  Map<String, dynamic>? getCachedUserData(String userId) {
    return _userCache[userId];
  }

  /// Clear specific user from cache (call after user updates profile)
  void clearUserCache(String userId) {
    _userCache.remove(userId);
  }

  /// Clear all cache
  void clearAll() {
    _userCache.clear();
    _decryptedMessageCache.clear();
  }
}
