import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../core/theme/app_theme.dart';
import '../../data/services/preferences_service.dart';
import '../../data/services/firebase_auth_service.dart';
import '../../data/services/avatar_service.dart';
import '../../data/services/chat_service.dart';
import '../../data/services/cache_service.dart';
import '../../data/services/status_service.dart';
import '../../data/services/friend_service.dart';
import '../../domain/models/status.dart';
import '../../domain/models/friend_request.dart';
import '../widgets/avatar_selector.dart';
import 'chat_page.dart';
import 'status_upload_page.dart';
import 'status_view_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({Key? key}) : super(key: key);

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final _authService = FirebaseAuthService();
  final _preferencesService = PreferencesService();
  final _cacheService = CacheService();
  final _friendService = FriendService();
  final _chatService = ChatService();
  final _statusService =
      StatusService(); // Single instance to avoid stream recreation
  late String userName = '';
  late String userEmail = '';
  late String userId = '';
  late String avatarStyle = 'avataaars';
  late String userBio = '';
  int _selectedIndex = 0;
  bool _isUserDataLoaded = false; // Track if user data is loaded
  Stream<List<UserStatusCollection>>? _statusStream; // Cache the status stream

  // Tab controller for contacts sub-tabs
  late TabController _contactsTabController;
  int _contactsTabIndex = 0;

  // Track which requests sub-tab is selected (0 = Received, 1 = Sent)
  int _requestsSubTabIndex = 0;

  // Heartbeat timer for online status
  Timer? _heartbeatTimer;

  // Badge counts
  int _totalUnreadMessages = 0;
  int _pendingFriendRequests = 0;
  StreamSubscription<int>? _unreadMessagesSubscription;
  StreamSubscription<int>? _friendRequestsSubscription;

  // Cache unread count streams to prevent recreation on rebuild
  final Map<String, Stream<int>> _unreadCountStreams = {};
  // Cache the latest unread counts per conversation to provide
  // instant initialData to StreamBuilders and avoid flicker when
  // the conversation list is reordered or a new conversation arrives.
  final Map<String, int> _cachedUnreadCounts = {};

  // Cache conversations list to prevent flicker
  List<QueryDocumentSnapshot>? _cachedConversations;
  StreamSubscription<QuerySnapshot>? _conversationsSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _contactsTabController = TabController(length: 3, vsync: this);
    _contactsTabController.addListener(() {
      if (!_contactsTabController.indexIsChanging) {
        setState(() {
          _contactsTabIndex = _contactsTabController.index;
        });
      }
    });
    _loadUserData();
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    _unreadMessagesSubscription?.cancel();
    _friendRequestsSubscription?.cancel();
    _conversationsSubscription?.cancel();
    _contactsTabController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    // Set user offline when leaving the app
    if (userId.isNotEmpty) {
      _authService.updateUserOnlineStatus(userId, false);
    }
    super.dispose();
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    // Update lastSeen every 30 seconds while app is active
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (userId.isNotEmpty) {
        _authService.updateUserOnlineStatus(userId, true);
      }
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    print('HomePage: App lifecycle state changed to: $state');
    if (userId.isEmpty) {
      print('HomePage: userId is empty, skipping online status update');
      return;
    }

    if (state == AppLifecycleState.resumed) {
      // App came to foreground - set online and start heartbeat
      print('HomePage: Setting user online (resumed)');
      _authService.updateUserOnlineStatus(userId, true);
      _startHeartbeat();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      // App went to background or is being closed - set offline and stop heartbeat
      print('HomePage: Setting user offline ($state)');
      _stopHeartbeat();
      _authService.updateUserOnlineStatus(userId, false);
    }
  }

  Future<void> _loadUserData() async {
    await _preferencesService.init();
    final loadedUserId = _preferencesService.getUserId() ?? '';
    print('HomePage: Loaded userId: $loadedUserId');

    // Create the status stream only once when userId is available
    Stream<List<UserStatusCollection>>? statusStream;
    if (loadedUserId.isNotEmpty) {
      print('HomePage: Creating status stream for user: $loadedUserId');
      statusStream = _statusService.getStatusesByUser(loadedUserId);
    }

    setState(() {
      userName = _preferencesService.getUserName() ?? 'User';
      userEmail = _preferencesService.getUserEmail() ?? 'user@example.com';
      userId = loadedUserId;
      avatarStyle = _preferencesService.getAvatarStyle();
      userBio = _preferencesService.getUserBio() ?? '';
      _isUserDataLoaded = loadedUserId.isNotEmpty;
      _statusStream = statusStream;
    });

    // Set user as online and start heartbeat
    if (loadedUserId.isNotEmpty) {
      _authService.updateUserOnlineStatus(loadedUserId, true);
      _startHeartbeat();
      _setupBadgeListeners(loadedUserId);
    }
  }

  void _setupBadgeListeners(String loadedUserId) {
    // Listen to unread messages count
    print('HomePage: Setting up badge listeners for user: $loadedUserId');
    _unreadMessagesSubscription = _chatService
        .getTotalUnreadCount(loadedUserId)
        .listen((count) {
          print('HomePage: Received unread count: $count');
          if (mounted) {
            setState(() {
              _totalUnreadMessages = count;
            });
          }
        });

    // Listen to pending friend requests count
    _friendRequestsSubscription = _friendService
        .getPendingRequestsCount(loadedUserId)
        .listen((count) {
          if (mounted) {
            setState(() {
              _pendingFriendRequests = count;
            });
          }
        });

    // Listen to conversations - cache them to prevent flicker
    _conversationsSubscription = FirebaseFirestore.instance
        .collection('conversations')
        .where('participants', arrayContains: loadedUserId)
        .orderBy('lastMessageTime', descending: true)
        .snapshots()
        .listen((snapshot) {
          if (mounted) {
            setState(() {
              _cachedConversations = snapshot.docs;
            });
          }
        });
  }

  Future<void> _handleLogout() async {
    await _authService.logout();
    if (mounted) {
      _cacheService.clearAll();
      Navigator.of(context).pushReplacementNamed('/login');
    }
  }

  void _showEditProfileDialog() {
    final nameController = TextEditingController(text: userName);
    final bioController = TextEditingController(text: userBio);
    bool isLoading = false;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                Icon(
                  CupertinoIcons.person_crop_circle_badge_checkmark,
                  color: AppTheme.primaryGreen,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Text(
                  'Edit Profile',
                  style: GoogleFonts.poppins(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.darkText,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Avatar preview with edit option
                  GestureDetector(
                    onTap: () {
                      Navigator.pop(dialogContext);
                      showDialog(
                        context: context,
                        builder: (context) => AvatarSelector(
                          userName: userName,
                          initialStyle: avatarStyle,
                          onStyleSelected: (selectedStyle) async {
                            await _authService.updateAvatarStyle(
                              userId,
                              selectedStyle,
                            );
                            setState(() {
                              avatarStyle = selectedStyle;
                            });
                          },
                        ),
                      );
                    },
                    child: Stack(
                      children: [
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.primaryGreen,
                              width: 2,
                            ),
                          ),
                          child: ClipOval(
                            child: SvgPicture.network(
                              AvatarService.generateAvatarUrl(
                                userName,
                                style: avatarStyle,
                              ),
                              placeholderBuilder: (context) => Container(
                                color: AppTheme.primaryGreen.withOpacity(0.2),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryGreen,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: const Icon(
                              CupertinoIcons.camera,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap to change avatar',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: AppTheme.lightText,
                    ),
                  ),
                  const SizedBox(height: 24),
                  // Name field
                  TextField(
                    controller: nameController,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      color: AppTheme.darkText,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Display Name',
                      labelStyle: GoogleFonts.poppins(
                        color: AppTheme.lightText,
                      ),
                      prefixIcon: const Icon(
                        CupertinoIcons.person,
                        color: AppTheme.primaryGreen,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: AppTheme.mediumGray),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: AppTheme.primaryGreen,
                          width: 2,
                        ),
                      ),
                      filled: true,
                      fillColor: AppTheme.lightGray,
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Bio field
                  TextField(
                    controller: bioController,
                    maxLines: 3,
                    maxLength: 150,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      color: AppTheme.darkText,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Bio',
                      hintText: 'Tell us about yourself...',
                      hintStyle: GoogleFonts.poppins(
                        color: AppTheme.lightText.withOpacity(0.5),
                      ),
                      labelStyle: GoogleFonts.poppins(
                        color: AppTheme.lightText,
                      ),
                      prefixIcon: const Padding(
                        padding: EdgeInsets.only(bottom: 50),
                        child: Icon(
                          CupertinoIcons.text_quote,
                          color: AppTheme.primaryGreen,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: AppTheme.mediumGray),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: AppTheme.primaryGreen,
                          width: 2,
                        ),
                      ),
                      filled: true,
                      fillColor: AppTheme.lightGray,
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Email field (read-only)
                  TextField(
                    controller: TextEditingController(text: userEmail),
                    readOnly: true,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      color: AppTheme.lightText,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Email (cannot be changed)',
                      labelStyle: GoogleFonts.poppins(
                        color: AppTheme.lightText,
                      ),
                      prefixIcon: const Icon(
                        CupertinoIcons.mail,
                        color: AppTheme.mediumGray,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: AppTheme.mediumGray),
                      ),
                      filled: true,
                      fillColor: AppTheme.lightGray.withOpacity(0.5),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.poppins(
                    color: AppTheme.lightText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: isLoading
                    ? null
                    : () async {
                        final newName = nameController.text.trim();
                        final newBio = bioController.text.trim();

                        if (newName.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Name cannot be empty',
                                style: GoogleFonts.poppins(),
                              ),
                              backgroundColor: Colors.red,
                            ),
                          );
                          return;
                        }

                        if (newName == userName && newBio == userBio) {
                          Navigator.pop(dialogContext);
                          return;
                        }

                        setDialogState(() => isLoading = true);

                        try {
                          await _authService.updateUserProfile(
                            uid: userId,
                            name: newName,
                            bio: newBio,
                          );

                          setState(() {
                            userName = newName;
                            userBio = newBio;
                          });

                          if (mounted) {
                            Navigator.pop(dialogContext);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Profile updated successfully!',
                                  style: GoogleFonts.poppins(),
                                ),
                                backgroundColor: AppTheme.primaryGreen,
                              ),
                            );
                          }
                        } catch (e) {
                          setDialogState(() => isLoading = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Failed to update profile: $e',
                                style: GoogleFonts.poppins(),
                              ),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'Save',
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _buildMessagesTab(), // Index 0: Chat
          _buildUsersTab(), // Index 1: Contacts
          _buildProfileTab(), // Index 2: Plus (placeholder)
          _buildCallsTab(), // Index 3: Calls
          _buildProfileTab(), // Index 4: Profile
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppTheme.white,
          border: Border(top: BorderSide(color: AppTheme.mediumGray, width: 1)),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                // Chat with unread badge
                GestureDetector(
                  onTap: () => setState(() => _selectedIndex = 0),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _selectedIndex == 0
                              ? AppTheme.primaryGreen.withOpacity(0.1)
                              : Colors.transparent,
                        ),
                        child: Icon(
                          CupertinoIcons.bubble_left_fill,
                          size: 28,
                          color: _selectedIndex == 0
                              ? AppTheme.primaryGreen
                              : AppTheme.darkGray,
                        ),
                      ),
                      if (_totalUnreadMessages > 0)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                _totalUnreadMessages > 99
                                    ? '99+'
                                    : _totalUnreadMessages.toString(),
                                style: GoogleFonts.poppins(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // Contacts with friend request badge
                GestureDetector(
                  onTap: () => setState(() => _selectedIndex = 1),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _selectedIndex == 1
                              ? AppTheme.primaryGreen.withOpacity(0.1)
                              : Colors.transparent,
                        ),
                        child: Icon(
                          CupertinoIcons.person_2,
                          size: 28,
                          color: _selectedIndex == 1
                              ? AppTheme.primaryGreen
                              : AppTheme.darkGray,
                        ),
                      ),
                      if (_pendingFriendRequests > 0)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                _pendingFriendRequests > 99
                                    ? '99+'
                                    : _pendingFriendRequests.toString(),
                                style: GoogleFonts.poppins(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // Plus Button (center FAB)
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.primaryGreen,
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primaryGreen.withOpacity(0.4),
                        blurRadius: 16,
                        spreadRadius: 3,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: IconButton(
                    icon: const Icon(
                      CupertinoIcons.plus,
                      size: 32,
                      color: Colors.white,
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const StatusUploadPage(),
                        ),
                      );
                    },
                  ),
                ),
                // Calls
                GestureDetector(
                  onTap: () => setState(() => _selectedIndex = 3),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _selectedIndex == 3
                          ? AppTheme.primaryGreen.withOpacity(0.1)
                          : Colors.transparent,
                    ),
                    child: Icon(
                      CupertinoIcons.phone_fill,
                      size: 28,
                      color: _selectedIndex == 3
                          ? AppTheme.primaryGreen
                          : AppTheme.darkGray,
                    ),
                  ),
                ),
                // Profile
                GestureDetector(
                  onTap: () => setState(() => _selectedIndex = 4),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _selectedIndex == 4
                          ? AppTheme.primaryGreen.withOpacity(0.1)
                          : Colors.transparent,
                    ),
                    child: Icon(
                      CupertinoIcons.person_fill,
                      size: 28,
                      color: _selectedIndex == 4
                          ? AppTheme.primaryGreen
                          : AppTheme.darkGray,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // MESSAGES TAB
  Widget _buildMessagesTab() {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Messages',
                  style: GoogleFonts.poppins(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.darkText,
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        CupertinoIcons.search,
                        size: 24,
                        color: AppTheme.darkText,
                      ),
                      onPressed: () {},
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(
                        CupertinoIcons.pencil,
                        size: 24,
                        color: AppTheme.darkText,
                      ),
                      onPressed: () {},
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Stories/Status Section
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 100,
                  child: _isUserDataLoaded && _statusStream != null
                      ? StreamBuilder<List<UserStatusCollection>>(
                          stream: _statusStream,
                          builder: (context, statusSnapshot) {
                            print(
                              'HomePage StreamBuilder: connectionState=${statusSnapshot.connectionState}, hasData=${statusSnapshot.hasData}, hasError=${statusSnapshot.hasError}',
                            );
                            if (statusSnapshot.hasError) {
                              print(
                                'HomePage StreamBuilder ERROR: ${statusSnapshot.error}',
                              );
                            }
                            final userStatuses = statusSnapshot.data ?? [];
                            print(
                              'HomePage StreamBuilder: Received ${userStatuses.length} user status collections',
                            );

                            return ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount:
                                  userStatuses.length +
                                  1, // +1 for "Add Status"
                              itemBuilder: (context, index) {
                                // First item is always "Add Status" / My Status
                                if (index == 0) {
                                  return _buildMyStatusItem(userStatuses);
                                }

                                // Other users' statuses
                                final userStatus = userStatuses[index - 1];
                                // Skip current user's status in the list (shown in first item)
                                if (userStatus.oderId == userId) {
                                  return const SizedBox.shrink();
                                }

                                return _buildUserStatusItem(userStatus);
                              },
                            );
                          },
                        )
                      : _buildStatusLoadingPlaceholder(),
                ),
              ],
            ),
          ),
          Expanded(
            child: !_isUserDataLoaded || userId.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _cachedConversations == null
                ? const Center(child: CircularProgressIndicator())
                : _cachedConversations!.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          CupertinoIcons.bubble_left,
                          size: 80,
                          color: AppTheme.mediumGray,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No messages yet',
                          style: GoogleFonts.poppins(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.darkText,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Start chatting with someone from the Users tab',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: AppTheme.lightText,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: _cachedConversations!.length,
                    addAutomaticKeepAlives: true,
                    addRepaintBoundaries: true,
                    itemBuilder: (context, index) {
                      final conversation = _cachedConversations![index];
                      final conversationId = conversation.id;
                      final conversationData =
                          conversation.data() as Map<String, dynamic>?;
                      final lastMessagePlaintext =
                          conversationData?['lastMessagePlaintext'] ?? '';
                      final lastMessageEncrypted =
                          conversationData?['lastMessage'] ?? '';
                      final lastMessageTime =
                          conversationData?['lastMessageTime'] as Timestamp?;

                      // Skip if no message data
                      if (lastMessageEncrypted.isEmpty &&
                          lastMessagePlaintext.isEmpty) {
                        return const SizedBox.shrink();
                      }

                      // Use RepaintBoundary + key to prevent unnecessary rebuilds
                      return RepaintBoundary(
                        child: KeyedSubtree(
                          key: ValueKey('conv_$conversationId'),
                          child: _buildConversationItem(
                            conversationId: conversationId,
                            lastMessagePlaintext: lastMessagePlaintext,
                            lastMessageTime: lastMessageTime,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildConversationItem({
    required String conversationId,
    required String lastMessagePlaintext,
    required Timestamp? lastMessageTime,
  }) {
    // Parse conversation ID to get other user ID
    final parts = conversationId.split('_');
    final otherUserId = parts[0] == userId ? parts[1] : parts[0];

    // Use cached data as initial value to prevent flicker
    final cachedUserData = _cacheService.getCachedUserData(otherUserId);

    return FutureBuilder<Map<String, dynamic>>(
      future: _cacheService.getUserData(otherUserId),
      initialData: cachedUserData,
      builder: (context, userSnapshot) {
        if (!userSnapshot.hasData || userSnapshot.data!.isEmpty) {
          return const SizedBox.shrink();
        }

        final otherUserData = userSnapshot.data!;
        final otherUserName = otherUserData['name'] ?? 'Unknown';
        final otherUserAvatar = otherUserData['avatarStyle'] ?? 'avataaars';

        // Get cached stream or create new one (prevents stream recreation on rebuild)
        _unreadCountStreams[conversationId] ??= _chatService.getUnreadCount(
          conversationId,
          userId,
        );

        return StreamBuilder<int>(
          stream: _unreadCountStreams[conversationId],
          // Provide a cached value as initialData to avoid a brief
          // period where the snapshot is null (which causes highlights
          // to disappear when the list rebuilds/reorders).
          initialData: _cachedUnreadCounts[conversationId] ?? 0,
          builder: (context, unreadSnapshot) {
            final unreadCount =
                unreadSnapshot.data ?? _cachedUnreadCounts[conversationId] ?? 0;
            // Persist latest unread count for next rebuilds/reorders
            _cachedUnreadCounts[conversationId] = unreadCount;
            final hasUnread = unreadCount > 0;

            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => ChatPage(
                          conversationId: conversationId,
                          otherUserId: otherUserId,
                          otherUserName: otherUserName,
                          otherUserAvatarStyle: otherUserAvatar,
                          currentUserId: userId,
                          currentUserName: userName,
                        ),
                      ),
                    );
                  },
                  onLongPress: () {
                    _showChatOptionsSheet(
                      context,
                      conversationId,
                      otherUserName,
                    );
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: hasUnread
                          ? AppTheme.primaryGreen.withOpacity(0.08)
                          : Colors.transparent,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.primaryGreen,
                              width: 2,
                            ),
                          ),
                          child: ClipOval(
                            child: SvgPicture.network(
                              AvatarService.generateAvatarUrl(
                                otherUserName,
                                style: otherUserAvatar,
                              ),
                              placeholderBuilder: (context) {
                                return Container(
                                  color: AppTheme.primaryGreen.withOpacity(0.2),
                                  child: const Icon(
                                    CupertinoIcons.person,
                                    color: AppTheme.primaryGreen,
                                    size: 28,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                otherUserName,
                                style: GoogleFonts.poppins(
                                  fontSize: 15,
                                  fontWeight: hasUnread
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: AppTheme.darkText,
                                ),
                              ),
                              const SizedBox(height: 4),
                              FutureBuilder<String>(
                                future: _getMessagePreview(
                                  conversationId,
                                  lastMessagePlaintext,
                                ),
                                initialData:
                                    _cacheService
                                        .getCachedConversationPlaintext(
                                          conversationId,
                                        ) ??
                                    (lastMessagePlaintext.isNotEmpty
                                        ? lastMessagePlaintext
                                        : null),
                                builder: (context, msgSnapshot) {
                                  final displayMessage =
                                      (msgSnapshot.data?.isNotEmpty ?? false)
                                      ? msgSnapshot.data!
                                      : '[Message]';
                                  final preview = displayMessage.length > 50
                                      ? '${displayMessage.substring(0, 50)}...'
                                      : displayMessage;
                                  return Text(
                                    preview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.poppins(
                                      fontSize: 13,
                                      fontWeight: hasUnread
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: hasUnread
                                          ? AppTheme.darkText
                                          : AppTheme.lightText,
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _formatConversationTime(lastMessageTime),
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                                color: hasUnread
                                    ? AppTheme.primaryGreen
                                    : AppTheme.lightText,
                              ),
                            ),
                            if (hasUnread) ...[
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryGreen,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  unreadCount > 99
                                      ? '99+'
                                      : unreadCount.toString(),
                                  style: GoogleFonts.poppins(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatConversationTime(Timestamp? timestamp) {
    if (timestamp == null) return '';

    final dateTime = timestamp.toDate();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final messageDate = DateTime(dateTime.year, dateTime.month, dateTime.day);

    if (messageDate == today) {
      return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
    } else if (messageDate == today.subtract(const Duration(days: 1))) {
      return 'Yesterday';
    } else {
      return '${dateTime.day}/${dateTime.month}';
    }
  }

  void _showChatOptionsSheet(
    BuildContext context,
    String conversationId,
    String otherUserName,
  ) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(
          otherUserName,
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              _showDeleteChatConfirmation(
                context,
                conversationId,
                otherUserName,
              );
            },
            child: Text('Delete Chat', style: GoogleFonts.poppins()),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  void _showDeleteChatConfirmation(
    BuildContext context,
    String conversationId,
    String otherUserName,
  ) {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    showCupertinoDialog(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(
          'Delete Chat',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Are you sure you want to delete the entire conversation with $otherUserName? This will remove all messages and cannot be undone.',
          style: GoogleFonts.poppins(),
        ),
        actions: [
          CupertinoDialogAction(
            child: Text('Cancel', style: GoogleFonts.poppins()),
            onPressed: () => Navigator.pop(dialogContext),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: Text('Delete', style: GoogleFonts.poppins()),
            onPressed: () async {
              Navigator.pop(dialogContext);
              try {
                await ChatService().deleteConversation(conversationId);
                scaffoldMessenger.showSnackBar(
                  SnackBar(
                    content: Text('Chat deleted'),
                    backgroundColor: AppTheme.primaryGreen,
                  ),
                );
              } catch (e) {
                scaffoldMessenger.showSnackBar(
                  SnackBar(
                    content: Text('Failed to delete chat'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  // CONTACTS TAB - with sub-tabs for Friends, Requests, and Find Users
  Widget _buildUsersTab() {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Contacts',
                  style: GoogleFonts.poppins(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.darkText,
                  ),
                ),
                // Show pending requests badge
                StreamBuilder<int>(
                  stream: _friendService.getPendingRequestsCount(userId),
                  builder: (context, snapshot) {
                    final count = snapshot.data ?? 0;
                    return Stack(
                      children: [
                        IconButton(
                          icon: const Icon(
                            CupertinoIcons.person_add,
                            size: 24,
                            color: AppTheme.darkText,
                          ),
                          onPressed: () {
                            _contactsTabController.animateTo(2);
                          },
                        ),
                        if (count > 0)
                          Positioned(
                            right: 8,
                            top: 8,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Colors.red,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                count > 9 ? '9+' : count.toString(),
                                style: GoogleFonts.poppins(
                                  fontSize: 10,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          // Tab Bar
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              color: AppTheme.lightGray,
              borderRadius: BorderRadius.circular(12),
            ),
            child: TabBar(
              controller: _contactsTabController,
              indicator: BoxDecoration(
                color: AppTheme.primaryGreen,
                borderRadius: BorderRadius.circular(10),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: Colors.white,
              unselectedLabelColor: AppTheme.darkText,
              labelStyle: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              unselectedLabelStyle: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              dividerColor: Colors.transparent,
              tabs: [
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(CupertinoIcons.person_2, size: 16),
                      const SizedBox(width: 4),
                      const Text('Friends'),
                    ],
                  ),
                ),
                // Requests tab with badge
                Tab(
                  child: StreamBuilder<int>(
                    stream: _friendService.getPendingRequestsCount(userId),
                    builder: (context, snapshot) {
                      final count = snapshot.data ?? 0;
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(CupertinoIcons.bell, size: 14),
                          const SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              'Requests',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (count > 0) ...[
                            const SizedBox(width: 2),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: _contactsTabIndex == 1
                                    ? Colors.white
                                    : Colors.red,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                count > 9 ? '9+' : count.toString(),
                                style: GoogleFonts.poppins(
                                  fontSize: 9,
                                  color: _contactsTabIndex == 1
                                      ? AppTheme.primaryGreen
                                      : Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(CupertinoIcons.search, size: 16),
                      const SizedBox(width: 4),
                      const Text('Find'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Tab Views
          Expanded(
            child: TabBarView(
              controller: _contactsTabController,
              children: [
                _buildFriendsListTab(),
                _buildRequestsTab(),
                _buildFindUsersTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // FRIENDS LIST TAB
  Widget _buildFriendsListTab() {
    return StreamBuilder<List<Friendship>>(
      stream: _friendService.getFriends(userId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final friends = snapshot.data ?? [];

        if (friends.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  CupertinoIcons.person_2,
                  size: 64,
                  color: AppTheme.primaryGreen.withOpacity(0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  'No friends yet',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Find users and send friend requests\nto start chatting!',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    color: AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => _contactsTabController.animateTo(2),
                  icon: const Icon(CupertinoIcons.search),
                  label: Text('Find Users', style: GoogleFonts.poppins()),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: friends.length,
          itemBuilder: (context, index) {
            final friend = friends[index];
            return _buildFriendItem(friend);
          },
        );
      },
    );
  }

  Widget _buildFriendItem(Friendship friend) {
    // Use StreamBuilder to get live user data from Firestore (like Find tab)
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(friend.oderId)
          .snapshots(),
      builder: (context, snapshot) {
        // Get live user data or fallback to friendship data
        final userData = snapshot.data?.data() as Map<String, dynamic>? ?? {};
        final liveName = userData['name'] as String? ?? friend.name;
        final liveAvatarStyle =
            userData['avatarStyle'] as String? ?? friend.avatarStyle;
        final liveBio = userData['bio'] as String? ?? friend.bio;

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                final chatService = ChatService();
                final conversationId = chatService.getConversationId(
                  userId,
                  friend.oderId,
                );
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => ChatPage(
                      conversationId: conversationId,
                      otherUserId: friend.oderId,
                      otherUserName: liveName,
                      otherUserAvatarStyle: liveAvatarStyle,
                      currentUserId: userId,
                      currentUserName: userName,
                    ),
                  ),
                );
              },
              onLongPress: () => _showFriendOptionsSheet(friend),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.lightGray),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.primaryGreen,
                          width: 2,
                        ),
                      ),
                      child: ClipOval(
                        child: SvgPicture.network(
                          AvatarService.generateAvatarUrl(
                            liveName,
                            style: liveAvatarStyle,
                          ),
                          placeholderBuilder: (context) => Container(
                            color: AppTheme.primaryGreen.withOpacity(0.2),
                            child: const Icon(
                              CupertinoIcons.person,
                              color: AppTheme.primaryGreen,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            liveName,
                            style: GoogleFonts.poppins(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.darkText,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            liveBio.isNotEmpty ? liveBio : 'No bio',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: AppTheme.lightText,
                              fontStyle: liveBio.isEmpty
                                  ? FontStyle.italic
                                  : FontStyle.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        CupertinoIcons.bubble_left,
                        color: AppTheme.primaryGreen,
                      ),
                      onPressed: () {
                        final chatService = ChatService();
                        final conversationId = chatService.getConversationId(
                          userId,
                          friend.oderId,
                        );
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => ChatPage(
                              conversationId: conversationId,
                              otherUserId: friend.oderId,
                              otherUserName: liveName,
                              otherUserAvatarStyle: liveAvatarStyle,
                              currentUserId: userId,
                              currentUserName: userName,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showFriendOptionsSheet(Friendship friend) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(
          friend.name,
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              final chatService = ChatService();
              final conversationId = chatService.getConversationId(
                userId,
                friend.oderId,
              );
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => ChatPage(
                    conversationId: conversationId,
                    otherUserId: friend.oderId,
                    otherUserName: friend.name,
                    otherUserAvatarStyle: friend.avatarStyle,
                    currentUserId: userId,
                    currentUserName: userName,
                  ),
                ),
              );
            },
            child: Text('Send Message', style: GoogleFonts.poppins()),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              _showRemoveFriendConfirmation(friend);
            },
            child: Text('Remove Friend', style: GoogleFonts.poppins()),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  void _showRemoveFriendConfirmation(Friendship friend) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(
          'Remove Friend',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Are you sure you want to remove ${friend.name} from your friends?',
          style: GoogleFonts.poppins(),
        ),
        actions: [
          CupertinoDialogAction(
            child: Text('Cancel', style: GoogleFonts.poppins()),
            onPressed: () => Navigator.pop(context),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: Text('Remove', style: GoogleFonts.poppins()),
            onPressed: () async {
              Navigator.pop(context);
              try {
                await _friendService.removeFriend(userId, friend.oderId);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('${friend.name} removed from friends'),
                      backgroundColor: AppTheme.primaryGreen,
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Failed to remove friend'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  // REQUESTS TAB
  Widget _buildRequestsTab() {
    return Column(
      children: [
        // Sub-tabs for Received and Sent requests
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            children: [
              Expanded(
                child: StreamBuilder<List<FriendRequest>>(
                  stream: _friendService.getReceivedRequests(userId),
                  builder: (context, snapshot) {
                    final count = snapshot.data?.length ?? 0;
                    return GestureDetector(
                      onTap: () => setState(() => _requestsSubTabIndex = 0),
                      child: _buildRequestSubTab(
                        'Received',
                        count,
                        CupertinoIcons.tray_arrow_down,
                        _requestsSubTabIndex == 0,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StreamBuilder<List<FriendRequest>>(
                  stream: _friendService.getSentRequests(userId),
                  builder: (context, snapshot) {
                    final count = snapshot.data?.length ?? 0;
                    return GestureDetector(
                      onTap: () => setState(() => _requestsSubTabIndex = 1),
                      child: _buildRequestSubTab(
                        'Sent',
                        count,
                        CupertinoIcons.tray_arrow_up,
                        _requestsSubTabIndex == 1,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _requestsSubTabIndex == 0
              ? _buildReceivedRequestsList()
              : _buildSentRequestsList(),
        ),
      ],
    );
  }

  Widget _buildRequestSubTab(
    String title,
    int count,
    IconData icon,
    bool isSelected,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: isSelected
            ? AppTheme.primaryGreen.withOpacity(0.1)
            : AppTheme.lightGray,
        borderRadius: BorderRadius.circular(12),
        border: isSelected ? Border.all(color: AppTheme.primaryGreen) : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 18,
            color: isSelected ? AppTheme.primaryGreen : AppTheme.darkText,
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isSelected ? AppTheme.primaryGreen : AppTheme.darkText,
            ),
          ),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected ? AppTheme.primaryGreen : AppTheme.darkText,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                count.toString(),
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReceivedRequestsList() {
    return StreamBuilder<List<FriendRequest>>(
      stream: _friendService.getReceivedRequests(userId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final requests = snapshot.data ?? [];

        if (requests.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  CupertinoIcons.bell_slash,
                  size: 64,
                  color: AppTheme.primaryGreen.withOpacity(0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  'No pending requests',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Friend requests you receive\nwill appear here',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    color: AppTheme.lightText,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: requests.length,
          itemBuilder: (context, index) {
            final request = requests[index];
            return _buildReceivedRequestItem(request);
          },
        );
      },
    );
  }

  Widget _buildReceivedRequestItem(FriendRequest request) {
    // Fetch live user data instead of using stale request data
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(request.senderId)
          .snapshots(),
      builder: (context, snapshot) {
        // Use request data as fallback while loading
        final userData = snapshot.data?.data() as Map<String, dynamic>?;
        final senderName = userData?['name'] ?? request.senderName;
        final senderAvatarStyle =
            userData?['avatarStyle'] ?? request.senderAvatarStyle;

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.primaryGreen.withOpacity(0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.primaryGreen.withOpacity(0.2)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.primaryGreen,
                          width: 2,
                        ),
                      ),
                      child: ClipOval(
                        child: SvgPicture.network(
                          AvatarService.generateAvatarUrl(
                            senderName,
                            style: senderAvatarStyle,
                          ),
                          placeholderBuilder: (context) => Container(
                            color: AppTheme.primaryGreen.withOpacity(0.2),
                            child: const Icon(
                              CupertinoIcons.person,
                              color: AppTheme.primaryGreen,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            senderName,
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.darkText,
                            ),
                          ),
                          Text(
                            'Wants to be your friend',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: AppTheme.lightText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _rejectRequest(request),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: const BorderSide(color: Colors.red),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          'Decline',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => _acceptRequest(request),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryGreen,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          'Accept',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _acceptRequest(FriendRequest request) async {
    try {
      await _friendService.acceptFriendRequest(request.id, userId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('You are now friends with ${request.senderName}!'),
            backgroundColor: AppTheme.primaryGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to accept request'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _rejectRequest(FriendRequest request) async {
    try {
      await _friendService.rejectFriendRequest(request.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Request declined'),
            backgroundColor: AppTheme.lightText,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to decline request'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // SENT REQUESTS LIST
  Widget _buildSentRequestsList() {
    return StreamBuilder<List<FriendRequest>>(
      stream: _friendService.getSentRequests(userId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final requests = snapshot.data ?? [];

        if (requests.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  CupertinoIcons.paperplane,
                  size: 64,
                  color: AppTheme.primaryGreen.withOpacity(0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  'No sent requests',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Friend requests you send\nwill appear here',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    color: AppTheme.lightText,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: requests.length,
          itemBuilder: (context, index) {
            final request = requests[index];
            return _buildSentRequestItem(request);
          },
        );
      },
    );
  }

  Widget _buildSentRequestItem(FriendRequest request) {
    // Fetch live user data instead of using stale request data
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(request.receiverId)
          .snapshots(),
      builder: (context, snapshot) {
        // Use request data as fallback while loading
        final userData = snapshot.data?.data() as Map<String, dynamic>?;
        final receiverName = userData?['name'] ?? request.receiverName;
        final receiverAvatarStyle =
            userData?['avatarStyle'] ?? request.receiverAvatarStyle;

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.orange.withOpacity(0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.orange.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.orange, width: 2),
                  ),
                  child: ClipOval(
                    child: SvgPicture.network(
                      AvatarService.generateAvatarUrl(
                        receiverName,
                        style: receiverAvatarStyle,
                      ),
                      placeholderBuilder: (context) => Container(
                        color: Colors.orange.withOpacity(0.2),
                        child: const Icon(
                          CupertinoIcons.person,
                          color: Colors.orange,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        receiverName,
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.darkText,
                        ),
                      ),
                      Row(
                        children: [
                          Icon(
                            CupertinoIcons.clock,
                            size: 14,
                            color: Colors.orange,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Pending',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: Colors.orange,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: () => _cancelSentRequest(request),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _cancelSentRequest(FriendRequest request) async {
    try {
      await _friendService.cancelFriendRequest(request.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Request to ${request.receiverName} cancelled'),
            backgroundColor: AppTheme.lightText,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to cancel request'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // FIND USERS TAB
  Widget _buildFindUsersTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Text(
              'No users found',
              style: GoogleFonts.poppins(
                fontSize: 16,
                color: AppTheme.lightText,
              ),
            ),
          );
        }

        final users = snapshot.data!.docs;

        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: users.length,
          itemBuilder: (context, index) {
            final user = users[index];
            final userData = user.data() as Map<String, dynamic>?;
            final otherUserName = userData?['name'] ?? 'Unknown User';
            final otherUserBio = userData?['bio'] as String? ?? '';
            final otherUserAvatarStyle =
                userData?['avatarStyle'] as String? ?? 'avataaars';
            final otherUserId = user.id;

            // Skip current user
            if (otherUserId == userId) {
              return const SizedBox.shrink();
            }

            return FutureBuilder<FriendshipStatus>(
              future: _friendService.getFriendshipStatus(userId, otherUserId),
              builder: (context, statusSnapshot) {
                // Show loading indicator while fetching status
                final isLoading =
                    statusSnapshot.connectionState == ConnectionState.waiting;
                final status =
                    statusSnapshot.data ?? FriendshipStatus.notFriends;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.lightGray),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.primaryGreen,
                              width: 2,
                            ),
                          ),
                          child: ClipOval(
                            child: SvgPicture.network(
                              AvatarService.generateAvatarUrl(
                                otherUserName,
                                style: otherUserAvatarStyle,
                              ),
                              placeholderBuilder: (context) => Container(
                                color: AppTheme.primaryGreen.withOpacity(0.2),
                                child: const Icon(
                                  CupertinoIcons.person,
                                  color: AppTheme.primaryGreen,
                                  size: 28,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                otherUserName,
                                style: GoogleFonts.poppins(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.darkText,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                otherUserBio.isNotEmpty
                                    ? otherUserBio
                                    : 'No bio',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  color: AppTheme.lightText,
                                  fontStyle: otherUserBio.isEmpty
                                      ? FontStyle.italic
                                      : FontStyle.normal,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        isLoading
                            ? SizedBox(
                                width: 60,
                                child: Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTheme.primaryGreen,
                                    ),
                                  ),
                                ),
                              )
                            : _buildFriendshipButton(
                                status,
                                otherUserId,
                                otherUserName,
                                otherUserAvatarStyle,
                              ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildFriendshipButton(
    FriendshipStatus status,
    String otherUserId,
    String otherUserName,
    String otherUserAvatarStyle,
  ) {
    switch (status) {
      case FriendshipStatus.friends:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.primaryGreen.withOpacity(0.1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                CupertinoIcons.checkmark_circle_fill,
                color: AppTheme.primaryGreen,
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(
                'Friends',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: AppTheme.primaryGreen,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );

      case FriendshipStatus.requestSent:
        return OutlinedButton(
          onPressed: () async {
            final requestId = await _friendService.getPendingRequestId(
              userId,
              otherUserId,
            );
            if (requestId != null) {
              await _friendService.cancelFriendRequest(requestId);
              setState(() {});
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Request cancelled'),
                    backgroundColor: AppTheme.lightText,
                  ),
                );
              }
            }
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.lightText,
            side: BorderSide(color: AppTheme.lightText),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          child: Text(
            'Pending',
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        );

      case FriendshipStatus.requestReceived:
        return ElevatedButton(
          onPressed: () {
            _contactsTabController.animateTo(1); // Go to requests tab
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.orange,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          child: Text(
            'Respond',
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        );

      case FriendshipStatus.notFriends:
        return ElevatedButton.icon(
          onPressed: () => _sendFriendRequest(
            otherUserId,
            otherUserName,
            otherUserAvatarStyle,
          ),
          icon: const Icon(CupertinoIcons.person_add, size: 16),
          label: Text(
            'Add',
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        );
    }
  }

  Future<void> _sendFriendRequest(
    String otherUserId,
    String otherUserName,
    String otherUserAvatarStyle,
  ) async {
    try {
      await _friendService.sendFriendRequest(
        senderId: userId,
        senderName: userName,
        senderAvatarStyle: avatarStyle,
        receiverId: otherUserId,
        receiverName: otherUserName,
        receiverAvatarStyle: otherUserAvatarStyle,
      );
      setState(() {}); // Refresh UI
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Friend request sent to $otherUserName'),
            backgroundColor: AppTheme.primaryGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // CALLS TAB
  Widget _buildCallsTab() {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Calls',
                  style: GoogleFonts.poppins(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.darkText,
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    CupertinoIcons.plus_circle,
                    size: 24,
                    color: AppTheme.darkText,
                  ),
                  onPressed: () {},
                ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    CupertinoIcons.phone,
                    size: 64,
                    color: AppTheme.primaryGreen.withOpacity(0.3),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No recent calls',
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.lightText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // PROFILE TAB
  Widget _buildProfileTab() {
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 20),
              // Avatar with edit button
              Stack(
                children: [
                  Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.primaryGreen,
                        width: 3,
                      ),
                    ),
                    child: ClipOval(
                      child: SvgPicture.network(
                        AvatarService.generateAvatarUrl(
                          userName,
                          style: avatarStyle,
                        ),
                        placeholderBuilder: (context) {
                          return Container(
                            color: AppTheme.primaryGreen.withOpacity(0.2),
                            child: const Icon(
                              CupertinoIcons.person,
                              size: 60,
                              color: AppTheme.primaryGreen,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: GestureDetector(
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (context) => AvatarSelector(
                            userName: userName,
                            initialStyle: avatarStyle,
                            onStyleSelected: (selectedStyle) async {
                              // Save to both Firestore and preferences
                              await _authService.updateAvatarStyle(
                                userId,
                                selectedStyle,
                              );
                              setState(() {
                                avatarStyle = selectedStyle;
                              });
                            },
                          ),
                        );
                      },
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.primaryGreen,
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.primaryGreen.withOpacity(0.3),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: const Icon(
                          CupertinoIcons.pencil,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                userName,
                style: GoogleFonts.poppins(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.darkText,
                ),
              ),
              const SizedBox(height: 8),
              if (userBio.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    userBio,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: AppTheme.lightText,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                )
              else
                Text(
                  'Add a bio to tell others about yourself',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: AppTheme.lightText.withOpacity(0.6),
                  ),
                ),
              const SizedBox(height: 40),
              // Profile Info Section
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.lightGray,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Column(
                  children: [
                    _buildProfileInfoRow(
                      icon: CupertinoIcons.person,
                      label: 'Name',
                      value: userName,
                    ),
                    const SizedBox(height: 16),
                    _buildProfileInfoRow(
                      icon: CupertinoIcons.text_quote,
                      label: 'Bio',
                      value: userBio.isNotEmpty ? userBio : 'Not set',
                    ),
                    const SizedBox(height: 16),
                    _buildProfileInfoRow(
                      icon: CupertinoIcons.mail,
                      label: 'Email',
                      value: userEmail,
                    ),
                    const SizedBox(height: 16),
                    _buildProfileInfoRow(
                      icon: CupertinoIcons.phone,
                      label: 'Status',
                      value: 'Active',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 40),
              // Buttons
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _showEditProfileDialog,
                  icon: const Icon(CupertinoIcons.pencil),
                  label: Text(
                    'Edit Profile',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _handleLogout,
                  icon: const Icon(CupertinoIcons.arrow_right_square),
                  label: Text(
                    'Logout',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileInfoRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.primaryGreen.withOpacity(0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: AppTheme.primaryGreen, size: 24),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.lightText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.darkText,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Get message preview with caching - fetches from Firestore if needed
  Future<String> _getMessagePreview(
    String conversationId,
    String lastMessagePlaintext,
  ) async {
    // If we have plaintext from conversation metadata, use it and cache it
    if (lastMessagePlaintext.isNotEmpty) {
      _cacheService.cacheConversationPlaintext(
        conversationId,
        lastMessagePlaintext,
      );
      return lastMessagePlaintext;
    }

    // Check cache first
    final cached = _cacheService.getCachedConversationPlaintext(conversationId);
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    // Fetch from messages subcollection as fallback
    final plaintext = await ChatService().getLatestMessagePlaintext(
      conversationId,
    );
    if (plaintext.isNotEmpty) {
      _cacheService.cacheConversationPlaintext(conversationId, plaintext);
      return plaintext;
    }

    return '';
  }

  /// Build loading placeholder for status bar
  Widget _buildStatusLoadingPlaceholder() {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      itemCount: 1,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.lightGray,
                  border: Border.all(color: AppTheme.mediumGray, width: 2.5),
                ),
                child: const Icon(
                  CupertinoIcons.add,
                  color: AppTheme.primaryGreen,
                  size: 32,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Add Status',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.darkText,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Build "My Status" / "Add Status" item
  Widget _buildMyStatusItem(List<UserStatusCollection> allStatuses) {
    // Find current user's statuses
    final myStatusCollection = allStatuses
        .where((s) => s.oderId == userId)
        .toList();
    final hasMyStatus =
        myStatusCollection.isNotEmpty &&
        myStatusCollection.first.statuses.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: GestureDetector(
        onTap: () {
          if (hasMyStatus) {
            // View own statuses
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => StatusViewPage(
                  statuses: myStatusCollection.first.statuses,
                  currentUserId: userId,
                  isOwnStatus: true,
                ),
              ),
            );
          } else {
            // Add new status
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const StatusUploadPage()),
            );
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hasMyStatus
                        ? AppTheme.primaryGreen.withOpacity(0.2)
                        : AppTheme.lightGray,
                    border: Border.all(
                      color: hasMyStatus
                          ? AppTheme.primaryGreen
                          : AppTheme.mediumGray,
                      width: 2.5,
                    ),
                  ),
                  child: hasMyStatus
                      ? ClipOval(
                          child: SvgPicture.network(
                            AvatarService.generateAvatarUrl(
                              userName,
                              style: avatarStyle,
                            ),
                            fit: BoxFit.cover,
                            placeholderBuilder: (context) => Container(
                              color: AppTheme.primaryGreen.withOpacity(0.2),
                            ),
                          ),
                        )
                      : const Icon(
                          CupertinoIcons.add,
                          color: AppTheme.primaryGreen,
                          size: 32,
                        ),
                ),
                // Add button overlay when user has status
                if (hasMyStatus)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: GestureDetector(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const StatusUploadPage(),
                          ),
                        );
                      },
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.primaryGreen,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(
                          CupertinoIcons.add,
                          color: Colors.white,
                          size: 14,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              hasMyStatus ? 'My Status' : 'Add Status',
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.darkText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Build other user's status item
  Widget _buildUserStatusItem(UserStatusCollection userStatus) {
    final hasUnviewed = userStatus.hasUnviewedStatus;

    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: GestureDetector(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => StatusViewPage(
                statuses: userStatus.statuses,
                currentUserId: userId,
                isOwnStatus: false,
              ),
            ),
          );
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 70,
              height: 70,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: hasUnviewed
                    ? const LinearGradient(
                        colors: [AppTheme.primaryGreen, Color(0xFF5FD3BC)],
                      )
                    : null,
                border: hasUnviewed
                    ? null
                    : Border.all(color: AppTheme.mediumGray, width: 2.5),
              ),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                ),
                padding: const EdgeInsets.all(2),
                child: ClipOval(
                  child: SvgPicture.network(
                    AvatarService.generateAvatarUrl(
                      userStatus.userName,
                      style: userStatus.userAvatarStyle,
                    ),
                    fit: BoxFit.cover,
                    placeholderBuilder: (context) => Container(
                      color: AppTheme.primaryGreen.withOpacity(0.2),
                      child: const Icon(
                        CupertinoIcons.person,
                        color: AppTheme.primaryGreen,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 70,
              child: Text(
                userStatus.userName,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: hasUnviewed ? FontWeight.w600 : FontWeight.w500,
                  color: AppTheme.darkText,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
