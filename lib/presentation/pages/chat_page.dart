import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';
import '../widgets/simple_emoji_picker.dart';
import '../../core/theme/app_theme.dart';
import '../../data/services/chat_service.dart';
import '../../data/services/encryption_service.dart';
import '../../data/services/avatar_service.dart';
import '../../data/services/cache_service.dart';
import '../../data/services/message_cache_service.dart';
import '../../domain/models/message.dart';

class ChatPage extends StatefulWidget {
  final String conversationId;
  final String otherUserId;
  final String otherUserName;
  final String otherUserAvatarStyle;
  final String currentUserId;
  final String currentUserName;

  const ChatPage({
    Key? key,
    required this.conversationId,
    required this.otherUserId,
    required this.otherUserName,
    this.otherUserAvatarStyle = 'avataaars',
    required this.currentUserId,
    required this.currentUserName,
  }) : super(key: key);

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ChatService _chatService = ChatService();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final CacheService _cacheService = CacheService();

  List<Message> _messages = [];
  StreamSubscription<List<Message>>? _messagesSubscription;
  StreamSubscription<DocumentSnapshot>? _onlineStatusSubscription;
  bool _isOtherUserOnline = false;
  DateTime? _lastSeen;

  // Reply state
  Message? _replyingToMessage;

  // Highlighted message for scroll-to feature
  String? _highlightedMessageId;

