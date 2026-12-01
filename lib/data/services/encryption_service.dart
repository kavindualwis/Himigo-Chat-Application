import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:shared_preferences/shared_preferences.dart';

class EncryptionService {
  static const String _keyPrefix = 'encryption_key_';

  // Generate or retrieve encryption key for a conversation
  static Future<String> getOrCreateKey(String conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final keyString = prefs.getString('$_keyPrefix$conversationId');

    if (keyString != null && keyString.isNotEmpty) {
      return keyString;
    }

    // Generate new key
    final key = encrypt.Key.fromSecureRandom(32);
    final keyBase64 = key.base64;
    await prefs.setString('$_keyPrefix$conversationId', keyBase64);

    return keyBase64;
  }

  // Encrypt message - stores plaintext as well for redundancy
  static Future<Map<String, String>> encryptMessage(
    String message,
    String conversationId,
  ) async {
    try {
      final keyString = await getOrCreateKey(conversationId);
      final key = encrypt.Key.fromBase64(keyString);
      final iv = encrypt.IV.fromSecureRandom(16);
      final encrypter = encrypt.Encrypter(encrypt.AES(key));

      final encrypted = encrypter.encrypt(message, iv: iv);

      return {
        'encrypted': encrypted.base64,
        'iv': iv.base64,
        'plaintext': message, // Store plaintext as fallback
      };
    } catch (e) {
      // If encryption fails, return plaintext
      print('Encryption error: $e');
      return {'encrypted': message, 'iv': '', 'plaintext': message};
    }
  }

  // Decrypt message with fallback to plaintext
  static Future<String> decryptMessage(
    String encryptedMessage,
    String ivString,
    String conversationId,
  ) async {
    try {
      // If iv is empty, message is stored as plaintext
      if (ivString.isEmpty) {
        return encryptedMessage;
      }

      final keyString = await getOrCreateKey(conversationId);
      if (keyString.isEmpty) {
        return encryptedMessage;
      }

      final key = encrypt.Key.fromBase64(keyString);
      final iv = encrypt.IV.fromBase64(ivString);
      final encrypter = encrypt.Encrypter(encrypt.AES(key));

      final decrypted = encrypter.decrypt64(encryptedMessage, iv: iv);
      return decrypted;
    } catch (e) {
      // If decryption fails, message might be corrupted - show error
      print('Decryption error: $e, returning encrypted: $encryptedMessage');
      return encryptedMessage;
    }
  }
}
