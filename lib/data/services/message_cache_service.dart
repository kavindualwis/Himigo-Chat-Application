import 'package:hive_flutter/hive_flutter.dart';
import '../../domain/models/message.dart';

class MessageCacheService {
  static const String _boxName = 'messages_cache';
  static const int _maxMessagesPerConversation = 500;

  /// Get or open the messages cache box
  static Future<Box<dynamic>> _getBox() async {
    if (!Hive.isBoxOpen(_boxName)) {
      return await Hive.openBox(_boxName);
    }
    return Hive.box(_boxName);
  }

  /// Get cached messages for a conversation
  static Future<List<Message>> getCachedMessages(String conversationId) async {
    try {
      final box = await _getBox();
      final cached = box.get(conversationId) as List?;
      if (cached == null || cached.isEmpty) {
        return [];
      }
      return (cached as List)
          .cast<Map<String, dynamic>>()
          .map((data) {
            try {
              return Message(
                id: data['id'] ?? '',
                senderId: data['senderId'] ?? '',
                senderName: data['senderName'] ?? '',
                encryptedContent: data['encryptedContent'] ?? '',
                iv: data['iv'] ?? '',
                plaintext: data['plaintext'] ?? '',
                timestamp: data['timestamp'] is DateTime
                    ? data['timestamp']
                    : DateTime.parse(data['timestamp'].toString()),
                isRead: data['isRead'] ?? false,
              );
            } catch (e) {
              return null;
            }
          })
          .whereType<Message>()
          .toList();
    } catch (e) {
      return [];
    }
  }

  /// Get cached messages synchronously (no await) - instant load for initial render
  static List<Message> getCachedMessagesSync(String conversationId) {
    try {
      if (!Hive.isBoxOpen(_boxName)) {
        return [];
      }
      final box = Hive.box(_boxName);
      final cached = box.get(conversationId) as List?;
      if (cached == null || cached.isEmpty) {
        return [];
      }
      return (cached as List)
          .cast<Map<String, dynamic>>()
          .map((data) {
            try {
              return Message(
                id: data['id'] ?? '',
                senderId: data['senderId'] ?? '',
                senderName: data['senderName'] ?? '',
                encryptedContent: data['encryptedContent'] ?? '',
                iv: data['iv'] ?? '',
                plaintext: data['plaintext'] ?? '',
                timestamp: data['timestamp'] is DateTime
                    ? data['timestamp']
                    : DateTime.parse(data['timestamp'].toString()),
                isRead: data['isRead'] ?? false,
              );
            } catch (e) {
              return null;
            }
          })
          .whereType<Message>()
          .toList();
    } catch (e) {
      return [];
    }
  }

  /// Save messages to cache (deduplicated and limited)
  static Future<void> cacheMessages(
    String conversationId,
    List<Message> messages,
  ) async {
    try {
      final box = await _getBox();
      // Deduplicate by id and limit to max
      final seen = <String>{};
      final deduped = <Map<String, dynamic>>[];
      for (final msg in messages) {
        if (!seen.contains(msg.id)) {
          seen.add(msg.id);
          deduped.add({
            'id': msg.id,
            'senderId': msg.senderId,
            'senderName': msg.senderName,
            'encryptedContent': msg.encryptedContent,
            'iv': msg.iv,
            'plaintext': msg.plaintext,
            'timestamp': msg.timestamp.toIso8601String(),
            'isRead': msg.isRead,
          });
        }
      }

      // Keep only last N messages
      final limited = deduped.length > _maxMessagesPerConversation
          ? deduped.sublist(0, _maxMessagesPerConversation)
          : deduped;

      await box.put(conversationId, limited);
    } catch (e) {
      print('Error caching messages: $e');
    }
  }

  /// Append a single message to cache (optimistic send)
  static Future<void> appendMessage(
    String conversationId,
    Message message,
  ) async {
    try {
      final box = await _getBox();
      final cached = box.get(conversationId) as List? ?? [];
      final data = {
        'id': message.id,
        'senderId': message.senderId,
        'senderName': message.senderName,
        'encryptedContent': message.encryptedContent,
        'iv': message.iv,
        'plaintext': message.plaintext,
        'timestamp': message.timestamp.toIso8601String(),
        'isRead': message.isRead,
      };

      // Insert at beginning (reverse order for ListView.reverse)
      final updated = [data, ...cached.cast<Map<String, dynamic>>()];
      final limited = updated.length > _maxMessagesPerConversation
          ? updated.sublist(0, _maxMessagesPerConversation)
          : updated;

      await box.put(conversationId, limited);
    } catch (e) {
      print('Error appending message to cache: $e');
    }
  }

  /// Clear cache for a specific conversation
  static Future<void> clearConversationCache(String conversationId) async {
    try {
      final box = await _getBox();
      await box.delete(conversationId);
    } catch (e) {
      print('Error clearing cache: $e');
    }
  }

  /// Clear all message cache
  static Future<void> clearAllCache() async {
    try {
      final box = await _getBox();
      await box.clear();
    } catch (e) {
      print('Error clearing all cache: $e');
    }
  }
}
