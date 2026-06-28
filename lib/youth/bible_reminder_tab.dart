import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _bibleKeyboardChannel = MethodChannel('app/keyboard');

Future<void> _bibleForceShowKeyboard() async {
  try {
    await _bibleKeyboardChannel.invokeMethod('showKeyboard');
  } catch (_) {}
}

Future<void> _bibleForceHideKeyboard() async {
  try {
    await _bibleKeyboardChannel.invokeMethod('hideKeyboard');
  } catch (_) {}
}

class BibleReminderTab extends StatelessWidget {
  const BibleReminderTab({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Center(
        child: Text('Not logged in', style: TextStyle(color: AppColors.text)),
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(),
      builder: (context, userSnap) {
        if (!userSnap.hasData) {
          return Center(
            child: CircularProgressIndicator(
              color: Theme.of(context).colorScheme.primary,
            ),
          );
        }
        final userData = userSnap.data!.data() as Map<String, dynamic>?;
        final username = userData?['name'] ?? user.email!.split('@').first;

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('youth_words')
              .orderBy('createdAt', descending: true)
              .limit(1)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Center(
                child: CircularProgressIndicator(
                  color: Theme.of(context).colorScheme.primary,
                ),
              );
            }
            if (snapshot.hasError) {
              return Center(
                child: Text(
                  'Failed to load: ${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.mutedText),
                ),
              );
            }
            final docs = snapshot.data?.docs ?? [];
            if (docs.isEmpty) {
              return const Center(
                child: Text(
                  'No Bible word has been added yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.mutedText),
                ),
              );
            }

            final doc = docs.first;
            final data = doc.data();
            final text = (data['text'] as String?)?.trim() ?? '';
            final imageUrl = data['imageUrl'] as String?;
            final reactions = data['reactions'] != null
                ? Map<String, dynamic>.from(data['reactions'] as Map)
                : <String, dynamic>{};

            return _BibleChatScreen(
              user: user,
              username: username,
              wordId: doc.id,
              text: text,
              imageUrl: imageUrl,
              reactions: reactions,
            );
          },
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// BIBLE CHAT SCREEN
// ═══════════════════════════════════════════════════════════════
class _BibleChatScreen extends StatefulWidget {
  final User user;
  final String username;
  final String wordId;
  final String text;
  final String? imageUrl;
  final Map<String, dynamic> reactions;

  const _BibleChatScreen({
    required this.user,
    required this.username,
    required this.wordId,
    required this.text,
    required this.imageUrl,
    required this.reactions,
  });

  @override
  State<_BibleChatScreen> createState() => _BibleChatScreenState();
}

class _BibleChatScreenState extends State<_BibleChatScreen>
    with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();

  double _keyboardHeight = 336.0;
  bool _showEmoji = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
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
    await Future.delayed(const Duration(milliseconds: 16));
    await _bibleForceShowKeyboard();
  }

  Future<void> _toggleEmoji() async {
    if (_showEmoji) {
      setState(() => _showEmoji = false);
      await _openKeyboard();
    } else {
      final inset = MediaQuery.of(context).viewInsets.bottom;
      if (inset > 100) _keyboardHeight = inset;
      await _bibleForceHideKeyboard();
      primaryFocus?.unfocus();
      await Future.delayed(const Duration(milliseconds: 50));
      if (mounted) setState(() => _showEmoji = true);
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    if (_showEmoji) setState(() => _showEmoji = false);
    await _openKeyboard();

    await FirebaseFirestore.instance
        .collection('youth_words')
        .doc(widget.wordId)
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

  // ── Reaction picker ──────────────────────────────────────────
  void _showReactionPicker() {
    final myReaction = widget.reactions[widget.user.uid] as String?;
    const emojis = ['✨', '❤️', '🙌', '🙇‍♂️', '🔥', '🙏'];
    final cs = Theme.of(context).colorScheme;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      builder: (_) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: cs.primary.withOpacity(0.25)),
          boxShadow: [BoxShadow(color: AppColors.shadowStrong, blurRadius: 20)],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: emojis.map((emoji) {
            final isSelected = myReaction == emoji;
            return GestureDetector(
              onTap: () async {
                Navigator.pop(context);
                if (isSelected) {
                  await FirebaseFirestore.instance
                      .collection('youth_words')
                      .doc(widget.wordId)
                      .update({
                        'reactions.${widget.user.uid}': FieldValue.delete(),
                      });
                } else {
                  await FirebaseFirestore.instance
                      .collection('youth_words')
                      .doc(widget.wordId)
                      .update({'reactions.${widget.user.uid}': emoji});
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isSelected
                      ? cs.primary.withOpacity(0.20)
                      : AppColors.transparent,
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
    );
  }

  // ── Who reacted sheet ────────────────────────────────────────
  void _showWhoReacted(Map<String, dynamic> reactions) {
    final Map<String, List<String>> byEmoji = {};
    reactions.forEach((uid, emoji) {
      byEmoji[emoji as String] = [...(byEmoji[emoji] ?? []), uid];
    });
    final tabs = ['All', ...byEmoji.keys];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (_) => _BibleWhoReactedSheet(
        reactions: reactions,
        byEmoji: byEmoji,
        tabs: tabs,
        currentUserId: widget.user.uid,
        wordId: widget.wordId,
      ),
    );
  }

  // ── Fullscreen image ─────────────────────────────────────────
  void _openFullscreen(String url) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _BibleFullscreenImage(url: url)),
    );
  }

  void _confirmDelete(String commentId) {
    final cs = Theme.of(context).colorScheme;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: cs.surface,
        title: Text('Delete Comment', style: TextStyle(color: cs.onSurface)),
        content: const Text(
          'Are you sure?',
          style: TextStyle(color: AppColors.mutedText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.mutedText),
            ),
          ),
          TextButton(
            onPressed: () async {
              await FirebaseFirestore.instance
                  .collection('youth_words')
                  .doc(widget.wordId)
                  .collection('comments')
                  .doc(commentId)
                  .delete();
              Navigator.pop(context);
            },
            child: const Text(
              'Delete',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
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
    final hasText = widget.text.isNotEmpty;

    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () async {
              primaryFocus?.unfocus();
              await _bibleForceHideKeyboard();
              if (_showEmoji) setState(() => _showEmoji = false);
            },
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
              children: [
                // ── Title pill ───────────────────────────────────
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: cs.primary.withOpacity(0.25),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.menu_book, size: 18, color: cs.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Bible Reminder',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: cs.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // ── Image ────────────────────────────────────────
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
                                      value: progress.expectedTotalBytes != null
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
                                child: const Center(
                                  child: Icon(
                                    Icons.broken_image_outlined,
                                    size: 40,
                                    color: AppColors.mutedText,
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Fullscreen hint icon
                          Positioned(
                            top: 8,
                            right: 8,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: AppColors.commentOverlay,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Icon(
                                Icons.fullscreen,
                                color: AppColors.inverseText,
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
                                onTap: () => _showWhoReacted(widget.reactions),
                                child: _BibleReactionPill(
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

                // ── Text card ────────────────────────────────────
                if (hasText)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: _BibleMessageCard(
                      message: widget.text,
                      reactions: widget.reactions,
                      currentUserId: widget.user.uid,
                      showPill: !hasImage,
                      onLongPress: _showReactionPicker,
                      onReactionBarTap: () => _showWhoReacted(widget.reactions),
                    ),
                  ),

                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Divider(color: AppColors.divider),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Comments',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: cs.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // ── Comments ─────────────────────────────────────
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('youth_words')
                      .doc(widget.wordId)
                      .collection('comments')
                      .orderBy('createdAt')
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) return const SizedBox();

                    final docs = snapshot.data!.docs;

                    if (docs.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Text(
                            'No comments yet. Be the first!',
                            style: TextStyle(color: AppColors.mutedText),
                          ),
                        ),
                      );
                    }

                    final cs = Theme.of(context).colorScheme;

                    return Column(
                      children: docs.map((doc) {
                        final c = doc.data() as Map<String, dynamic>;
                        final isMe = c['userId'] == widget.user.uid;
                        final time = (c['createdAt'] as Timestamp?)?.toDate();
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
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.72,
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
                                      color: isMe ? cs.primary : cs.surface,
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
                                      border: isMe
                                          ? null
                                          : Border.all(
                                              color: cs.primary.withOpacity(
                                                0.18,
                                              ),
                                              width: 0.8,
                                            ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.shadowMedium,
                                          blurRadius: 4,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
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
                                                color: cs.primary,
                                              ),
                                            ),
                                          ),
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
                                                    ? cs.onPrimary
                                                    : cs.onSurface,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              timeStr,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isMe
                                                    ? cs.onPrimary.withOpacity(
                                                        0.55,
                                                      )
                                                    : AppColors.mutedText,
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
                  color: AppColors.shadowMedium,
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
                      hintStyle: const TextStyle(color: AppColors.mutedText),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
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
            height: _keyboardHeight,
            child: SafeArea(
              top: false,
              child: _BibleEmojiPanel(controller: _controller),
            ),
          )
        else
          SizedBox(height: liveInset),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// MESSAGE CARD
// ═══════════════════════════════════════════════════════════════
class _BibleMessageCard extends StatelessWidget {
  final String message;
  final Map<String, dynamic> reactions;
  final String currentUserId;
  final bool showPill;
  final VoidCallback onLongPress;
  final VoidCallback onReactionBarTap;

  const _BibleMessageCard({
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
          child: Container(
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: cs.primary.withOpacity(0.22),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(color: AppColors.shadowMedium, blurRadius: 6),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                showPill && counts.isNotEmpty ? 28 : 16,
              ),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.5,
                  color: cs.onSurface,
                ),
              ),
            ),
          ),
        ),
        if (showPill && counts.isNotEmpty)
          Positioned(
            bottom: -14,
            left: 12,
            child: GestureDetector(
              onTap: onReactionBarTap,
              child: _BibleReactionPill(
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
class _BibleReactionPill extends StatelessWidget {
  final Map<String, int> counts;
  final int total;
  final String? myReaction;

  const _BibleReactionPill({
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
            color: AppColors.shadowMedium,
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
              color: myReaction != null ? cs.primary : AppColors.mutedText,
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
class _BibleWhoReactedSheet extends StatefulWidget {
  final Map<String, dynamic> reactions;
  final Map<String, List<String>> byEmoji;
  final List<String> tabs;
  final String currentUserId;
  final String wordId;

  const _BibleWhoReactedSheet({
    required this.reactions,
    required this.byEmoji,
    required this.tabs,
    required this.currentUserId,
    required this.wordId,
  });

  @override
  State<_BibleWhoReactedSheet> createState() => _BibleWhoReactedSheetState();
}

class _BibleWhoReactedSheetState extends State<_BibleWhoReactedSheet>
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
              color: AppColors.mutedText,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          TabBar(
            controller: _tabController,
            isScrollable: true,
            indicatorColor: cs.primary,
            labelColor: cs.primary,
            unselectedLabelColor: AppColors.mutedText,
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
          Divider(height: 1, color: AppColors.divider),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: widget.tabs.map((tab) {
                final uids = _uidsForTab(tab);
                return ListView.builder(
                  itemCount: uids.length,
                  itemBuilder: (context, index) {
                    final cs = Theme.of(context).colorScheme;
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
                          ? const Text(
                              'Tap to remove',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.mutedText,
                              ),
                            )
                          : null,
                      onTap: isMe
                          ? () async {
                              Navigator.pop(context);
                              await FirebaseFirestore.instance
                                  .collection('youth_words')
                                  .doc(widget.wordId)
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
// FULLSCREEN IMAGE
// ═══════════════════════════════════════════════════════════════
class _BibleFullscreenImage extends StatelessWidget {
  final String url;
  const _BibleFullscreenImage({required this.url});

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
            errorBuilder: (_, _, _) => const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 60,
                    color: AppColors.mutedText,
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Failed to load image',
                    style: TextStyle(color: AppColors.mutedText),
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

// ═══════════════════════════════════════════════════════════════
// EMOJI PANEL
// ═══════════════════════════════════════════════════════════════
class _BibleEmojiPanel extends StatelessWidget {
  final TextEditingController controller;
  const _BibleEmojiPanel({required this.controller});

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
