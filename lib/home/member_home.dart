import 'package:flutter/material.dart';

import '../models/dynamic_theme.dart';
import '../models/theme_manager.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _keyboardChannel = MethodChannel('app/keyboard');

Future<void> _forceShowKeyboard() async {
  try {
    await _keyboardChannel.invokeMethod('showKeyboard');
  } catch (_) {}
}

Future<void> _forceHideKeyboard() async {
  try {
    await _keyboardChannel.invokeMethod('hideKeyboard');
  } catch (_) {}
}

class MemberHome extends StatelessWidget {
  const MemberHome({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser!;

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(),
      builder: (context, userSnap) {
        if (!userSnap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final userData = userSnap.data!.data() as Map<String, dynamic>?;
        final username = userData?['name'] ?? user.email!.split('@').first;

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('daily_messages')
              .orderBy('createdAt', descending: true)
              .limit(1)
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.data!.docs.isEmpty) {
              return const Center(child: Text('No message today'));
            }
            final doc = snapshot.data!.docs.first;
            final data = doc.data() as Map<String, dynamic>;
            final reactions = data['reactions'] != null
                ? Map<String, dynamic>.from(data['reactions'] as Map)
                : <String, dynamic>{};

            return _ChatScreen(
              user: user,
              username: username,
              messageId: doc.id,
              message: data['text'] ?? '',
              imageUrl: data['imageUrl'] as String?,
              reactions: reactions,
            );
          },
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// CHAT SCREEN
// ═══════════════════════════════════════════════════════════════
class _ChatScreen extends StatefulWidget {
  final User user;
  final String username;
  final String messageId;
  final String message;
  final String? imageUrl;
  final Map<String, dynamic> reactions;

  const _ChatScreen({
    required this.user,
    required this.username,
    required this.messageId,
    required this.message,
    required this.imageUrl,
    required this.reactions,
  });

  @override
  State<_ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<_ChatScreen> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();

  double _keyboardHeight = 336.0;
  bool _showEmoji = false;
  bool _atBottom = true; // tracks whether user is scrolled to bottom

  void _onThemeChanged() => setState(() {});

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ThemeManager().addListener(_onThemeChanged);
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      final nearBottom = pos.maxScrollExtent - pos.pixels < 80;
      if (nearBottom != _atBottom) setState(() => _atBottom = nearBottom);
    });
  }

