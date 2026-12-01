import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/status.dart';
import '../../data/services/status_service.dart';
import '../../data/services/avatar_service.dart';
import '../../data/services/cache_service.dart';

class StatusViewPage extends StatefulWidget {
  final List<Status> statuses;
  final String currentUserId;
  final bool isOwnStatus;
  final int initialIndex;

  const StatusViewPage({
    Key? key,
    required this.statuses,
    required this.currentUserId,
    this.isOwnStatus = false,
    this.initialIndex = 0,
  }) : super(key: key);

  @override
  State<StatusViewPage> createState() => _StatusViewPageState();
}

class _StatusViewPageState extends State<StatusViewPage>
    with SingleTickerProviderStateMixin {
  final _statusService = StatusService();
  final _cacheService = CacheService();

  late PageController _pageController;
  late AnimationController _progressController;
  int _currentIndex = 0;
  bool _isPaused = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );

    _progressController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _nextStatus();
      }
    });

    _startProgress();
    _markCurrentAsViewed();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  void _startProgress() {
    _progressController.forward(from: 0);
  }

  void _pauseProgress() {
    _progressController.stop();
    setState(() {
      _isPaused = true;
    });
  }

  void _resumeProgress() {
    _progressController.forward();
    setState(() {
      _isPaused = false;
    });
  }

  void _nextStatus() {
    if (_currentIndex < widget.statuses.length - 1) {
      setState(() {
        _currentIndex++;
      });
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
      _markCurrentAsViewed();
      _startProgress();
    } else {
      Navigator.pop(context);
    }
  }

  void _previousStatus() {
    if (_currentIndex > 0) {
      setState(() {
        _currentIndex--;
      });
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
      _startProgress();
    }
  }

  void _markCurrentAsViewed() {
    if (!widget.isOwnStatus) {
      final currentStatus = widget.statuses[_currentIndex];
      if (!currentStatus.viewedBy.contains(widget.currentUserId)) {
        _statusService.markStatusAsViewed(
          currentStatus.id,
          widget.currentUserId,
        );
      }
    }
  }

  void _showDeleteDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Delete Status',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Are you sure you want to delete this status?',
          style: GoogleFonts.poppins(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: GoogleFonts.poppins(color: AppTheme.lightText),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await _deleteCurrentStatus();
            },
            child: Text(
              'Delete',
              style: GoogleFonts.poppins(color: Colors.red),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteCurrentStatus() async {
    try {
      final currentStatus = widget.statuses[_currentIndex];
      await _statusService.deleteStatus(currentStatus.id);

      if (widget.statuses.length == 1) {
        // Last status, go back
        Navigator.pop(context);
      } else if (_currentIndex == widget.statuses.length - 1) {
        // Last in list, go to previous
        setState(() {
          widget.statuses.removeAt(_currentIndex);
          _currentIndex--;
        });
        _pageController.previousPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
        _startProgress();
      } else {
        // Remove current and show next
        setState(() {
          widget.statuses.removeAt(_currentIndex);
        });
        _startProgress();
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Status deleted'),
          backgroundColor: AppTheme.primaryGreen,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete status: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showViewers() async {
    final currentStatus = widget.statuses[_currentIndex];
    _pauseProgress();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.5,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.mediumGray,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(CupertinoIcons.eye, color: AppTheme.primaryGreen),
                  const SizedBox(width: 8),
                  Text(
                    'Viewed by ${currentStatus.viewedBy.length}',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.darkText,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: currentStatus.viewedBy.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            CupertinoIcons.eye_slash,
                            size: 48,
                            color: AppTheme.mediumGray,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No views yet',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              color: AppTheme.lightText,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: currentStatus.viewedBy.length,
                      itemBuilder: (context, index) {
                        final viewerId = currentStatus.viewedBy[index];
                        return FutureBuilder<Map<String, dynamic>>(
                          future: _cacheService.getUserData(viewerId),
                          builder: (context, snapshot) {
                            final viewerName = snapshot.data?['name'] ?? 'User';
                            final viewerAvatar =
                                snapshot.data?['avatarStyle'] ?? 'avataaars';

                            return ListTile(
                              leading: Container(
                                width: 45,
                                height: 45,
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
                                      viewerName,
                                      style: viewerAvatar,
                                    ),
                                    placeholderBuilder: (context) => Container(
                                      color: AppTheme.primaryGreen.withOpacity(
                                        0.2,
                                      ),
                                      child: const Icon(
                                        CupertinoIcons.person,
                                        color: AppTheme.primaryGreen,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              title: Text(
                                viewerName,
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.darkText,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ).then((_) => _resumeProgress());
  }

  @override
  Widget build(BuildContext context) {
    final currentStatus = widget.statuses[_currentIndex];

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTapDown: (_) => _pauseProgress(),
        onTapUp: (details) {
          _resumeProgress();
          final screenWidth = MediaQuery.of(context).size.width;
          if (details.globalPosition.dx < screenWidth / 2) {
            _previousStatus();
          } else {
            _nextStatus();
          }
        },
        onLongPressStart: (_) => _pauseProgress(),
        onLongPressEnd: (_) => _resumeProgress(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Status Image
            PageView.builder(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: widget.statuses.length,
              itemBuilder: (context, index) {
                final status = widget.statuses[index];
                return _buildStatusImage(status);
              },
            ),

            // Progress Bars
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 8,
              right: 8,
              child: Row(
                children: List.generate(widget.statuses.length, (index) {
                  return Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      height: 3,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: index < _currentIndex
                            ? Container(color: Colors.white)
                            : index == _currentIndex
                            ? AnimatedBuilder(
                                animation: _progressController,
                                builder: (context, child) {
                                  return LinearProgressIndicator(
                                    value: _progressController.value,
                                    backgroundColor: Colors.white.withOpacity(
                                      0.3,
                                    ),
                                    valueColor: const AlwaysStoppedAnimation(
                                      Colors.white,
                                    ),
                                  );
                                },
                              )
                            : Container(color: Colors.white.withOpacity(0.3)),
                      ),
                    ),
                  );
                }),
              ),
            ),

            // Header
            Positioned(
              top: MediaQuery.of(context).padding.top + 20,
              left: 16,
              right: 16,
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: ClipOval(
                      child: SvgPicture.network(
                        AvatarService.generateAvatarUrl(
                          currentStatus.userName,
                          style: currentStatus.userAvatarStyle,
                        ),
                        placeholderBuilder: (context) => Container(
                          color: Colors.white.withOpacity(0.3),
                          child: const Icon(
                            CupertinoIcons.person,
                            color: Colors.white,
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
                          widget.isOwnStatus
                              ? 'My Status'
                              : currentStatus.userName,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          currentStatus.timeAgo,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: Colors.white.withOpacity(0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(CupertinoIcons.xmark, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                  if (widget.isOwnStatus)
                    IconButton(
                      icon: const Icon(
                        CupertinoIcons.trash,
                        color: Colors.white,
                      ),
                      onPressed: _showDeleteDialog,
                    ),
                ],
              ),
            ),

            // Caption (if exists)
            if (currentStatus.caption != null &&
                currentStatus.caption!.isNotEmpty)
              Positioned(
                bottom: widget.isOwnStatus ? 100 : 40,
                left: 16,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    currentStatus.caption!,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),

            // Views button (for own status)
            if (widget.isOwnStatus)
              Positioned(
                bottom: 40,
                left: 0,
                right: 0,
                child: GestureDetector(
                  onTap: _showViewers,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        const Icon(
                          CupertinoIcons.chevron_up,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              CupertinoIcons.eye,
                              color: Colors.white,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${currentStatus.viewedBy.length} views',
                              style: GoogleFonts.poppins(
                                fontSize: 14,
                                color: Colors.white,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusImage(Status status) {
    // Check if it's a base64 image
    if (status.imageUrl.startsWith('data:image')) {
      final base64Data = status.imageUrl.split(',').last;
      return Image.memory(
        base64Decode(base64Data),
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) {
          return const Center(
            child: Icon(CupertinoIcons.photo, color: Colors.white54, size: 64),
          );
        },
      );
    }

    // Network image
    return Image.network(
      status.imageUrl,
      fit: BoxFit.contain,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return Center(
          child: CircularProgressIndicator(
            value: loadingProgress.expectedTotalBytes != null
                ? loadingProgress.cumulativeBytesLoaded /
                      loadingProgress.expectedTotalBytes!
                : null,
            color: AppTheme.primaryGreen,
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        return const Center(
          child: Icon(CupertinoIcons.photo, color: Colors.white54, size: 64),
        );
      },
    );
  }
}
