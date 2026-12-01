import 'package:cloud_firestore/cloud_firestore.dart';

class Message {
  final String id;
  final String senderId;
  final String senderName;
  final String encryptedContent;
  final String iv;
  final String plaintext; // Fallback plaintext
  final DateTime timestamp;
  final bool isRead;
  // Reply fields
  final String? replyToMessageId;
  final String? replyToSenderId;
  final String? replyToSenderName;
  final String? replyToContent;

  Message({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.encryptedContent,
    required this.iv,
    required this.timestamp,
    this.plaintext = '',
    this.isRead = false,
    this.replyToMessageId,
    this.replyToSenderId,
    this.replyToSenderName,
    this.replyToContent,
  });

  bool get isReply => replyToMessageId != null && replyToMessageId!.isNotEmpty;

  factory Message.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    // Handle null timestamp (happens when message just sent with serverTimestamp)
    DateTime messageTime;
    if (data['timestamp'] != null) {
      messageTime = (data['timestamp'] as Timestamp).toDate();
    } else {
      messageTime = DateTime.now(); // Use current time as fallback
    }
    return Message(
      id: doc.id,
      senderId: data['senderId'] ?? '',
      senderName: data['senderName'] ?? '',
      encryptedContent: data['encryptedContent'] ?? '',
      iv: data['iv'] ?? '',
      plaintext: data['plaintext'] ?? '',
      timestamp: messageTime,
      isRead: data['isRead'] ?? false,
      replyToMessageId: data['replyToMessageId'],
      replyToSenderId: data['replyToSenderId'],
      replyToSenderName: data['replyToSenderName'],
      replyToContent: data['replyToContent'],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'senderId': senderId,
      'senderName': senderName,
      'encryptedContent': encryptedContent,
      'iv': iv,
      'plaintext': plaintext,
      'timestamp': timestamp,
      'isRead': isRead,
      'replyToMessageId': replyToMessageId,
      'replyToSenderId': replyToSenderId,
      'replyToSenderName': replyToSenderName,
      'replyToContent': replyToContent,
    };
  }
}