  @override
  void dispose() {
    ThemeManager().removeListener(_onThemeChanged);
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final inset = MediaQuery.of(context).viewInsets.bottom;
      if (inset > 100) {
        setState(() {
          _keyboardHeight = inset;
          if (_showEmoji) _showEmoji = false;
        });
      }
    });
  }

  Future<void> _openKeyboard() async {
    _focusNode.requestFocus();
    await _forceShowKeyboard();
  }

  Future<void> _toggleEmoji() async {
    if (_showEmoji) {
      setState(() => _showEmoji = false);
      _focusNode.requestFocus();
      Future.delayed(const Duration(milliseconds: 50), () {
        if (mounted) {
          _forceShowKeyboard();
        }
      });
    } else {
      final inset = MediaQuery.of(context).viewInsets.bottom;
      if (inset > 100) _keyboardHeight = inset;
      FocusScope.of(context).unfocus();
      setState(() {
        _showEmoji = true;
      });
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    if (_showEmoji) setState(() => _showEmoji = false);
    await _openKeyboard();

    await FirebaseFirestore.instance
        .collection('daily_messages')
        .doc(widget.messageId)
        .collection('comments')
        .add({
          'text': text,
          'userId': widget.user.uid,
          'username': widget.username,
          'createdAt': FieldValue.serverTimestamp(),
        });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ── Reaction picker ─────────────────────────────────────────
  void _showReactionPicker() {
    final myReaction = widget.reactions[widget.user.uid] as String?;
    const emojis = ['✨', '❤️', '🙌', '🙇‍♂️', '🔥', '🙏'];
    final cs = Theme.of(context).colorScheme;

    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SafeArea(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: const Color(0x66000000), blurRadius: 20),
            ],
          ),
          padding: EdgeInsets.only(
            left: 8,
            right: 8,
            top: 14,
            bottom: MediaQuery.of(context).padding.bottom + 14,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: emojis.map((emoji) {
              final isSelected = myReaction == emoji;
              return GestureDetector(
                onTap: () async {
                  Navigator.pop(context);
                  if (isSelected) {
                    await FirebaseFirestore.instance
                        .collection('daily_messages')
                        .doc(widget.messageId)
                        .update({
                          'reactions.${widget.user.uid}': FieldValue.delete(),
                        });
                  } else {
                    await FirebaseFirestore.instance
                        .collection('daily_messages')
                        .doc(widget.messageId)
                        .update({'reactions.${widget.user.uid}': emoji});
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? cs.primary.withOpacity(0.20)
                        : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    emoji,
                    style: TextStyle(fontSize: isSelected ? 34 : 28),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  // ── Who reacted sheet ───────────────────────────────────────
  void _showWhoReacted(Map<String, dynamic> reactions) {
    final Map<String, List<String>> byEmoji = {};
    reactions.forEach((uid, emoji) {
      byEmoji[emoji as String] = [...(byEmoji[emoji] ?? []), uid];
    });
    final tabs = ['All', ...byEmoji.keys];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _WhoReactedSheet(
        reactions: reactions,
        byEmoji: byEmoji,
        tabs: tabs,
        currentUserId: widget.user.uid,
        messageId: widget.messageId,
      ),
    );
  }

  // ── Fullscreen image ────────────────────────────────────────
  void _openFullscreen(String url) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _FullscreenImage(url: url)),
    );
  }

  void _confirmDelete(String commentId) {
    final cs = Theme.of(context).colorScheme;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: cs.surface,
        title: Text("Delete Comment", style: TextStyle(color: cs.onSurface)),
        content: Text(
          "Are you sure?",
          style: TextStyle(color: ThemeManager().colors.mutedText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              "Cancel",
              style: TextStyle(color: ThemeManager().colors.mutedText),
            ),
          ),
          TextButton(
            onPressed: () async {
              await FirebaseFirestore.instance
                  .collection('daily_messages')
                  .doc(widget.messageId)
                  .collection('comments')
                  .doc(commentId)
                  .delete();
              Navigator.pop(context);
            },
            child: Text(
              "Delete",
              style: TextStyle(color: ThemeManager().colors.danger),
            ),
          ),
        ],
      ),
    );
  }

  Color _readableOn(Color color) {
    return ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final liveInset = MediaQuery.of(context).viewInsets.bottom;
    if (liveInset > 100) _keyboardHeight = liveInset;

    final counts = <String, int>{};
    for (var e in widget.reactions.values) {
      counts[e as String] = (counts[e] ?? 0) + 1;
    }
    final hasImage = widget.imageUrl != null && widget.imageUrl!.isNotEmpty;
    final hasText = widget.message.isNotEmpty;

    return Stack(
      children: [
        Column(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () async {
                  primaryFocus?.unfocus();
                  await _forceHideKeyboard();
                  if (_showEmoji) setState(() => _showEmoji = false);
                },
                child: ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'Daily Message',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: ThemeManager().colors.text,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // ── Image ─────────────────────────────────────────
                    if (hasImage) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: GestureDetector(
                          onTap: () => _openFullscreen(widget.imageUrl!),
                          onLongPress: _showReactionPicker,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.network(
                                  widget.imageUrl!,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                  loadingBuilder: (context, child, progress) {
                                    if (progress == null) return child;
                                    return Container(
                                      height: 220,
                                      decoration: BoxDecoration(
                                        color: cs.surface,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: CircularProgressIndicator(
                                          color: cs.primary,
                                          value:
                                              progress.expectedTotalBytes !=
                                                  null
                                              ? progress.cumulativeBytesLoaded /
                                                    progress.expectedTotalBytes!
                                              : null,
                                        ),
                                      ),
                                    );
                                  },
                                  errorBuilder: (_, _, _) => Container(
                                    height: 160,
                                    decoration: BoxDecoration(
                                      color: cs.surface,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        Icons.broken_image_outlined,
                                        size: 40,
                                        color: ThemeManager().colors.mutedText,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Fullscreen hint
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0x8A000000),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Icon(
                                    Icons.fullscreen,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                              ),

                              // Reaction pill on image
                              if (counts.isNotEmpty)
                                Positioned(
                                  bottom: -14,
                                  left: 12,
                                  child: GestureDetector(
                                    onTap: () =>
                                        _showWhoReacted(widget.reactions),
                                    child: _ReactionPill(
                                      counts: counts,
                                      total: widget.reactions.length,
                                      myReaction:
                                          widget.reactions[widget.user.uid]
                                              as String?,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: counts.isNotEmpty ? 24 : 12),
                    ],

                    // ── Text card ──────────────────────────────────────
                    if (hasText)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: _MessageCard(
                          message: widget.message,
                          reactions: widget.reactions,
                          currentUserId: widget.user.uid,
                          showPill: !hasImage,
                          onLongPress: _showReactionPicker,
                          onReactionBarTap: () =>
                              _showWhoReacted(widget.reactions),
                        ),
                      ),

                    const SizedBox(height: 20),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Divider(color: ThemeManager().colors.divider),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'Comments',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: ThemeManager().colors.text,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // ── Comments (WhatsApp-style bubbles) ──────────────
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('daily_messages')
                          .doc(widget.messageId)
                          .collection('comments')
                          .orderBy('createdAt')
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) return const SizedBox();

                        final docs = snapshot.data!.docs;

                        if (docs.isEmpty) {
                          return Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: Text(
                                'No comments yet. Be the first!',
                                style: TextStyle(
                                  color: ThemeManager().colors.mutedText,
                                ),
                              ),
                            ),
                          );
                        }

                        final cs = Theme.of(context).colorScheme;
                        // ✅ FIX: re-read inside StreamBuilder so it's always fresh
                        final commentBubble = Theme.of(
                          context,
                        ).appColors.commentBubble;
                        final otherCommentBubble = Theme.of(
                          context,
                        ).appColors.otherCommentBubble;
                        final onCommentBubble = _readableOn(commentBubble);
                        final onOtherCommentBubble = _readableOn(
                          otherCommentBubble,
                        );

                        return Column(
                          children: docs.map((doc) {
                            final c = doc.data() as Map<String, dynamic>;
                            final isMe = c['userId'] == widget.user.uid;
                            final time = (c['createdAt'] as Timestamp?)
                                ?.toDate();
                            final timeStr = time != null
                                ? '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}'
                                : '';

                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 2,
                                horizontal: 4,
                              ),
                              child: Row(
                                mainAxisAlignment: isMe
                                    ? MainAxisAlignment.end
                                    : MainAxisAlignment.start,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  // Avatar — only for others
                                  if (!isMe) ...[
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor: cs.secondary,
                                      child: Text(
                                        (c['username'] ?? 'U')[0].toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cs.onSecondary,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],

                                  // Bubble
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth:
                                          MediaQuery.of(context).size.width *
                                          0.72,
                                    ),
                                    child: GestureDetector(
                                      onLongPress: isMe
                                          ? () => _confirmDelete(doc.id)
                                          : null,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          // ✅ FIX: theme-aware colours for both sides
                                          color: isMe
                                              ? commentBubble
                                              : otherCommentBubble,
                                          borderRadius: BorderRadius.only(
                                            topLeft: const Radius.circular(16),
                                            topRight: const Radius.circular(16),
                                            bottomLeft: Radius.circular(
                                              isMe ? 16 : 4,
                                            ),
                                            bottomRight: Radius.circular(
                                              isMe ? 4 : 16,
                                            ),
                                          ),
                                          border: null,
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0x40000000),
                                              blurRadius: 4,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            // Sender name — only for others
                                            if (!isMe)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 3,
                                                ),
                                                child: Text(
                                                  c['username'] ?? 'User',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: onOtherCommentBubble
                                                        .withValues(
                                                          alpha: 0.72,
                                                        ),
                                                  ),
                                                ),
                                              ),

                                            // Message + timestamp
                                            Wrap(
                                              alignment: WrapAlignment.end,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.end,
                                              children: [
                                                Text(
                                                  c['text'] ?? '',
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    color: isMe
                                                        ? onCommentBubble
                                                        : onOtherCommentBubble,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  timeStr,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: isMe
                                                        ? onCommentBubble
                                                              .withValues(
                                                                alpha: 0.55,
                                                              )
                                                        : onOtherCommentBubble
                                                              .withValues(
                                                                alpha: 0.55,
                                                              ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),

                                  if (isMe) const SizedBox(width: 6),
                                ],
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

            // ── Input bar ────────────────────────────────────────────
            SafeArea(
              top: false,
              bottom: !_showEmoji,
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surface,
                  border: Border(
                    top: BorderSide(
                      color: cs.primary.withOpacity(0.18),
                      width: 0.8,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0x40000000),
                      blurRadius: 4,
                      offset: const Offset(0, -1),
                    ),
                  ],
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        _showEmoji
                            ? Icons.keyboard_alt_outlined
                            : Icons.emoji_emotions_outlined,
                        color: cs.primary,
                      ),
                      onPressed: _toggleEmoji,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        style: TextStyle(color: cs.onSurface),
                        decoration: InputDecoration(
                          hintText: 'Message',
                          hintStyle: TextStyle(
                            color: ThemeManager().colors.mutedText,
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 8,
                          ),
                        ),
                        onTap: () {
                          if (_showEmoji) setState(() => _showEmoji = false);
                        },
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.send, color: cs.primary),
                      onPressed: _send,
                    ),
                  ],
                ),
              ),
            ),

            if (_showEmoji)
              SizedBox(
                height: _keyboardHeight.clamp(250.0, 320.0),
                child: SafeArea(
                  top: false,
                  bottom: true,
                  child: _EmojiPanel(controller: _controller),
                ),
              )
            else
              SizedBox(height: liveInset),
          ],
        ), // end Column
        // ── Scroll-to-bottom FAB ────────────────────────────────
        if (!_atBottom)
          Positioned(
            bottom: (_showEmoji ? _keyboardHeight : liveInset) + 72,
            right: 14,
            child: AnimatedOpacity(
              opacity: _atBottom ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: GestureDetector(
                onTap: () {
                  _scrollController.animateTo(
                    _scrollController.position.maxScrollExtent,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                  );
                },
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: cs.primary,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0x66000000),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
      ], // end Stack children
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// MESSAGE CARD
// ═══════════════════════════════════════════════════════════════
class _MessageCard extends StatelessWidget {
  final String message;
  final Map<String, dynamic> reactions;
  final String currentUserId;
  final bool showPill;
  final VoidCallback onLongPress;
  final VoidCallback onReactionBarTap;

  const _MessageCard({
    required this.message,
    required this.reactions,
    required this.currentUserId,
    required this.showPill,
    required this.onLongPress,
    required this.onReactionBarTap,
  });

  Map<String, int> get _counts {
    final map = <String, int>{};
    for (var e in reactions.values) {
      map[e as String] = (map[e] ?? 0) + 1;
    }
    return map;
  }

  String? get _myReaction => reactions[currentUserId] as String?;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final counts = _counts;
    final myReaction = _myReaction;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onLongPress: onLongPress,
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                showPill && counts.isNotEmpty ? 28 : 16,
              ),
              child: Text(message, style: TextStyle(color: cs.onSurface)),
            ),
          ),
        ),

        if (showPill && counts.isNotEmpty)
          Positioned(
            bottom: -14,
            left: 12,
            child: GestureDetector(
              onTap: onReactionBarTap,
              child: _ReactionPill(
                counts: counts,
                total: reactions.length,
                myReaction: myReaction,
              ),
            ),
          ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// REACTION PILL
// ═══════════════════════════════════════════════════════════════
class _ReactionPill extends StatelessWidget {
  final Map<String, int> counts;
  final int total;
  final String? myReaction;

  const _ReactionPill({
    required this.counts,
    required this.total,
    required this.myReaction,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.primary.withOpacity(0.30), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0x40000000),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...counts.entries.map(
            (e) => Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Text(e.key, style: const TextStyle(fontSize: 15)),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$total',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: myReaction != null
                  ? cs.primary
                  : ThemeManager().colors.mutedText,
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// WHO REACTED SHEET
// ═══════════════════════════════════════════════════════════════
class _WhoReactedSheet extends StatefulWidget {
  final Map<String, dynamic> reactions;
  final Map<String, List<String>> byEmoji;
  final List<String> tabs;
  final String currentUserId;
  final String messageId;

  const _WhoReactedSheet({
    required this.reactions,
    required this.byEmoji,
    required this.tabs,
    required this.currentUserId,
    required this.messageId,
  });

  @override
  State<_WhoReactedSheet> createState() => _WhoReactedSheetState();
}

class _WhoReactedSheetState extends State<_WhoReactedSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final Map<String, String> _nameCache = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: widget.tabs.length, vsync: this);
    _prefetchNames();
  }

  Future<void> _prefetchNames() async {
    for (final uid in widget.reactions.keys) {
      if (_nameCache.containsKey(uid)) continue;
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .get();
        _nameCache[uid] = (doc.data()?['name'] as String?) ?? uid;
      } catch (_) {
        _nameCache[uid] = uid;
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  List<String> _uidsForTab(String tab) {
    if (tab == 'All') return widget.reactions.keys.toList();
    return widget.byEmoji[tab] ?? [];
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: MediaQuery.of(context).size.height * 0.5,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 4),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: ThemeManager().colors.mutedText,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          TabBar(
            controller: _tabController,
            isScrollable: true,
            indicatorColor: cs.primary,
            labelColor: cs.primary,
            unselectedLabelColor: ThemeManager().colors.mutedText,
            tabs: widget.tabs.map((tab) {
              if (tab == 'All') {
                return Tab(
                  child: Text(
                    'All  ${widget.reactions.length}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                );
              }
              final count = widget.byEmoji[tab]?.length ?? 0;
              return Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tab, style: const TextStyle(fontSize: 18)),
                    const SizedBox(width: 4),
                    Text(
                      '$count',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          Divider(height: 1, color: ThemeManager().colors.divider),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: widget.tabs.map((tab) {
                final uids = _uidsForTab(tab);
                return ListView.builder(
                  itemCount: uids.length,
                  itemBuilder: (context, index) {
                    final uid = uids[index];
                    final emoji = widget.reactions[uid] as String;
                    final isMe = uid == widget.currentUserId;
                    final name = isMe ? 'You' : (_nameCache[uid] ?? '...');

                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: cs.secondary,
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: TextStyle(
                            color: cs.onSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      title: Text(
                        name,
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: cs.onSurface,
                        ),
                      ),
                      trailing: Text(
                        emoji,
                        style: const TextStyle(fontSize: 22),
                      ),
                      subtitle: isMe
                          ? Text(
                              'Tap to remove',
                              style: TextStyle(
                                fontSize: 12,
                                color: ThemeManager().colors.mutedText,
                              ),
                            )
                          : null,
                      onTap: isMe
                          ? () async {
                              Navigator.pop(context);
                              await FirebaseFirestore.instance
                                  .collection('daily_messages')
                                  .doc(widget.messageId)
                                  .update({
                                    'reactions.$uid': FieldValue.delete(),
                                  });
                            }
                          : null,
                    );
                  },
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// EMOJI PANEL
// ═══════════════════════════════════════════════════════════════
class _EmojiPanel extends StatelessWidget {
  final TextEditingController controller;
  const _EmojiPanel({required this.controller});

  static const _emojis = [
    '😀',
    '😁',
    '😂',
    '🤣',
    '😊',
    '😍',
    '😘',
    '😎',
    '😭',
    '😡',
    '🥹',
    '🥲',
    '😤',
    '🤔',
    '🤩',
    '😏',
    '👍',
    '🙏',
    '❤️',
    '🔥',
    '👏',
    '🎉',
    '✨',
    '💯',
    '😅',
    '🫡',
    '🥳',
    '😇',
    '🤗',
    '😬',
    '🫠',
    '🙄',
    '🙌',
    '💪',
    '🤝',
    '👀',
    '🫶',
    '💀',
    '🤯',
    '🫣',
  ];

  void _insert(String emoji) {
    final val = controller.value;
    final pos = val.selection.baseOffset;
    final safePos = pos < 0 ? val.text.length : pos;
    final newText =
        val.text.substring(0, safePos) + emoji + val.text.substring(safePos);
    controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: safePos + emoji.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surface,
      child: GridView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 8,
          childAspectRatio: 1,
        ),
        itemCount: _emojis.length,
        itemBuilder: (_, i) => InkWell(
          onTap: () => _insert(_emojis[i]),
          child: Center(
            child: Text(_emojis[i], style: const TextStyle(fontSize: 26)),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// FULLSCREEN IMAGE
// ═══════════════════════════════════════════════════════════════
class _FullscreenImage extends StatelessWidget {
  final String url;
  const _FullscreenImage({required this.url});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(iconTheme: IconThemeData(color: cs.primary)),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 5.0,
          child: Image.network(
            url,
            fit: BoxFit.contain,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return Center(
                child: CircularProgressIndicator(
                  color: cs.primary,
                  value: progress.expectedTotalBytes != null
                      ? progress.cumulativeBytesLoaded /
                            progress.expectedTotalBytes!
                      : null,
                ),
              );
            },
            errorBuilder: (_, _, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 60,
                    color: ThemeManager().colors.mutedText,
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Failed to load image',
                    style: TextStyle(color: ThemeManager().colors.mutedText),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
