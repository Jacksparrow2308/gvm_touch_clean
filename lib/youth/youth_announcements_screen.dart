import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_sound/flutter_sound.dart' hide PlayerState;
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/dynamic_theme.dart';
import '../models/theme_manager.dart';

// Reuse the same type constants
const _yTypeText = 'text';
const _yTypeImage = 'image';
const _yTypeVoice = 'voice';
const _yTypeRsvp = 'rsvp';

const _kYouthCollection = 'youth_chat';
const _kYouthPastorId = '__pastor__';

// ─────────────────────────────────────────────────────────────────────────────
// YOUTH ANNOUNCEMENTS SCREEN  (user-facing)
// ─────────────────────────────────────────────────────────────────────────────
class YouthAnnouncementsScreen extends StatefulWidget {
  const YouthAnnouncementsScreen({super.key});

  @override
  State<YouthAnnouncementsScreen> createState() =>
      _YouthAnnouncementsScreenState();
}

class _YouthAnnouncementsScreenState extends State<YouthAnnouncementsScreen>
    with TickerProviderStateMixin {
  final _user = FirebaseAuth.instance.currentUser!;
  String _username = '';

  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();

  Map<String, dynamic>? _replyTo;

  // ── Voice recording ──
  final _recorder = FlutterSoundRecorder();
  bool _recorderReady = false;
  bool _isRecording = false;
  String? _recordingPath;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  final List<double> _liveWaveform = [];
  Timer? _waveformTimer;

  double _cancelDragX = 0;
  static const double _cancelThreshold = 90.0;

  final _picker = ImagePicker();
  bool _isSending = false;

  bool _showEmoji = false;
  double _keyboardHeight = 300;
  int _lastMessageCount = 0;

  late AnimationController _micPulseController;
  late Animation<double> _micPulseAnim;
  late AnimationController _sendMorphController;

  @override
  void initState() {
    super.initState();
    _loadUsername();
    _initRecorder();

    _micPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _micPulseAnim = Tween<double>(begin: 1.0, end: 1.18).animate(
      CurvedAnimation(parent: _micPulseController, curve: Curves.easeInOut),
    );

    _sendMorphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );

    _focusNode.addListener(() {
      if (_focusNode.hasFocus && _showEmoji) {
        setState(() => _showEmoji = false);
      }
    });
  }

  Future<void> _initRecorder() async {
    final status = await Permission.microphone.request();
    if (status != PermissionStatus.granted) return;
    await _recorder.openRecorder();
    if (mounted) setState(() => _recorderReady = true);
  }

  Future<void> _loadUsername() async {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(_user.uid)
        .get();
    if (!mounted) return;
    setState(() {
      _username = doc.data()?['name'] ?? _user.email!.split('@').first;
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _recorder.closeRecorder();
    _recordTimer?.cancel();
    _waveformTimer?.cancel();
    _micPulseController.dispose();
    _sendMorphController.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animated = true}) {
    if (!_scrollController.hasClients) return;
    if (animated) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    }
  }

  void _markSeen(String messageId) {
    if (messageId.isEmpty) return;
    FirebaseFirestore.instance
        .collection(_kYouthCollection)
        .doc(messageId)
        .update({
          'seenBy.${_user.uid}': _username.isNotEmpty
              ? _username
              : _user.email!.split('@').first,
        })
        .catchError((_) {});
  }

  void _triggerReply(Map<String, dynamic> msg, String messageId) {
    HapticFeedback.mediumImpact();
    final text = msg['type'] == _yTypeVoice
        ? '🎤 Voice note'
        : msg['type'] == _yTypeImage
        ? '🖼 Image'
        : msg['type'] == _yTypeRsvp
        ? '📅 Event'
        : (msg['text'] ?? '');
    setState(() {
      _replyTo = {
        'messageId': messageId,
        'text': text,
        'senderName': msg['senderName'] ?? '',
      };
    });
    _focusNode.requestFocus();
    Future.microtask(
      () => SystemChannels.textInput.invokeMethod('TextInput.show'),
    );
  }

  Future<void> _sendText() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    _textController.clear();
    final reply = _replyTo;
    setState(() => _replyTo = null);
    await FirebaseFirestore.instance.collection(_kYouthCollection).add({
      'text': text,
      'senderId': _user.uid,
      'senderName': _username,
      'type': _yTypeText,
      'createdAt': FieldValue.serverTimestamp(),
      'reactions': {},
      'seenBy': {_user.uid: _username},
      if (reply != null) 'replyTo': reply,
    });
    _scrollToBottom();
  }

  Future<void> _pickAndSendImage() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 75,
      maxWidth: 1200,
    );
    if (picked == null) return;
    setState(() => _isSending = true);
    try {
      final bytes = await picked.readAsBytes();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final ext = picked.mimeType == 'image/png' ? 'png' : 'jpg';
      final ref = FirebaseStorage.instance.ref().child(
        'youth_chat/$stamp.$ext',
      );
      await ref.putData(
        bytes,
        SettableMetadata(contentType: picked.mimeType ?? 'image/jpeg'),
      );
      final url = await ref.getDownloadURL();
      final reply = _replyTo;
      setState(() => _replyTo = null);
      await FirebaseFirestore.instance.collection(_kYouthCollection).add({
        'senderId': _user.uid,
        'senderName': _username,
        'type': _yTypeImage,
        'mediaUrl': url,
        'createdAt': FieldValue.serverTimestamp(),
        'reactions': {},
        'seenBy': {_user.uid: _username},
        if (reply != null) 'replyTo': reply,
      });
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  // ── Voice recording ──────────────────────────────────────────────────────
  Future<void> _startRecording() async {
    if (!_recorderReady || _isRecording) return;
    HapticFeedback.heavyImpact();
    final dir = await getTemporaryDirectory();
    _recordingPath =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.aac';
    await _recorder.startRecorder(toFile: _recordingPath, codec: Codec.aacADTS);
    _liveWaveform.clear();
    setState(() {
      _isRecording = true;
      _recordSeconds = 0;
      _cancelDragX = 0;
    });
    _micPulseController.repeat(reverse: true);
    _waveformTimer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!mounted) return;
      setState(() {
        final amp = 0.2 + math.Random().nextDouble() * 0.8;
        _liveWaveform.add(amp);
        if (_liveWaveform.length > 40) _liveWaveform.removeAt(0);
      });
    });
    _recordTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _recordSeconds++),
    );
  }

  Future<void> _stopAndSendVoice() async {
    _recordTimer?.cancel();
    _waveformTimer?.cancel();
    _micPulseController.stop();
    _micPulseController.value = 0;
    await _recorder.stopRecorder();
    final duration = _recordSeconds;
    final waveformSnapshot = List<double>.from(_liveWaveform);
    setState(() => _isRecording = false);
    if (_recordingPath == null) return;
    final file = File(_recordingPath!);
    if (!file.existsSync()) return;
    if (duration < 1) {
      file.deleteSync();
      _recordingPath = null;
      return;
    }
    setState(() => _isSending = true);
    try {
      final bytes = await file.readAsBytes();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final ref = FirebaseStorage.instance.ref().child(
        'youth_chat/voice_$stamp.aac',
      );
      await ref.putData(bytes, SettableMetadata(contentType: 'audio/aac'));
      final url = await ref.getDownloadURL();
      final reply = _replyTo;
      setState(() => _replyTo = null);
      await FirebaseFirestore.instance.collection(_kYouthCollection).add({
        'senderId': _user.uid,
        'senderName': _username,
        'type': _yTypeVoice,
        'mediaUrl': url,
        'voiceDuration': duration,
        'waveform': waveformSnapshot,
        'createdAt': FieldValue.serverTimestamp(),
        'reactions': {},
        'seenBy': {_user.uid: _username},
        if (reply != null) 'replyTo': reply,
      });
      _scrollToBottom();
    } finally {
      if (mounted) setState(() => _isSending = false);
      _recordingPath = null;
    }
  }

  Future<void> _cancelRecording() async {
    _recordTimer?.cancel();
    _waveformTimer?.cancel();
    _micPulseController.stop();
    _micPulseController.value = 0;
    HapticFeedback.lightImpact();
    await _recorder.stopRecorder();
    setState(() {
      _isRecording = false;
      _recordSeconds = 0;
      _cancelDragX = 0;
      _liveWaveform.clear();
    });
    if (_recordingPath != null) {
      final file = File(_recordingPath!);
      if (file.existsSync()) file.delete();
      _recordingPath = null;
    }
  }

  Future<void> _react(String messageId, String emoji) async {
    final ref = FirebaseFirestore.instance
        .collection(_kYouthCollection)
        .doc(messageId);
    final snap = await ref.get();
    final reactions = Map<String, dynamic>.from(
      snap.data()?['reactions'] ?? {},
    );
    if (reactions[_user.uid] == emoji) {
      reactions.remove(_user.uid);
    } else {
      reactions[_user.uid] = emoji;
    }
    await ref.update({'reactions': reactions});
  }

  Future<void> _deleteMessage(String messageId, String? mediaUrl) async {
    await FirebaseFirestore.instance
        .collection(_kYouthCollection)
        .doc(messageId)
        .delete();
    if (mediaUrl != null && mediaUrl.isNotEmpty) {
      try {
        await FirebaseStorage.instance.refFromURL(mediaUrl).delete();
      } catch (_) {}
    }
  }

  void _showMessageOptions(
    BuildContext context,
    Map<String, dynamic> data,
    String messageId,
    bool isMe,
  ) {
    const emojis = ['❤️', '😂', '🙌', '🙏', '✨', '🔥'];
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (ctx) {
        final safePad = MediaQuery.of(ctx).viewPadding.bottom;
        return Container(
          margin: EdgeInsets.fromLTRB(12, 0, 12, 12 + safePad),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: cs.onSurface.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: emojis
                      .map(
                        (e) => GestureDetector(
                          onTap: () {
                            Navigator.pop(context);
                            _react(messageId, e);
                          },
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: cs.surfaceVariant,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                e,
                                style: const TextStyle(fontSize: 24),
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(Icons.reply_rounded, color: cs.primary),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.pop(context);
                  _triggerReply(data, messageId);
                },
              ),
              if (isMe) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.red),
                  title: const Text(
                    'Delete',
                    style: TextStyle(color: Colors.red),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    _deleteMessage(messageId, data['mediaUrl'] as String?);
                  },
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  void _openFullscreen(BuildContext context, String url) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _YouthFullscreenImage(url: url)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final themeColors = ThemeManager().colors;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: cs.primary,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: const Text(
          'Announcements',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const _YouthMediaGalleryScreen(),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            // ── Chat background (transparent to show theme image) ──────
            Positioned.fill(child: Container(color: Colors.transparent)),
            Column(
              children: [
                Expanded(child: _buildChatList(cs, themeColors)),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _replyTo != null
                      ? _YouthReplyPreview(
                          key: const ValueKey('reply'),
                          replyTo: _replyTo!,
                          onCancel: () => setState(() => _replyTo = null),
                        )
                      : const SizedBox.shrink(key: ValueKey('no-reply')),
                ),
                _buildInputBar(cs, themeColors),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  height: _showEmoji ? _keyboardHeight.clamp(250.0, 340.0) : 0,
                  child: _showEmoji
                      ? _YouthEmojiPanel(controller: _textController)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatList(ColorScheme cs, dynamic themeColors) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection(_kYouthCollection)
          .orderBy('createdAt')
          .snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? [];
        final allMessages = docs
            .map((d) => {'id': d.id, ...(d.data() as Map<String, dynamic>)})
            .toList();

        if (snap.connectionState == ConnectionState.waiting &&
            allMessages.isEmpty) {
          return Center(child: CircularProgressIndicator(color: cs.primary));
        }

        if (allMessages.isEmpty) {
          return Center(
            child: Text(
              'No messages yet.\nPastor will post youth updates here! 🙌',
              textAlign: TextAlign.center,
              style: TextStyle(color: themeColors.mutedText),
            ),
          );
        }

        if (allMessages.length > _lastMessageCount) {
          _lastMessageCount = allMessages.length;
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _scrollToBottom(),
          );
        }

        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          // WhatsApp-smooth: pre-render above/below viewport
          cacheExtent: 800,
          itemCount: allMessages.length,
          itemBuilder: (context, i) {
            final msg = allMessages[i];
            final isMe = msg['senderId'] == _user.uid;
            final isPastor = msg['senderId'] == _kYouthPastorId;
            final messageId = msg['id'] as String? ?? '';
            final reactions = Map<String, dynamic>.from(msg['reactions'] ?? {});

            // Mark seen for pastor messages
            if (isPastor && messageId.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _markSeen(messageId),
              );
            }

            Widget? dateDivider;
            if (i == 0 || _isDifferentDay(allMessages[i - 1], msg)) {
              dateDivider = _YouthDateDivider(timestamp: msg['createdAt']);
            }

            final bubble = _YouthSwipeToReplyWrapper(
              isMe: isMe,
              onReply: () => _triggerReply(msg, messageId),
              child: GestureDetector(
                onLongPress: () =>
                    _showMessageOptions(context, msg, messageId, isMe),
                child: _YouthChatBubble(
                  message: msg,
                  isMe: isMe,
                  isPastor: isPastor,
                  reactions: reactions,
                  currentUserId: _user.uid,
                  messageId: messageId,
                  onImageTap: (url) => _openFullscreen(context, url),
                ),
              ),
            );

            if (dateDivider != null) {
              return Column(children: [dateDivider, bubble]);
            }
            return bubble;
          },
        );
      },
    );
  }

  bool _isDifferentDay(Map<String, dynamic> a, Map<String, dynamic> b) {
    final tsA = a['createdAt'] as Timestamp?;
    final tsB = b['createdAt'] as Timestamp?;
    if (tsA == null || tsB == null) return false;
    final dA = tsA.toDate();
    final dB = tsB.toDate();
    return dA.year != dB.year || dA.month != dB.month || dA.day != dB.day;
  }

  Widget _buildInputBar(ColorScheme cs, dynamic themeColors) {
    return Container(
      color: cs.surface,
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!_isRecording)
            IconButton(
              icon: Icon(
                _showEmoji
                    ? Icons.keyboard_alt_outlined
                    : Icons.emoji_emotions_outlined,
                color: themeColors.mutedText,
              ),
              onPressed: () {
                if (_showEmoji) {
                  setState(() => _showEmoji = false);
                  _focusNode.requestFocus();
                } else {
                  final inset = MediaQuery.of(context).viewInsets.bottom;
                  if (inset > 100) _keyboardHeight = inset;
                  FocusScope.of(context).unfocus();
                  setState(() => _showEmoji = true);
                }
              },
            ),
          Expanded(
            child: _isRecording
                ? _buildRecordingRow(cs, themeColors)
                : Container(
                    constraints: const BoxConstraints(maxHeight: 120),
                    decoration: BoxDecoration(
                      color: cs.surfaceVariant,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: TextField(
                      controller: _textController,
                      focusNode: _focusNode,
                      maxLines: null,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(color: cs.onSurface, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Message',
                        hintStyle: TextStyle(color: themeColors.mutedText),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 4),
          if (!_isRecording)
            if (_isSending)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                icon: Icon(
                  Icons.attach_file_rounded,
                  color: themeColors.mutedText,
                ),
                onPressed: _pickAndSendImage,
              ),
          _buildMicSendButton(cs),
        ],
      ),
    );
  }

  Widget _buildRecordingRow(ColorScheme cs, dynamic themeColors) {
    final dragProgress = (-_cancelDragX / _cancelThreshold).clamp(0.0, 1.0);
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: cs.surfaceVariant,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          const SizedBox(width: 4),
          GestureDetector(
            onTap: _cancelRecording,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                Icons.delete_outline_rounded,
                color: Colors.red.withOpacity(0.85),
                size: 20,
              ),
            ),
          ),
          const SizedBox(width: 4),
          const _YouthBlinkingRecDot(),
          const SizedBox(width: 6),
          Text(
            '${_recordSeconds ~/ 60}:${(_recordSeconds % 60).toString().padLeft(2, '0')}',
            style: const TextStyle(
              color: Colors.red,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Transform.translate(
              offset: Offset(_cancelDragX * 0.5, 0),
              child: Opacity(
                opacity: (1 - dragProgress).clamp(0.0, 1.0),
                child: _YouthLiveWaveformBars(
                  bars: _liveWaveform,
                  color: cs.primary,
                ),
              ),
            ),
          ),
          Opacity(
            opacity: (1 - dragProgress * 2).clamp(0.0, 1.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.chevron_left_rounded,
                  size: 16,
                  color: themeColors.mutedText,
                ),
                Text(
                  'Slide to cancel',
                  style: TextStyle(color: themeColors.mutedText, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _buildMicSendButton(ColorScheme cs) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _textController,
      builder: (_, val, __) {
        final hasText = val.text.trim().isNotEmpty;
        return GestureDetector(
          onTap: hasText ? _sendText : null,
          onLongPressStart: (!hasText && !_isRecording)
              ? (_) => _startRecording()
              : null,
          onLongPressMoveUpdate: _isRecording
              ? (details) => setState(() {
                  _cancelDragX = details.offsetFromOrigin.dx.clamp(
                    -_cancelThreshold,
                    0.0,
                  );
                })
              : null,
          onLongPressEnd: _isRecording
              ? (_) {
                  final shouldCancel = _cancelDragX <= -_cancelThreshold + 5;
                  setState(() => _cancelDragX = 0);
                  if (shouldCancel) {
                    _cancelRecording();
                  } else {
                    _stopAndSendVoice();
                  }
                }
              : null,
          child: AnimatedBuilder(
            animation: _micPulseController,
            builder: (_, __) {
              final scale = _isRecording ? _micPulseAnim.value : 1.0;
              final color = _isRecording ? Colors.red : cs.primary;
              return Transform.scale(
                scale: scale,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: CurvedAnimation(
                      parent: anim,
                      curve: Curves.easeOutBack,
                    ),
                    child: child,
                  ),
                  child: Container(
                    key: ValueKey(
                      hasText ? 'send' : (_isRecording ? 'rec' : 'mic'),
                    ),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: color.withOpacity(0.4),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Icon(
                      hasText ? Icons.send_rounded : Icons.mic_rounded,
                      color: Colors.white,
                      size: hasText ? 20 : 22,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// YOUTH CHAT BUBBLE
// ─────────────────────────────────────────────────────────────────────────────
class _YouthChatBubble extends StatelessWidget {
  final Map<String, dynamic> message;
  final bool isMe;
  final bool isPastor;
  final Map<String, dynamic> reactions;
  final String currentUserId;
  final String messageId;
  final void Function(String url) onImageTap;

  const _YouthChatBubble({
    required this.message,
    required this.isMe,
    required this.isPastor,
    required this.reactions,
    required this.currentUserId,
    required this.messageId,
    required this.onImageTap,
  });

  Map<String, int> get _reactionCounts {
    final map = <String, int>{};
    for (final v in reactions.values) {
      map[v as String] = (map[v] ?? 0) + 1;
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final themeColors = ThemeManager().colors;
    final type = message['type'] as String? ?? _yTypeText;
    final text = message['text'] as String? ?? '';
    final mediaUrl = message['mediaUrl'] as String?;
    final replyTo = message['replyTo'] as Map<String, dynamic>?;
    final isAnn = message['isAnnouncement'] == true;
    final ts = message['createdAt'] as Timestamp?;
    final timeStr = ts != null
        ? '${ts.toDate().hour.toString().padLeft(2, '0')}:${ts.toDate().minute.toString().padLeft(2, '0')}'
        : '';

    // Pastor messages: full-width announcement style; others: WhatsApp style
    if (isPastor) {
      return _YouthPastorBubble(
        text: text,
        mediaUrl: mediaUrl,
        type: type,
        isAnnouncement: isAnn,
        replyTo: replyTo,
        timeStr: timeStr,
        reactionCounts: _reactionCounts,
        onImageTap: onImageTap,
      );
    }

    // Normal user bubble
    final bubbleColor = isMe ? cs.primary : cs.surfaceVariant;
    final textColor = isMe ? Colors.white : cs.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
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
                (message['senderName'] as String? ?? '?')[0].toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSecondary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.72,
              ),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isMe ? 18 : 4),
                  bottomRight: Radius.circular(isMe ? 4 : 18),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.07),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isMe)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Text(
                        message['senderName'] as String? ?? '',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: cs.primary,
                        ),
                      ),
                    ),
                  if (replyTo != null)
                    _YouthReplyQuote(replyTo: replyTo, textColor: textColor),
                  if (type == _yTypeImage && mediaUrl != null)
                    GestureDetector(
                      onTap: () => onImageTap(mediaUrl),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          mediaUrl,
                          width: 220,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.broken_image_outlined, size: 40),
                        ),
                      ),
                    )
                  else if (type == _yTypeVoice)
                    _YouthVoicePlayer(
                      mediaUrl: mediaUrl ?? '',
                      duration: message['voiceDuration'] as int? ?? 0,
                      waveform:
                          (message['waveform'] as List?)
                              ?.map((e) => (e as num).toDouble())
                              .toList() ??
                          [],
                      bubbleColor: bubbleColor,
                      textColor: textColor,
                    )
                  else if (text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: Text(
                        text,
                        style: TextStyle(color: textColor, fontSize: 15),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                    child: Text(
                      timeStr,
                      style: TextStyle(
                        fontSize: 10,
                        color: textColor.withOpacity(0.55),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isMe) const SizedBox(width: 6),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PASTOR BUBBLE — full-width announcement card style
// ─────────────────────────────────────────────────────────────────────────────
class _YouthPastorBubble extends StatelessWidget {
  final String text;
  final String? mediaUrl;
  final String type;
  final bool isAnnouncement;
  final Map<String, dynamic>? replyTo;
  final String timeStr;
  final Map<String, int> reactionCounts;
  final void Function(String url) onImageTap;

  const _YouthPastorBubble({
    required this.text,
    required this.mediaUrl,
    required this.type,
    required this.isAnnouncement,
    required this.replyTo,
    required this.timeStr,
    required this.reactionCounts,
    required this.onImageTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final themeColors = ThemeManager().colors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Container(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cs.primary.withOpacity(0.20), width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: cs.primary.withOpacity(0.08),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: cs.primary,
                    child: const Icon(
                      Icons.church_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Pastor',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: cs.primary,
                    ),
                  ),
                  if (isAnnouncement) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        '📢 Announcement',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    timeStr,
                    style: TextStyle(
                      fontSize: 10,
                      color: themeColors.mutedText,
                    ),
                  ),
                ],
              ),
            ),

            if (replyTo != null)
              _YouthReplyQuote(replyTo: replyTo!, textColor: cs.onSurface),

            // Image
            if (type == _yTypeImage && mediaUrl != null)
              GestureDetector(
                onTap: () => onImageTap(mediaUrl!),
                child: ClipRRect(
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(16),
                  ),
                  child: Image.network(
                    mediaUrl!,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.broken_image_outlined, size: 48),
                  ),
                ),
              ),

            // RSVP
            if (type == _yTypeRsvp)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '📅 $text',
                      style: TextStyle(
                        fontSize: 15,
                        color: cs.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _RsvpButton(
                          label: "I'm In ✅",
                          color: Colors.green,
                          onTap: () {},
                        ),
                        const SizedBox(width: 10),
                        _RsvpButton(
                          label: "Can't Make It ❌",
                          color: Colors.red,
                          onTap: () {},
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            // Text
            if (text.isNotEmpty && type != _yTypeRsvp)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Text(
                  text,
                  style: TextStyle(fontSize: 15, color: cs.onSurface),
                ),
              ),

            // Reactions
            if (reactionCounts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: _YouthReactionChip(
                  counts: reactionCounts,
                  accentColor: cs.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// RSVP BUTTON
// ─────────────────────────────────────────────────────────────────────────────
class _RsvpButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _RsvpButton({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: color.withOpacity(0.6)),
          foregroundColor: color,
          padding: const EdgeInsets.symmetric(vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// VOICE PLAYER
// ─────────────────────────────────────────────────────────────────────────────
class _YouthVoicePlayer extends StatefulWidget {
  final String mediaUrl;
  final int duration;
  final List<double> waveform;
  final Color bubbleColor;
  final Color textColor;

  const _YouthVoicePlayer({
    required this.mediaUrl,
    required this.duration,
    required this.waveform,
    required this.bubbleColor,
    required this.textColor,
  });

  @override
  State<_YouthVoicePlayer> createState() => _YouthVoicePlayerState();
}

class _YouthVoicePlayerState extends State<_YouthVoicePlayer> {
  final _player = AudioPlayer();
  bool _playing = false;
  int _position = 0;
  StreamSubscription? _posSub;

  @override
  void initState() {
    super.initState();
    _posSub = _player.onPositionChanged.listen((pos) {
      if (mounted) setState(() => _position = pos.inSeconds);
    });
    _player.onPlayerComplete.listen((_) {
      if (mounted)
        setState(() {
          _playing = false;
          _position = 0;
        });
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      setState(() => _playing = false);
    } else {
      await _player.play(UrlSource(widget.mediaUrl));
      setState(() => _playing = true);
    }
  }

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = widget.duration > 0 ? widget.duration : 1;
    final progress = (_position / total).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          GestureDetector(
            onTap: _toggle,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: widget.textColor.withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: widget.textColor,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 24,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: widget.waveform.isEmpty
                        ? [
                            Expanded(
                              child: LinearProgressIndicator(
                                value: progress,
                                backgroundColor: widget.textColor.withOpacity(
                                  0.2,
                                ),
                                valueColor: AlwaysStoppedAnimation(
                                  widget.textColor,
                                ),
                              ),
                            ),
                          ]
                        : widget.waveform.asMap().entries.map((e) {
                            final idx = e.key;
                            final amp = e.value;
                            final filled =
                                idx / widget.waveform.length <= progress;
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 1,
                                ),
                                child: Container(
                                  height: (amp * 20).clamp(3.0, 20.0),
                                  decoration: BoxDecoration(
                                    color: filled
                                        ? widget.textColor
                                        : widget.textColor.withOpacity(0.3),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _playing ? _fmt(_position) : _fmt(widget.duration),
                  style: TextStyle(
                    fontSize: 10,
                    color: widget.textColor.withOpacity(0.6),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MEDIA GALLERY
// ─────────────────────────────────────────────────────────────────────────────
class _YouthMediaGalleryScreen extends StatelessWidget {
  const _YouthMediaGalleryScreen();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Youth Media'),
        backgroundColor: cs.primary,
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection(_kYouthCollection)
            .where('type', isEqualTo: _yTypeImage)
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snap) {
          final docs = snap.data?.docs ?? [];
          final images = docs
              .map((d) => (d.data() as Map)['mediaUrl'] as String?)
              .where((u) => u != null && u.isNotEmpty)
              .cast<String>()
              .toList();

          if (images.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.photo_library_outlined,
                    size: 60,
                    color: ThemeManager().colors.mutedText.withOpacity(0.4),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No media shared yet',
                    style: TextStyle(color: ThemeManager().colors.mutedText),
                  ),
                ],
              ),
            );
          }

          return GridView.builder(
            padding: const EdgeInsets.all(2),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 2,
              mainAxisSpacing: 2,
            ),
            itemCount: images.length,
            itemBuilder: (ctx, i) {
              final url = images[i];
              return GestureDetector(
                onTap: () => Navigator.push(
                  ctx,
                  MaterialPageRoute(
                    builder: (_) => _YouthFullscreenImage(url: url),
                  ),
                ),
                child: Hero(
                  tag: url,
                  child: Image.network(url, fit: BoxFit.cover, cacheWidth: 300),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SWIPE TO REPLY
// ─────────────────────────────────────────────────────────────────────────────
class _YouthSwipeToReplyWrapper extends StatefulWidget {
  final Widget child;
  final bool isMe;
  final VoidCallback? onReply;

  const _YouthSwipeToReplyWrapper({
    required this.child,
    required this.isMe,
    this.onReply,
  });

  @override
  State<_YouthSwipeToReplyWrapper> createState() =>
      _YouthSwipeToReplyWrapperState();
}

class _YouthSwipeToReplyWrapperState extends State<_YouthSwipeToReplyWrapper>
    with SingleTickerProviderStateMixin {
  double _dragX = 0;
  bool _triggered = false;
  late AnimationController _snapBack;
  late Animation<double> _snapAnim;

  @override
  void initState() {
    super.initState();
    _snapBack = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _snapAnim = Tween<double>(begin: 0, end: 0).animate(_snapBack);
  }

  @override
  void dispose() {
    _snapBack.dispose();
    super.dispose();
  }

  void _onUpdate(DragUpdateDetails d) {
    final dx = d.delta.dx;
    if (widget.isMe && dx < 0) {
      setState(() => _dragX = (_dragX + dx).clamp(-60.0, 0.0));
    } else if (!widget.isMe && dx > 0) {
      setState(() => _dragX = (_dragX + dx).clamp(0.0, 60.0));
    }
    if (!_triggered && _dragX.abs() >= 45) {
      _triggered = true;
      HapticFeedback.mediumImpact();
      widget.onReply?.call();
    }
  }

  void _onEnd(DragEndDetails d) {
    _triggered = false;
    _snapAnim = Tween<double>(
      begin: _dragX,
      end: 0,
    ).animate(CurvedAnimation(parent: _snapBack, curve: Curves.elasticOut));
    _snapBack.forward(from: 0);
    _snapAnim.addListener(() {
      if (mounted) setState(() => _dragX = _snapAnim.value);
    });
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: widget.onReply != null ? _onUpdate : null,
      onHorizontalDragEnd: widget.onReply != null ? _onEnd : null,
      child: Transform.translate(
        offset: Offset(_dragX, 0),
        child: widget.child,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SHARED SMALL WIDGETS
// ─────────────────────────────────────────────────────────────────────────────
class _YouthReplyPreview extends StatelessWidget {
  final Map<String, dynamic> replyTo;
  final VoidCallback onCancel;
  const _YouthReplyPreview({
    super.key,
    required this.replyTo,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surfaceVariant,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 36,
            decoration: BoxDecoration(
              color: cs.primary,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  replyTo['senderName'] ?? '',
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                Text(
                  replyTo['text'] ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: ThemeManager().colors.mutedText,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close,
              size: 18,
              color: ThemeManager().colors.mutedText,
            ),
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

class _YouthReplyQuote extends StatelessWidget {
  final Map<String, dynamic> replyTo;
  final Color textColor;
  const _YouthReplyQuote({required this.replyTo, required this.textColor});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: textColor.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: cs.primary, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            replyTo['senderName'] ?? '',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: cs.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            replyTo['text'] ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: textColor.withOpacity(0.7)),
          ),
        ],
      ),
    );
  }
}

class _YouthReactionChip extends StatelessWidget {
  final Map<String, int> counts;
  final Color accentColor;
  const _YouthReactionChip({required this.counts, required this.accentColor});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = counts.values.fold(0, (a, b) => a + b);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accentColor.withOpacity(0.25)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...counts.keys.map(
            (e) => Text(e, style: const TextStyle(fontSize: 13)),
          ),
          if (total > 1) ...[
            const SizedBox(width: 4),
            Text(
              '$total',
              style: TextStyle(
                fontSize: 11,
                color: accentColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _YouthDateDivider extends StatelessWidget {
  final dynamic timestamp;
  const _YouthDateDivider({required this.timestamp});

  @override
  Widget build(BuildContext context) {
    final themeColors = ThemeManager().colors;
    String label = 'Earlier';
    if (timestamp is Timestamp) {
      final d = (timestamp as Timestamp).toDate();
      final now = DateTime.now();
      if (d.year == now.year && d.month == now.month && d.day == now.day) {
        label = 'Today';
      } else if (d.year == now.year &&
          d.month == now.month &&
          d.day == now.day - 1) {
        label = 'Yesterday';
      } else {
        label = '${d.day}/${d.month}/${d.year}';
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(child: Divider(color: themeColors.divider, thickness: 0.5)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: themeColors.mutedText),
            ),
          ),
          Expanded(child: Divider(color: themeColors.divider, thickness: 0.5)),
        ],
      ),
    );
  }
}

class _YouthEmojiPanel extends StatelessWidget {
  final TextEditingController controller;
  const _YouthEmojiPanel({required this.controller});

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
    return Container(
      color: Theme.of(context).colorScheme.surface,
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

class _YouthLiveWaveformBars extends StatelessWidget {
  final List<double> bars;
  final Color color;
  const _YouthLiveWaveformBars({required this.bars, required this.color});

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 28,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: bars.map((amp) {
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 80),
                curve: Curves.easeOut,
                height: (amp * 24).clamp(3.0, 24.0),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _YouthBlinkingRecDot extends StatefulWidget {
  const _YouthBlinkingRecDot();

  @override
  State<_YouthBlinkingRecDot> createState() => _YouthBlinkingRecDotState();
}

class _YouthBlinkingRecDotState extends State<_YouthBlinkingRecDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _ctrl,
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: Colors.red,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _YouthFullscreenImage extends StatelessWidget {
  final String url;
  const _YouthFullscreenImage({required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined, color: Colors.white),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Image link copied'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
        ],
      ),
      body: Center(
        child: Hero(
          tag: url,
          child: InteractiveViewer(
            minScale: 0.5,
            maxScale: 6.0,
            child: Image.network(
              url,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 60,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
