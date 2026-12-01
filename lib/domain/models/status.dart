import 'package:cloud_firestore/cloud_firestore.dart';

class Status {
  final String id;
  final String userId;
  final String userName;
  final String userAvatarStyle;
  final String imageUrl;
  final String? caption;
  final DateTime createdAt;
  final DateTime expiresAt;
  final List<String> viewedBy; // List of user IDs who viewed this status

  Status({
    required this.id,
    required this.userId,
    required this.userName,
    required this.userAvatarStyle,
    required this.imageUrl,
    this.caption,
    required this.createdAt,
    required this.expiresAt,
    this.viewedBy = const [],
  });

  /// Check if the status has expired
  bool get isExpired => DateTime.now().isAfter(expiresAt);

  /// Get remaining time until expiry
  Duration get remainingTime => expiresAt.difference(DateTime.now());

  /// Get time since posted
  String get timeAgo {
    final difference = DateTime.now().difference(createdAt);
    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else {
      return '${difference.inDays}d ago';
    }
  }

  factory Status.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    DateTime createdTime;
    if (data['createdAt'] != null) {
      createdTime = (data['createdAt'] as Timestamp).toDate();
    } else {
      createdTime = DateTime.now();
    }

    DateTime expiryTime;
    if (data['expiresAt'] != null) {
      expiryTime = (data['expiresAt'] as Timestamp).toDate();
    } else {
      // Default to 24 hours from creation if not set
      expiryTime = createdTime.add(const Duration(hours: 24));
    }

    return Status(
      id: doc.id,
      userId: data['userId'] ?? '',
      userName: data['userName'] ?? 'Unknown',
      userAvatarStyle: data['userAvatarStyle'] ?? 'avataaars',
      imageUrl: data['imageUrl'] ?? '',
      caption: data['caption'],
      createdAt: createdTime,
      expiresAt: expiryTime,
      viewedBy: List<String>.from(data['viewedBy'] ?? []),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'userName': userName,
      'userAvatarStyle': userAvatarStyle,
      'imageUrl': imageUrl,
      'caption': caption,
      'createdAt': Timestamp.fromDate(createdAt),
      'expiresAt': Timestamp.fromDate(expiresAt),
      'viewedBy': viewedBy,
    };
  }
}

/// Represents a user's status collection (all their active statuses)
class UserStatusCollection {
  final String oderId;
  final String userName;
  final String userAvatarStyle;
  final List<Status> statuses;
  final bool hasUnviewedStatus;

  UserStatusCollection({
    required this.oderId,
    required this.userName,
    required this.userAvatarStyle,
    required this.statuses,
    required this.hasUnviewedStatus,
  });

  /// Get the latest status
  Status? get latestStatus => statuses.isNotEmpty ? statuses.last : null;

  /// Get total status count
  int get statusCount => statuses.length;
}
