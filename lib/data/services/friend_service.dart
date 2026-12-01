import 'package:cloud_firestore/cloud_firestore.dart';
import '../../domain/models/friend_request.dart';

class FriendService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Send a friend request to another user
  Future<void> sendFriendRequest({
    required String senderId,
    required String senderName,
    required String senderAvatarStyle,
    required String receiverId,
    required String receiverName,
    required String receiverAvatarStyle,
  }) async {
    // Check if request already exists
    final existingRequest = await _firestore
        .collection('friend_requests')
        .where('senderId', isEqualTo: senderId)
        .where('receiverId', isEqualTo: receiverId)
        .where('status', isEqualTo: 'pending')
        .get();

    if (existingRequest.docs.isNotEmpty) {
      throw Exception('Friend request already sent');
    }

    // Check if reverse request exists (they sent you a request)
    final reverseRequest = await _firestore
        .collection('friend_requests')
        .where('senderId', isEqualTo: receiverId)
        .where('receiverId', isEqualTo: senderId)
        .where('status', isEqualTo: 'pending')
        .get();

    if (reverseRequest.docs.isNotEmpty) {
      // Auto-accept if they already sent you a request
      await acceptFriendRequest(reverseRequest.docs.first.id, senderId);
      return;
    }

    // Check if already friends
    final alreadyFriends = await areFriends(senderId, receiverId);
    if (alreadyFriends) {
      throw Exception('Already friends');
    }

    await _firestore.collection('friend_requests').add({
      'senderId': senderId,
      'senderName': senderName,
      'senderAvatarStyle': senderAvatarStyle,
      'receiverId': receiverId,
      'receiverName': receiverName,
      'receiverAvatarStyle': receiverAvatarStyle,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Accept a friend request
  Future<void> acceptFriendRequest(
    String requestId,
    String currentUserId,
  ) async {
    final requestDoc = await _firestore
        .collection('friend_requests')
        .doc(requestId)
        .get();
    if (!requestDoc.exists) {
      throw Exception('Friend request not found');
    }

    final request = FriendRequest.fromFirestore(requestDoc);

    // Fetch both users' bio from the users collection
    final senderDoc = await _firestore
        .collection('users')
        .doc(request.senderId)
        .get();
    final receiverDoc = await _firestore
        .collection('users')
        .doc(request.receiverId)
        .get();

    final senderBio = (senderDoc.data()?['bio'] as String?) ?? '';
    final receiverBio = (receiverDoc.data()?['bio'] as String?) ?? '';

    // Update request status
    await _firestore.collection('friend_requests').doc(requestId).update({
      'status': 'accepted',
      'respondedAt': FieldValue.serverTimestamp(),
    });

    // Create friendship document
    final friendshipId = _getFriendshipId(request.senderId, request.receiverId);
    await _firestore.collection('friendships').doc(friendshipId).set({
      'users': [request.senderId, request.receiverId],
      'user1Id': request.senderId,
      'user1Name': request.senderName,
      'user1AvatarStyle': request.senderAvatarStyle,
      'user2Id': request.receiverId,
      'user2Name': request.receiverName,
      'user2AvatarStyle': request.receiverAvatarStyle,
      'user1Bio': senderBio,
      'user2Bio': receiverBio,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Reject a friend request
  Future<void> rejectFriendRequest(String requestId) async {
    await _firestore.collection('friend_requests').doc(requestId).update({
      'status': 'rejected',
      'respondedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Cancel a sent friend request
  Future<void> cancelFriendRequest(String requestId) async {
    await _firestore.collection('friend_requests').doc(requestId).delete();
  }

  /// Remove a friend
  Future<void> removeFriend(String userId, String friendId) async {
    final friendshipId = _getFriendshipId(userId, friendId);
    await _firestore.collection('friendships').doc(friendshipId).delete();
  }

  /// Get pending friend requests received by user
  Stream<List<FriendRequest>> getReceivedRequests(String userId) {
    return _firestore
        .collection('friend_requests')
        .where('receiverId', isEqualTo: userId)
        .where('status', isEqualTo: 'pending')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => FriendRequest.fromFirestore(doc))
              .toList(),
        );
  }

  /// Get pending friend requests sent by user
  Stream<List<FriendRequest>> getSentRequests(String userId) {
    return _firestore
        .collection('friend_requests')
        .where('senderId', isEqualTo: userId)
        .where('status', isEqualTo: 'pending')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => FriendRequest.fromFirestore(doc))
              .toList(),
        );
  }

  /// Get user's friends list
  Stream<List<Friendship>> getFriends(String userId) {
    return _firestore
        .collection('friendships')
        .where('users', arrayContains: userId)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Friendship.fromFirestore(doc, userId))
              .toList(),
        );
  }

  /// Check if two users are friends
  Future<bool> areFriends(String userId1, String userId2) async {
    final friendshipId = _getFriendshipId(userId1, userId2);
    final doc = await _firestore
        .collection('friendships')
        .doc(friendshipId)
        .get();
    return doc.exists;
  }

  /// Get friendship status between two users
  Future<FriendshipStatus> getFriendshipStatus(
    String currentUserId,
    String otherUserId,
  ) async {
    // Check if already friends
    if (await areFriends(currentUserId, otherUserId)) {
      return FriendshipStatus.friends;
    }

    // Check for pending sent request
    final sentRequest = await _firestore
        .collection('friend_requests')
        .where('senderId', isEqualTo: currentUserId)
        .where('receiverId', isEqualTo: otherUserId)
        .where('status', isEqualTo: 'pending')
        .get();

    if (sentRequest.docs.isNotEmpty) {
      return FriendshipStatus.requestSent;
    }

    // Check for pending received request
    final receivedRequest = await _firestore
        .collection('friend_requests')
        .where('senderId', isEqualTo: otherUserId)
        .where('receiverId', isEqualTo: currentUserId)
        .where('status', isEqualTo: 'pending')
        .get();

    if (receivedRequest.docs.isNotEmpty) {
      return FriendshipStatus.requestReceived;
    }

    return FriendshipStatus.notFriends;
  }

  /// Get pending request ID if exists
  Future<String?> getPendingRequestId(
    String senderId,
    String receiverId,
  ) async {
    final request = await _firestore
        .collection('friend_requests')
        .where('senderId', isEqualTo: senderId)
        .where('receiverId', isEqualTo: receiverId)
        .where('status', isEqualTo: 'pending')
        .get();

    if (request.docs.isNotEmpty) {
      return request.docs.first.id;
    }
    return null;
  }

  /// Get count of pending received requests
  Stream<int> getPendingRequestsCount(String userId) {
    return _firestore
        .collection('friend_requests')
        .where('receiverId', isEqualTo: userId)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snapshot) => snapshot.docs.length);
  }

  /// Generate consistent friendship ID
  String _getFriendshipId(String userId1, String userId2) {
    final ids = [userId1, userId2]..sort();
    return '${ids[0]}_${ids[1]}';
  }
}

enum FriendshipStatus { friends, requestSent, requestReceived, notFriends }
