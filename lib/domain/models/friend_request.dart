import 'package:cloud_firestore/cloud_firestore.dart';

enum FriendRequestStatus { pending, accepted, rejected }

class FriendRequest {
  final String id;
  final String senderId;
  final String senderName;
  final String senderAvatarStyle;
  final String receiverId;
  final String receiverName;
  final String receiverAvatarStyle;
  final FriendRequestStatus status;
  final DateTime createdAt;
  final DateTime? respondedAt;

  FriendRequest({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.senderAvatarStyle,
    required this.receiverId,
    required this.receiverName,
    required this.receiverAvatarStyle,
    required this.status,
    required this.createdAt,
    this.respondedAt,
  });

  factory FriendRequest.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return FriendRequest(
      id: doc.id,
      senderId: data['senderId'] ?? '',
      senderName: data['senderName'] ?? '',
      senderAvatarStyle: data['senderAvatarStyle'] ?? 'avataaars',
      receiverId: data['receiverId'] ?? '',
      receiverName: data['receiverName'] ?? '',
      receiverAvatarStyle: data['receiverAvatarStyle'] ?? 'avataaars',
      status: FriendRequestStatus.values.firstWhere(
        (e) => e.name == (data['status'] ?? 'pending'),
        orElse: () => FriendRequestStatus.pending,
      ),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      respondedAt: (data['respondedAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'senderId': senderId,
      'senderName': senderName,
      'senderAvatarStyle': senderAvatarStyle,
      'receiverId': receiverId,
      'receiverName': receiverName,
      'receiverAvatarStyle': receiverAvatarStyle,
      'status': status.name,
      'createdAt': Timestamp.fromDate(createdAt),
      'respondedAt': respondedAt != null
          ? Timestamp.fromDate(respondedAt!)
          : null,
    };
  }
}

/// Represents a friendship between two users
class Friendship {
  final String oderId; // The other user's ID
  final String name;
  final String avatarStyle;
  final String bio;
  final DateTime friendsSince;

  Friendship({
    required this.oderId,
    required this.name,
    required this.avatarStyle,
    required this.bio,
    required this.friendsSince,
  });

  factory Friendship.fromFirestore(DocumentSnapshot doc, String currentUserId) {
    final data = doc.data() as Map<String, dynamic>;
    final users = List<String>.from(data['users'] ?? []);
    final otherUserId = users.firstWhere(
      (id) => id != currentUserId,
      orElse: () => '',
    );

    // Get other user's info from the friendship document
    final user1Id = data['user1Id'] ?? '';
    final isUser1 = currentUserId == user1Id;

    return Friendship(
      oderId: otherUserId,
      name: isUser1 ? (data['user2Name'] ?? '') : (data['user1Name'] ?? ''),
      avatarStyle: isUser1
          ? (data['user2AvatarStyle'] ?? 'avataaars')
          : (data['user1AvatarStyle'] ?? 'avataaars'),
      bio: isUser1 ? (data['user2Bio'] ?? '') : (data['user1Bio'] ?? ''),
      friendsSince:
          (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}