  // Emoji picker state
  bool _showEmojiPicker = false;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadCachedMessages();
    _subscribeToMessages();
    _subscribeToOnlineStatus();
    _markMessagesAsRead();
  }

  Future<void> _loadCachedMessages() async {
    final cached = await MessageCacheService.getCachedMessages(
      widget.conversationId,
    );
    if (mounted && _messages.isEmpty) {
      setState(() {
        _messages = cached;
      });
    }
  }

  void _subscribeToMessages() {
    _messagesSubscription = _chatService
        .getMessages(widget.conversationId)
        .listen((messages) {
          if (mounted) {
            setState(() {
              _messages = messages;
            });
            // Cache in background
            MessageCacheService.cacheMessages(widget.conversationId, messages);
            // Mark incoming messages as read
            _markMessagesAsRead();
          }
        });
  }

  void _subscribeToOnlineStatus() {
    _onlineStatusSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.otherUserId)
        .snapshots()
        .listen((snapshot) {
          if (mounted && snapshot.exists) {
            final data = snapshot.data();
            setState(() {
              final isOnlineField = data?['isOnline'] ?? false;
              DateTime? lastSeenTime;
              if (data?['lastSeen'] != null) {
                lastSeenTime = (data!['lastSeen'] as Timestamp).toDate();
                _lastSeen = lastSeenTime;
              }

              // Consider user online only if isOnline is true AND lastSeen is within 1 minute
              // This handles cases where the app was force-killed and isOnline wasn't updated
              if (isOnlineField && lastSeenTime != null) {
                final timeSinceLastSeen = DateTime.now().difference(
                  lastSeenTime,
                );
                _isOtherUserOnline = timeSinceLastSeen.inMinutes < 1;
              } else {
                _isOtherUserOnline = isOnlineField;
              }
            });
          }
        });
  }

  Future<void> _markMessagesAsRead() async {
    await _chatService.markMessagesAsRead(
      widget.conversationId,
      widget.currentUserId,
    );
  }

  @override
  void dispose() {
    _messagesSubscription?.cancel();
    _onlineStatusSubscription?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Detect if message contains a phone number
  bool _containsPhoneNumber(String text) {
    // Regex pattern to detect various phone number formats
    // Matches: +1234567890, 123-456-7890, (123) 456-7890, 123 456 7890, etc.
    final phoneRegex = RegExp(
      r'(\+?\d{1,4}[-.\s]?)?(\(?\d{1,4}\)?[-.\s]?)?\d{1,4}[-.\s]?\d{1,4}[-.\s]?\d{1,9}',
    );

    // Check if there's a match with at least 7 digits (minimum for a phone number)
    final matches = phoneRegex.allMatches(text);
    for (final match in matches) {
      final matchedText = match.group(0) ?? '';
      final digitsOnly = matchedText.replaceAll(RegExp(r'\D'), '');
      if (digitsOnly.length >= 7) {
        return true;
      }
    }
    return false;
  }

  void _setReplyMessage(Message message) {
    setState(() {
      _replyingToMessage = message;
    });
  }

  void _cancelReply() {
    setState(() {
      _replyingToMessage = null;
    });
  }

  void _scrollToMessage(String? messageId) {
    if (messageId == null) return;

    // Find the index of the message
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;

    // Highlight the message
    setState(() {
      _highlightedMessageId = messageId;
    });

    // Calculate approximate position (since list is reversed)
    // Each message item is roughly 80-100 pixels
    final estimatedItemHeight = 80.0;
    final scrollPosition = index * estimatedItemHeight;

    _scrollController.animateTo(
      scrollPosition,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );

    // Remove highlight after animation
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() {
          _highlightedMessageId = null;
        });
      }
    });
  }

  Future<void> _sendMessage() async {
    if (_messageController.text.trim().isEmpty) return;

    final messageText = _messageController.text.trim();
    final replyMessage = _replyingToMessage;

    _messageController.clear();
    _cancelReply();

    try {
      await _chatService.sendMessage(
        conversationId: widget.conversationId,
        senderId: widget.currentUserId,
        senderName: widget.currentUserName,
        message: messageText,
        replyToMessageId: replyMessage?.id,
        replyToSenderId: replyMessage?.senderId,
        replyToSenderName: replyMessage?.senderName,
        replyToContent: replyMessage?.plaintext.isNotEmpty == true
            ? replyMessage!.plaintext
            : null,
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: _buildAppBar(),
      body: Column(
        children: [
          Expanded(child: _buildMessagesList()),
          _buildMessageInput(),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: AppTheme.white,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(CupertinoIcons.back),
        color: AppTheme.darkText,
        onPressed: () => Navigator.pop(context),
      ),
      title: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.primaryGreen, width: 2),
            ),
            child: ClipOval(
              child: SvgPicture.network(
                AvatarService.generateAvatarUrl(
                  widget.otherUserName,
                  style: widget.otherUserAvatarStyle,
                ),
                placeholderBuilder: (context) {
                  return Container(
                    color: AppTheme.primaryGreen.withOpacity(0.2),
                    child: const Icon(
                      CupertinoIcons.person,
                      color: AppTheme.primaryGreen,
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.otherUserName,
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.darkText,
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _isOtherUserOnline
                          ? AppTheme.primaryGreen
                          : AppTheme.lightText,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _isOtherUserOnline ? 'Online' : _getLastSeenText(),
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: _isOtherUserOnline
                          ? AppTheme.primaryGreen
                          : AppTheme.lightText,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(CupertinoIcons.video_camera_solid),
          color: AppTheme.primaryGreen,
          onPressed: () {},
        ),
        IconButton(
          icon: const Icon(CupertinoIcons.phone_solid),
          color: AppTheme.primaryGreen,
          onPressed: () {},
        ),
      ],
    );
  }

  Widget _buildEncryptionIndicator() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: AppTheme.lightGray,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '🔒 Messages are end-to-end encrypted. No one outside of this chat can read them.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w400,
              color: AppTheme.lightText,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneWarningBanner() {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.85,
        ),
        decoration: BoxDecoration(
          color: Colors.amber.shade100,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.amber.shade400, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.exclamationmark_triangle_fill,
              size: 16,
              color: Colors.amber.shade800,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Be careful sharing personal info. We are not responsible for any scams.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Colors.amber.shade900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessagesList() {
    if (_messages.isEmpty) {
      return Column(children: [_buildEncryptionIndicator(), const Spacer()]);
    }

    // +1 for the encryption indicator at the top (end of reversed list)
    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _messages.length + 1,
      itemBuilder: (context, index) {
        // Last item (top of chat when reversed) shows encryption indicator
        if (index == _messages.length) {
          return _buildEncryptionIndicator();
        }

        final message = _messages[index];
        final isCurrentUser = message.senderId == widget.currentUserId;

        final isHighlighted = _highlightedMessageId == message.id;

        return KeyedSubtree(
          key: ValueKey(message.id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: isHighlighted
                  ? AppTheme.primaryGreen.withOpacity(0.15)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: isHighlighted
                  ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                  : EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: isCurrentUser
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  if (index == _messages.length - 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Center(
                        child: Text(
                          _formatDate(message.timestamp),
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.lightText,
                          ),
                        ),
                      ),
                    ),
                  _buildSwipeableMessage(message, isCurrentUser),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _formatTime(message.timestamp),
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: AppTheme.lightText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSwipeableMessage(Message message, bool isCurrentUser) {
    final displayText = message.plaintext.isNotEmpty
        ? message.plaintext
        : '[Message]';

    // Swipe direction: sent messages swipe left, received messages swipe right
    return Dismissible(
      key: Key('swipe_${message.id}'),
      direction: isCurrentUser
          ? DismissDirection.endToStart
          : DismissDirection.startToEnd,
      confirmDismiss: (direction) async {
        _setReplyMessage(message);
        return false; // Don't actually dismiss, just trigger reply
      },
      background: Container(
        alignment: isCurrentUser ? Alignment.centerRight : Alignment.centerLeft,
        padding: EdgeInsets.only(
          left: isCurrentUser ? 0 : 20,
          right: isCurrentUser ? 20 : 0,
        ),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppTheme.primaryGreen.withOpacity(0.2),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            CupertinoIcons.reply,
            color: AppTheme.primaryGreen,
            size: 20,
          ),
        ),
      ),
      child: GestureDetector(
        onLongPress: isCurrentUser ? () => _showDeleteDialog(message) : null,
        child: Row(
          mainAxisAlignment: isCurrentUser
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment: isCurrentUser
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  // Reply preview if this message is a reply
                  if (message.isReply)
                    _buildReplyPreviewInMessage(message, isCurrentUser),
                  // Message bubble
                  Container(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.7,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isCurrentUser
                          ? AppTheme.primaryGreen
                          : AppTheme.lightGray,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(20),
                        topRight: const Radius.circular(20),
                        bottomLeft: Radius.circular(isCurrentUser ? 20 : 4),
                        bottomRight: Radius.circular(isCurrentUser ? 4 : 20),
                      ),
                    ),
                    child: Text(
                      displayText,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        color: isCurrentUser ? Colors.white : AppTheme.darkText,
                      ),
                    ),
                  ),
                  // Phone number warning banner
                  if (_containsPhoneNumber(displayText))
                    _buildPhoneWarningBanner(),
                ],
              ),
            ),
            if (isCurrentUser) ...[
              const SizedBox(width: 8),
              Icon(
                message.isRead
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.check_mark_circled,
                size: 18,
                color: message.isRead
                    ? AppTheme.primaryGreen
                    : AppTheme.lightText,
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showDeleteDialog(Message message) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(
          'Delete Message',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Are you sure you want to delete this message?',
          style: GoogleFonts.poppins(),
        ),
        actions: [
          CupertinoDialogAction(
            child: Text('Cancel', style: GoogleFonts.poppins()),
            onPressed: () => Navigator.pop(context),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: Text('Delete', style: GoogleFonts.poppins()),
            onPressed: () async {
              Navigator.pop(context);
              try {
                await _chatService.deleteMessage(
                  widget.conversationId,
                  message.id,
                );
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to delete message')),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildReplyPreviewInMessage(Message message, bool isCurrentUser) {
    final isReplyToCurrentUser =
        message.replyToSenderId == widget.currentUserId;
    final replyToName = isReplyToCurrentUser
        ? 'You'
        : message.replyToSenderName ?? 'Unknown';

    return GestureDetector(
      onTap: () => _scrollToMessage(message.replyToMessageId),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.65,
        ),
        decoration: BoxDecoration(
          color: AppTheme.lightGray,
          borderRadius: BorderRadius.circular(12),
          border: Border(
            left: BorderSide(color: AppTheme.primaryGreen, width: 3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              replyToName,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryGreen,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              message.replyToContent ?? '[Message]',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: AppTheme.lightText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplyPreviewBar() {
    if (_replyingToMessage == null) return const SizedBox.shrink();

    final isReplyingToSelf =
        _replyingToMessage!.senderId == widget.currentUserId;
    final senderName = isReplyingToSelf ? 'You' : widget.otherUserName;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.lightGray,
        border: Border(
          left: BorderSide(color: AppTheme.primaryGreen, width: 4),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Replying to $senderName',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryGreen,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _replyingToMessage!.plaintext,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: AppTheme.lightText,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              CupertinoIcons.xmark_circle_fill,
              color: AppTheme.lightText,
              size: 20,
            ),
            onPressed: _cancelReply,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageInput() {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildReplyPreviewBar(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.lightGray,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: IconButton(
                            icon: const Icon(CupertinoIcons.mic_fill),
                            color: AppTheme.lightText,
                            onPressed: () {},
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            focusNode: _focusNode,
                            maxLines: 5,
                            minLines: 1,
                            textCapitalization: TextCapitalization.sentences,
                            onTap: () {
                              if (_showEmojiPicker) {
                                setState(() {
                                  _showEmojiPicker = false;
                                });
                              }
                            },
                            decoration: InputDecoration(
                              hintText: 'Type Here...',
                              hintStyle: GoogleFonts.poppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                color: AppTheme.lightText,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                            ),
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                              color: AppTheme.darkText,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: IconButton(
                            icon: Icon(
                              _showEmojiPicker
                                  ? CupertinoIcons.keyboard
                                  : CupertinoIcons.smiley_fill,
                            ),
                            color: _showEmojiPicker
                                ? AppTheme.primaryGreen
                                : AppTheme.lightText,
                            onPressed: _toggleEmojiPicker,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.primaryGreen,
                  ),
                  child: IconButton(
                    icon: const Icon(
                      CupertinoIcons.arrow_up,
                      color: Colors.white,
                    ),
                    onPressed: _sendMessage,
                  ),
                ),
              ],
            ),
          ),
          // Emoji Picker
          if (_showEmojiPicker)
            SimpleEmojiPicker(
              onEmojiSelected: (emoji) {
                final text = _messageController.text;
                final selection = _messageController.selection;
                final newText = text.replaceRange(
                  selection.start,
                  selection.end,
                  emoji,
                );
                _messageController.text = newText;
                _messageController.selection = TextSelection.collapsed(
                  offset: selection.start + emoji.length,
                );
              },
              onBackspace: () {
                final text = _messageController.text;
                final selection = _messageController.selection;
                if (text.isNotEmpty && selection.start > 0) {
                  // Handle emoji deletion (emojis can be multiple code units)
                  final beforeCursor = text.substring(0, selection.start);
                  final runes = beforeCursor.runes.toList();
                  if (runes.isNotEmpty) {
                    runes.removeLast();
                    final newText =
                        String.fromCharCodes(runes) +
                        text.substring(selection.end);
                    _messageController.text = newText;
                    _messageController.selection = TextSelection.collapsed(
                      offset: String.fromCharCodes(runes).length,
                    );
                  }
                }
              },
            ),
        ],
      ),
    );
  }

  void _toggleEmojiPicker() {
    if (_showEmojiPicker) {
      _focusNode.requestFocus();
    } else {
      _focusNode.unfocus();
    }
    setState(() {
      _showEmojiPicker = !_showEmojiPicker;
    });
  }

  String _formatDate(DateTime dateTime) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final messageDate = DateTime(dateTime.year, dateTime.month, dateTime.day);

    if (messageDate == today) {
      return 'Today, ${_getMonthName(dateTime.month)} ${dateTime.day}';
    } else if (messageDate == today.subtract(const Duration(days: 1))) {
      return 'Yesterday, ${_getMonthName(dateTime.month)} ${dateTime.day}';
    }

    return '${_getMonthName(dateTime.month)} ${dateTime.day}';
  }

  String _formatTime(DateTime dateTime) {
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _getMonthName(int month) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return months[month - 1];
  }

  String _getLastSeenText() {
    if (_lastSeen == null) return 'Inactive';

    final now = DateTime.now();
    final difference = now.difference(_lastSeen!);

    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      return 'Last seen ${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return 'Last seen ${difference.inHours}h ago';
    } else if (difference.inDays == 1) {
      return 'Last seen yesterday';
    } else if (difference.inDays < 7) {
      return 'Last seen ${difference.inDays}d ago';
    } else {
      return 'Inactive';
    }
  }

  /// Decrypt message and cache it - with fallback to plaintext
}
