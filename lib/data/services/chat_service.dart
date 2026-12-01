import 'package:cloud_firestore/cloud_firestore.dart';
import '../../domain/models/message.dart';
import 'encryption_service.dart';
import 'friend_service.dart';

class ChatService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FriendService _friendService = FriendService();

  // Create or get conversation ID (sorted user IDs)
  String getConversationId(String userId1, String userId2) {
    final ids = [userId1, userId2];
    ids.sort();
    return ids.join('_');
  }

  // Check if users are friends before sending message
  Future<bool> canSendMessage(String userId1, String userId2) async {
    return await _friendService.areFriends(userId1, userId2);
  }

  // Send message
  Future<void> sendMessage({
    required String conversationId,
    required String senderId,
    required String senderName,
    required String message,
    // Reply fields
    String? replyToMessageId,
    String? replyToSenderId,
    String? replyToSenderName,
    String? replyToContent,
  }) async {
    try {
      // Check if users are friends
      final parts = conversationId.split('_');
      final otherUserId = parts[0] == senderId ? parts[1] : parts[0];
      final areFriends = await canSendMessage(senderId, otherUserId);

      if (!areFriends) {
        throw Exception('You must be friends to send messages');
      }

      // Encrypt message
      final encrypted = await EncryptionService.encryptMessage(
        message,
        conversationId,
      );

      // Build message data
      final messageData = <String, dynamic>{
        'senderId': senderId,
        'senderName': senderName,
        'encryptedContent': encrypted['encrypted'],
        'iv': encrypted['iv'] ?? '',
        'plaintext': encrypted['plaintext'] ?? message, // Fallback
        'timestamp': FieldValue.serverTimestamp(),
        'isRead': false,
      };

      // Add reply fields if this is a reply
      if (replyToMessageId != null && replyToMessageId.isNotEmpty) {
        messageData['replyToMessageId'] = replyToMessageId;
        messageData['replyToSenderId'] = replyToSenderId;
        messageData['replyToSenderName'] = replyToSenderName;
        messageData['replyToContent'] = replyToContent;
      }

      // Save to Firestore
      await _firestore
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .add(messageData);

      // Update conversation metadata with both encrypted and plaintext for display
      // Also increment unread count for the other user
      await _firestore.collection('conversations').doc(conversationId).set({
        'lastMessage': encrypted['encrypted'], // Store encrypted message
        'lastMessageIv': encrypted['iv'] ?? '',
        'lastMessagePlaintext':
            message, // Store plaintext for home page display
        'lastMessageTime': FieldValue.serverTimestamp(),
        'participants': [parts[0], parts[1]],
        'unreadCount_$otherUserId': FieldValue.increment(1),
      }, SetOptions(merge: true));
    } catch (e) {
      throw Exception('Failed to send message: $e');
    }
  }

  // Get messages for conversation
  Stream<List<Message>> getMessages(String conversationId) {
    return _firestore
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => Message.fromFirestore(doc))
              .toList();
        });
  }

  // Mark messages as read (only messages NOT sent by current user)
  Future<void> markMessagesAsRead(
    String conversationId,
    String currentUserId,
  ) async {
    try {
      final snapshot = await _firestore
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .where('isRead', isEqualTo: false)
          .where('senderId', isNotEqualTo: currentUserId)
          .get();

      final batch = _firestore.batch();
      for (var doc in snapshot.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();

      // Update conversation unread count
      await _firestore.collection('conversations').doc(conversationId).set({
        'unreadCount_$currentUserId': 0,
      }, SetOptions(merge: true));
    } catch (e) {
      print('Failed to mark messages as read: $e');
    }
  }

  // Get unread message count for a user in a conversation
  Stream<int> getUnreadCount(String conversationId, String userId) {
    return _firestore
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .where('isRead', isEqualTo: false)
        .where('senderId', isNotEqualTo: userId)
        .snapshots()
        .map((snapshot) => snapshot.docs.length);
  }

  // Get the latest message plaintext for a conversation (fallback for old conversations)
  Future<String> getLatestMessagePlaintext(String conversationId) async {
    try {
      final snapshot = await _firestore
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      if (snapshot.docs.isNotEmpty) {
        final data = snapshot.docs.first.data();
        return data['plaintext'] ?? '';
      }
      return '';
    } catch (e) {
      print('Failed to get latest message: $e');
      return '';
    }
  }

  // Delete a message
  Future<void> deleteMessage(String conversationId, String messageId) async {
    try {
      await _firestore
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .doc(messageId)
          .delete();
    } catch (e) {
      print('Failed to delete message: $e');
      throw Exception('Failed to delete message: $e');
    }
  }

  // Clear all messages in a conversation (but keep the conversation)
  Future<void> clearChat(String conversationId) async {
    try {
      final messages = await _firestore
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .get();

      final batch = _firestore.batch();
      for (var doc in messages.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();

      // Update conversation metadata to clear last message
      await _firestore.collection('conversations').doc(conversationId).update({
        'lastMessage': '',
        'lastMessageIv': '',
        'lastMessagePlaintext': '',
        'lastMessageTime': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      print('Failed to clear chat: $e');
      throw Exception('Failed to clear chat: $e');
    }
  }

  // Delete entire conversation
  Future<void> deleteConversation(String conversationId) async {
    try {
      // First delete all messages
      final messages = await _firestore
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .get();

      final batch = _firestore.batch();
      for (var doc in messages.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();

      // Then delete the conversation document
      await _firestore.collection('conversations').doc(conversationId).delete();
    } catch (e) {
      print('Failed to delete conversation: $e');
      throw Exception('Failed to delete conversation: $e');
    }
  }

  /// Get count of unread chats (conversations with any unread messages)
  /// Counts actual unread messages from each conversation
  Stream<int> getTotalUnreadCount(String userId) {
    return _firestore
        .collection('conversations')
        .where('participants', arrayContains: userId)
        .snapshots()
        .asyncMap((snapshot) async {
          int unreadChats = 0;
          for (var doc in snapshot.docs) {
            // Count actual unread messages (same logic as getUnreadCount)
            final unreadMessages = await _firestore
                .collection('conversations')
                .doc(doc.id)
                .collection('messages')
                .where('isRead', isEqualTo: false)
                .where('senderId', isNotEqualTo: userId)
                .get();

            if (unreadMessages.docs.isNotEmpty) {
              unreadChats++;
            }
          }
          return unreadChats;
        });
  }
}
