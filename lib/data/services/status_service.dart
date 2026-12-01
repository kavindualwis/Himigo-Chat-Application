import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../domain/models/status.dart';

class StatusService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Upload a new status
  /// [imageFile] - The image file to upload
  /// [userId] - The current user's ID
  /// [userName] - The current user's name
  /// [userAvatarStyle] - The user's avatar style
  /// [expiryHours] - How many hours until the status expires (1, 6, 12, or 24)
  /// [caption] - Optional caption for the status
  Future<void> uploadStatus({
    required File imageFile,
    required String userId,
    required String userName,
    required String userAvatarStyle,
    required int expiryHours,
    String? caption,
  }) async {
    try {
      // Convert image to base64 for storage
      // Note: For production, use Firebase Storage instead
      final bytes = await imageFile.readAsBytes();
      final base64Image = base64Encode(bytes);
      final imageUrl = 'data:image/jpeg;base64,$base64Image';

      final now = DateTime.now();
      final expiresAt = now.add(Duration(hours: expiryHours));

      await _firestore.collection('statuses').add({
        'userId': userId,
        'userName': userName,
        'userAvatarStyle': userAvatarStyle,
        'imageUrl': imageUrl,
        'caption': caption,
        'createdAt': FieldValue.serverTimestamp(),
        'expiresAt': Timestamp.fromDate(expiresAt),
        'viewedBy': [],
      });
    } catch (e) {
      throw Exception('Failed to upload status: $e');
    }
  }

  /// Get all active (non-expired) statuses from all users
  Stream<List<Status>> getAllActiveStatuses() {
    final now = DateTime.now();
    return _firestore
        .collection('statuses')
        .where('expiresAt', isGreaterThan: Timestamp.fromDate(now))
        .orderBy('expiresAt')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => Status.fromFirestore(doc))
              .where((status) => !status.isExpired)
              .toList();
        });
  }

  /// Get statuses grouped by user
  Stream<List<UserStatusCollection>> getStatusesByUser(String currentUserId) {
    final now = DateTime.now();
    print('StatusService: Fetching statuses, current time: $now');

    // We need to show statuses only from friends and the current user.
    // To achieve that in realtime we listen to both the friendships and statuses
    // collections and combine the results.
    final controller = StreamController<List<UserStatusCollection>>.broadcast();

    // Hold the latest snapshots
    List<Status> latestStatuses = [];
    Set<String> friendIds = {};

    StreamSubscription? statusesSub;
    StreamSubscription? friendsSub;

    void emitCombined() {
      // Group statuses by user
      final Map<String, List<Status>> groupedStatuses = {};
      for (var status in latestStatuses) {
        if (!groupedStatuses.containsKey(status.userId)) {
          groupedStatuses[status.userId] = [];
        }
        groupedStatuses[status.userId]!.add(status);
      }

      // Sort statuses within each group by createdAt
      groupedStatuses.forEach((key, value) {
        value.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      });

      // Filter groups: only include groups for the current user or their friends
      final filtered = groupedStatuses.entries
          .where((entry) {
            final uid = entry.key;
            return uid == currentUserId || friendIds.contains(uid);
          })
          .map((entry) {
            final userStatuses = entry.value;
            final hasUnviewed = userStatuses.any(
              (s) => !s.viewedBy.contains(currentUserId),
            );
            final firstStatus = userStatuses.first;

            return UserStatusCollection(
              oderId: entry.key,
              userName: firstStatus.userName,
              userAvatarStyle: firstStatus.userAvatarStyle,
              statuses: userStatuses,
              hasUnviewedStatus: hasUnviewed,
            );
          })
          .toList();

      controller.add(filtered);
    }

    // Listen to friendships for current user
    friendsSub = _firestore
        .collection('friendships')
        .where('users', arrayContains: currentUserId)
        .snapshots()
        .listen(
          (snapshot) {
            final newFriendIds = <String>{};
            for (var doc in snapshot.docs) {
              final data = doc.data();
              final users = List<String>.from(data['users'] ?? []);
              for (var uid in users) {
                if (uid != currentUserId) newFriendIds.add(uid);
              }
            }
            friendIds = newFriendIds;
            emitCombined();
          },
          onError: (e) {
            print('StatusService: Friendships listen error: $e');
          },
        );

    // Listen to active statuses
    statusesSub = _firestore
        .collection('statuses')
        .where('expiresAt', isGreaterThan: Timestamp.fromDate(now))
        .orderBy('expiresAt')
        .snapshots()
        .listen(
          (snapshot) {
            final statuses = snapshot.docs
                .map((doc) {
                  return Status.fromFirestore(doc);
                })
                .where((status) => !status.isExpired)
                .toList();

            latestStatuses = statuses;
            emitCombined();
          },
          onError: (e) {
            print('StatusService: Statuses listen error: $e');
          },
        );

    controller.onCancel = () async {
      await statusesSub?.cancel();
      await friendsSub?.cancel();
      await controller.close();
    };

    return controller.stream;
  }

  /// Get current user's statuses
  Stream<List<Status>> getMyStatuses(String userId) {
    final now = DateTime.now();
    return _firestore
        .collection('statuses')
        .where('userId', isEqualTo: userId)
        .where('expiresAt', isGreaterThan: Timestamp.fromDate(now))
        .orderBy('expiresAt')
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => Status.fromFirestore(doc))
              .where((status) => !status.isExpired)
              .toList();
        });
  }

  /// Mark a status as viewed by a user
  Future<void> markStatusAsViewed(String statusId, String viewerId) async {
    try {
      await _firestore.collection('statuses').doc(statusId).update({
        'viewedBy': FieldValue.arrayUnion([viewerId]),
      });
    } catch (e) {
      print('Failed to mark status as viewed: $e');
    }
  }

  /// Delete a status (only owner can delete)
  Future<void> deleteStatus(String statusId) async {
    try {
      await _firestore.collection('statuses').doc(statusId).delete();
    } catch (e) {
      throw Exception('Failed to delete status: $e');
    }
  }

  /// Get viewers of a status
  Future<List<String>> getStatusViewers(String statusId) async {
    try {
      final doc = await _firestore.collection('statuses').doc(statusId).get();
      if (doc.exists) {
        final data = doc.data() as Map<String, dynamic>;
        return List<String>.from(data['viewedBy'] ?? []);
      }
      return [];
    } catch (e) {
      print('Failed to get status viewers: $e');
      return [];
    }
  }

  /// Clean up expired statuses (can be called periodically or via Cloud Function)
  Future<void> cleanupExpiredStatuses() async {
    try {
      final now = DateTime.now();
      final expiredStatuses = await _firestore
          .collection('statuses')
          .where('expiresAt', isLessThan: Timestamp.fromDate(now))
          .get();

      final batch = _firestore.batch();
      for (var doc in expiredStatuses.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      print('Failed to cleanup expired statuses: $e');
    }
  }

  /// Update all active statuses for a user when they change their profile
  Future<void> updateUserStatusesProfile({
    required String userId,
    String? newUserName,
    String? newAvatarStyle,
  }) async {
    try {
      final now = DateTime.now();
      // Get all active statuses for this user
      final userStatuses = await _firestore
          .collection('statuses')
          .where('userId', isEqualTo: userId)
          .where('expiresAt', isGreaterThan: Timestamp.fromDate(now))
          .get();

      if (userStatuses.docs.isEmpty) return;

      final batch = _firestore.batch();
      final updateData = <String, dynamic>{};

      if (newUserName != null) {
        updateData['userName'] = newUserName;
      }
      if (newAvatarStyle != null) {
        updateData['userAvatarStyle'] = newAvatarStyle;
      }

      if (updateData.isEmpty) return;

      for (var doc in userStatuses.docs) {
        batch.update(doc.reference, updateData);
      }
      await batch.commit();
      print(
        'StatusService: Updated ${userStatuses.docs.length} statuses with new profile info',
      );
    } catch (e) {
      print('Failed to update user statuses profile: $e');
    }
  }
}
