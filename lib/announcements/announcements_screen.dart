import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_sound/flutter_sound.dart' hide PlayerState;
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/theme_manager.dart';

const kTypeText = 'text';
const kTypeImage = 'image';
const kTypeVoice = 'voice';
const kTypeRsvp = 'rsvp';
const kTypeLegacyAnnouncement = 'legacy_announcement';

// ─────────────────────────────────────────────────────────────────────────────
// ANNOUNCEMENTS SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen>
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
  bool _isRecording = false; // flips once at start/stop — cheap, stays a bool
  String? _recordingPath;
  StreamSubscription? _amplitudeSub;
  Timer? _recordTimer;
  Timer? _waveformFallbackTimer; // fires if onProgress gives no useful data
  int _amplitudeEventCount = 0; // tracks how many onProgress events we got
  final List<double> _allSamples = []; // full history — stored to Firestore
  final ValueNotifier<List<double>> _liveWaveformVN = ValueNotifier(<double>[]);
  double _dbMin = 0.0; // rolling dynamic range for live normalisation
  double _dbMax = -60.0;

  // Recording state lives in ValueNotifiers so only the waveform + timer
  // repaint while recording — the message list never rebuilds mid-record.
  final ValueNotifier<int> _recordSecondsVN = ValueNotifier(0);
  final ValueNotifier<double> _cancelDragVN = ValueNotifier(0);
  static const double _cancelThreshold = 90.0;

  // Only one voice note plays at a time across the whole screen.
  final ValueNotifier<String?> _activeVoiceId = ValueNotifier<String?>(null);

  final _picker = ImagePicker();
  bool _isSending = false;

  bool _showEmoji = false;
  double _keyboardHeight = 300;
  int _lastMessageCount = 0;

  List<Map<String, dynamic>> _legacyAnnouncements = [];
  bool _isLoadingLegacy = true;

  late AnimationController _micPulseController;
  late Animation<double> _micPulseAnim;

  // Send button morph
  late AnimationController _sendMorphController;

  @override
  void initState() {
    super.initState();
    _loadUsername();
    _initRecorder();
    _loadLegacyAnnouncements();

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

  Future<void> _loadLegacyAnnouncements() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('announcements')
          .orderBy('createdAt')
          .get();
      final messages = snap.docs.map((doc) {
        final d = doc.data();
        return {
          'id': doc.id,
          'type': kTypeLegacyAnnouncement,
          'text': [
            d['title'] ?? '',
            d['body'] ?? '',
          ].where((s) => s.isNotEmpty).join('\n'),
          'mediaUrl': d['imageUrl'],
          'senderName': 'Pastor',
          'senderId': '__pastor__',
          'createdAt': d['createdAt'],
          'reactions': d['reactions'] ?? {},
          'isAnnouncement': true,
        };
      }).toList();
      if (mounted) {
        setState(() {
          _legacyAnnouncements = messages;
          _isLoadingLegacy = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingLegacy = false);
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _recorder.closeRecorder();
    _recordTimer?.cancel();
    _amplitudeSub?.cancel();
    _waveformFallbackTimer?.cancel();
    _recordSecondsVN.dispose();
    _liveWaveformVN.dispose();
    _cancelDragVN.dispose();
    _activeVoiceId.dispose();
    _micPulseController.dispose();
    _sendMorphController.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (animated) {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(target);
      }
    });
  }

  void _markSeen(String messageId) {
    if (messageId.isEmpty) return;
    FirebaseFirestore.instance
        .collection('group_chat')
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
    final text = msg['type'] == kTypeVoice
        ? '🎤 Voice note'
        : msg['type'] == kTypeImage
        ? '🖼 Image'
        : msg['type'] == kTypeRsvp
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
    await FirebaseFirestore.instance.collection('group_chat').add({
      'text': text,
      'senderId': _user.uid,
      'senderName': _username,
      'type': kTypeText,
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
        'group_chat/$stamp.$ext',
      );
      await ref.putData(
        bytes,
        SettableMetadata(contentType: picked.mimeType ?? 'image/jpeg'),
      );
      final url = await ref.getDownloadURL();
      final reply = _replyTo;
      setState(() => _replyTo = null);
      await FirebaseFirestore.instance.collection('group_chat').add({
        'senderId': _user.uid,
        'senderName': _username,
        'type': kTypeImage,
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

  // ── Voice recording ───────────────────────────────────────────────────────
  Future<void> _startRecording() async {
    if (!_recorderReady || _isRecording) return;
    HapticFeedback.heavyImpact();
    final dir = await getTemporaryDirectory();
    _recordingPath =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.aac';

    // Get amplitude callbacks every 80ms.
    await _recorder.setSubscriptionDuration(const Duration(milliseconds: 80));
    await _recorder.startRecorder(toFile: _recordingPath, codec: Codec.aacADTS);

    _liveWaveformVN.value = <double>[];
    _recordSecondsVN.value = 0;
    _cancelDragVN.value = 0;
    _allSamples.clear();
    _dbMin =
        -45.0; // realistic voice range floor (not 0, which causes instability)
    _dbMax = -10.0; // typical speech peak level
    setState(() => _isRecording = true); // single rebuild: input row → rec row
    _micPulseController.repeat(reverse: true);

    // Dynamic-range normalisation: instead of mapping the full -60..0 dB scale
    // (which makes all speech cluster near 1.0), we track the running min/max
    // of the actual session and normalise within that window. This means quiet
    // whispers look short and loud words look tall — relative to YOUR voice.
    _amplitudeEventCount = 0;
    final amplitudeStream = _recorder.onProgress;
    if (amplitudeStream != null) {
      _amplitudeSub = amplitudeStream.listen((e) {
        final db = e.decibels;
        // Only count events that carry real amplitude data (not null / not
        // stuck at -60 which is the flutter_sound "no data" sentinel).
        if (db != null && db > -59.0) {
          _amplitudeEventCount++;
          final clampedDb = db.clamp(-60.0, 0.0);
          if (clampedDb < _dbMin) _dbMin = clampedDb;
          if (clampedDb > _dbMax) _dbMax = clampedDb;
          final range = (_dbMax - _dbMin).abs();
          final double norm;
          if (range > 10.0) {
            norm = ((clampedDb - _dbMin) / range).clamp(0.06, 1.0);
          } else {
            norm = ((clampedDb - (-45.0)) / 40.0).clamp(0.06, 1.0);
          }
          _allSamples.add(norm);
        }
        // Update display from real data (even if this particular event was
        // useless, earlier ones in _allSamples may still produce a display).
        _updateLiveDisplay();
      });
    }

    // Fallback: if onProgress never fires or only returns garbage dB values,
    // generate smooth simulated waveform bars so the UI always looks alive.
    int fallbackTick = 0;
    _waveformFallbackTimer = Timer.periodic(const Duration(milliseconds: 80), (
      _,
    ) {
      // If we've received at least 3 real amplitude events, the stream is
      // working — let it drive the waveform and skip the fallback.
      if (_amplitudeEventCount >= 3) return;

      // No real data — generate a natural-looking animated bar.
      final t = fallbackTick / 25.0; // ~2-sec cycle
      fallbackTick++;
      // Mix several sine waves at different frequencies for organic motion.
      final wave =
          0.35 +
          0.25 * math.sin(t * math.pi * 2.0) +
          0.15 * math.sin(t * math.pi * 5.3 + 1.2) +
          0.10 * math.sin(t * math.pi * 11.7 + 2.8);
      // Add deterministic noise for variation between bars.
      final noiseIdx = fallbackTick;
      final noise = ((noiseIdx * 137 + 41) % 97) / 97.0 * 0.20;
      final value = (wave + noise).clamp(0.08, 1.0);
      _allSamples.add(value);
      _updateLiveDisplay();
    });

    // 1-second timer just bumps the counter notifier — list untouched.
    _recordTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _recordSecondsVN.value++,
    );
  }

  /// Updates the live waveform display from _allSamples — only the waveform
  /// notifier changes here (not setState), so only the waveform widget
  /// repaints instead of the whole screen + message list rebuilding ~12x/sec.
  void _updateLiveDisplay() {
    final display = _allSamples.length <= 40
        ? List<double>.from(_allSamples)
        : _allSamples.sublist(_allSamples.length - 40);
    _liveWaveformVN.value = display;
  }

  Future<void> _stopAndSendVoice() async {
    _recordTimer?.cancel();
    _amplitudeSub?.cancel();
    _waveformFallbackTimer?.cancel();
    _micPulseController.stop();
    _micPulseController.value = 0;
    await _recorder.stopRecorder();
    final duration = _recordSecondsVN.value;
    // Capture full waveform history (not just the last 40 display bars).
    final waveformSnapshot = List<double>.from(_allSamples);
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
        'group_chat/voice_$stamp.aac',
      );
      await ref.putData(bytes, SettableMetadata(contentType: 'audio/aac'));
      final url = await ref.getDownloadURL();
      final reply = _replyTo;
      setState(() => _replyTo = null);
      await FirebaseFirestore.instance.collection('group_chat').add({
        'senderId': _user.uid,
        'senderName': _username,
        'type': kTypeVoice,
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
    _amplitudeSub?.cancel();
    _waveformFallbackTimer?.cancel();
    _micPulseController.stop();
    _micPulseController.value = 0;
    HapticFeedback.lightImpact();
    await _recorder.stopRecorder();
    _recordSecondsVN.value = 0;
    _cancelDragVN.value = 0;
    _allSamples.clear();
    _liveWaveformVN.value = <double>[];
    setState(() => _isRecording = false);
    if (_recordingPath != null) {
      final file = File(_recordingPath!);
      if (file.existsSync()) file.delete();
      _recordingPath = null;
    }
  }

  Future<void> _react(String messageId, String emoji) async {
    final ref = FirebaseFirestore.instance
        .collection('group_chat')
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
        .collection('group_chat')
        .doc(messageId)
        .delete();
    if (mediaUrl != null && mediaUrl.isNotEmpty) {
      try {
        await FirebaseStorage.instance.refFromURL(mediaUrl).delete();
      } catch (_) {}
    }
  }

  void _openMediaGallery() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _MediaGalleryScreen(legacyAnnouncements: _legacyAnnouncements),
      ),
    );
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
      builder: (_) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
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
        ),
      ),
    );
  }

  void _openFullscreen(BuildContext context, String url) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _FullscreenImage(url: url)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final themeColors = ThemeManager().colors;
    final bgImageUrl = ThemeManager().imageUrl;
    return Scaffold(
      backgroundColor: bgImageUrl.isNotEmpty
          ? Colors.transparent
          : cs.background,
      appBar: AppBar(
        backgroundColor: cs.primary,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: Colors.white24,
              child: const Icon(
                Icons.groups_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Church Chat',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            color: cs.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (val) {
              if (val == 'media') _openMediaGallery();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'media',
                child: Row(
                  children: [
                    Icon(
                      Icons.photo_library_outlined,
                      color: cs.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    const Text('View Media'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Theme background image ──────────────────────────
          if (bgImageUrl.isNotEmpty)
            Image.network(
              bgImageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => ColoredBox(color: cs.background),
            ),
          // ── Chat content ────────────────────────────────────
          SafeArea(
            child: Column(
              children: [
                Expanded(child: _buildChatList(cs, themeColors)),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _replyTo != null
                      ? _ReplyPreview(
                          key: const ValueKey('reply'),
                          replyTo: _replyTo!,
                          onCancel: () => setState(() => _replyTo = null),
                        )
                      : const SizedBox.shrink(key: ValueKey('no-reply')),
                ),
                _buildInputBar(cs, themeColors),
                if (_showEmoji)
                  SizedBox(
                    height: _keyboardHeight.clamp(250.0, 340.0),
                    child: _EmojiPanel(controller: _textController),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatList(ColorScheme cs, dynamic themeColors) {
    if (_isLoadingLegacy) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('group_chat')
          .orderBy('createdAt')
          .snapshots(),
      builder: (context, snap) {
        final newDocs = snap.data?.docs ?? [];
        final allMessages = <Map<String, dynamic>>[
          ..._legacyAnnouncements,
          ...newDocs.map(
            (d) => {'id': d.id, ...(d.data() as Map<String, dynamic>)},
          ),
        ];

        if (allMessages.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 60,
                  color: themeColors.mutedText.withOpacity(0.3),
                ),
                const SizedBox(height: 12),
                Text(
                  'No messages yet.\nBe the first to say something! 👋',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: themeColors.mutedText),
                ),
              ],
            ),
          );
        }

        if (allMessages.length > _lastMessageCount) {
          _lastMessageCount = allMessages.length;
          _scrollToBottom();
        }

        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          cacheExtent: 800,
          itemCount: allMessages.length,
          itemBuilder: (context, i) {
            final msg = allMessages[i];
            final isMe = msg['senderId'] == _user.uid;
            final isLegacy = msg['type'] == kTypeLegacyAnnouncement;
            final messageId = msg['id'] as String? ?? '';
            final reactions = Map<String, dynamic>.from(msg['reactions'] ?? {});

            Widget? dateDivider;
            if (i == 0 || _isDifferentDay(allMessages[i - 1], msg)) {
              dateDivider = _DateDivider(timestamp: msg['createdAt']);
            }

            if (!isLegacy && messageId.isNotEmpty) _markSeen(messageId);

            final bubble = _SwipeToReplyWrapper(
              isMe: isMe,
              onReply: isLegacy ? null : () => _triggerReply(msg, messageId),
              child: GestureDetector(
                onLongPress: isLegacy
                    ? null
                    : () => _showMessageOptions(context, msg, messageId, isMe),
                child: _ChatBubble(
                  message: msg,
                  isMe: isMe,
                  isLegacy: isLegacy,
                  reactions: reactions,
                  currentUserId: _user.uid,
                  messageId: messageId,
                  activeVoiceId: _activeVoiceId,
                  onImageTap: (url) => _openFullscreen(context, url),
                  showSeenCount: isMe,
                ),
              ),
            );

            final content = dateDivider != null
                ? Column(children: [dateDivider, bubble])
                : bubble;

            // ValueKey → Flutter reuses elements instead of rebuilding.
            // RepaintBoundary → one animating bubble can't dirty the list.
            return RepaintBoundary(
              key: ValueKey(messageId.isNotEmpty ? messageId : 'msg_$i'),
              child: content,
            );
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

  // ── Input bar ─────────────────────────────────────────────────────────────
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
          _buildMicSendButton(cs, themeColors),
        ],
      ),
    );
  }

  /// Live waveform recording row
  Widget _buildRecordingRow(ColorScheme cs, dynamic themeColors) {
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
          // Delete tap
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
          const _BlinkingRecDot(),
          const SizedBox(width: 6),
          // Timer — only this Text repaints once a second
          ValueListenableBuilder<int>(
            valueListenable: _recordSecondsVN,
            builder: (_, secs, __) => Text(
              '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
              style: const TextStyle(
                color: Colors.red,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Live waveform + cancel-drag + slide hint — only this repaints
          // on drag / amplitude updates, the rest of the screen stays put.
          Expanded(
            child: ValueListenableBuilder<double>(
              valueListenable: _cancelDragVN,
              builder: (_, dragX, __) {
                final dragProgress = (-dragX / _cancelThreshold).clamp(
                  0.0,
                  1.0,
                );
                return Row(
                  children: [
                    Expanded(
                      child: Transform.translate(
                        offset: Offset(dragX * 0.5, 0),
                        child: Opacity(
                          opacity: (1 - dragProgress).clamp(0.0, 1.0),
                          child: ValueListenableBuilder<List<double>>(
                            valueListenable: _liveWaveformVN,
                            builder: (_, bars, __) => _LiveWaveformBars(
                              bars: bars,
                              color: cs.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Slide hint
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
                            style: TextStyle(
                              color: themeColors.mutedText,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _buildMicSendButton(ColorScheme cs, dynamic themeColors) {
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
              ? (details) => _cancelDragVN.value = details.offsetFromOrigin.dx
                    .clamp(-_cancelThreshold, 0.0)
              : null,
          onLongPressEnd: _isRecording
              ? (_) {
                  final shouldCancel =
                      _cancelDragVN.value <= -_cancelThreshold + 5;
                  _cancelDragVN.value = 0;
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
// LIVE WAVEFORM BARS  (recording indicator)
// ─────────────────────────────────────────────────────────────────────────────
class _LiveWaveformBars extends StatelessWidget {
  final List<double> bars;
  final Color color;
  const _LiveWaveformBars({required this.bars, required this.color});

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        if (totalWidth <= 0) return const SizedBox.shrink();
        final barCount = bars.length;
        final maxSlots = math.max(barCount, 40);
        final slotWidth = totalWidth / maxSlots;
        final barWidth = (slotWidth * 0.55).clamp(2.0, 5.0);
        final startSlot = maxSlots - barCount;
        return SizedBox(
          width: totalWidth,
          height: 32,
          child: Stack(
            children: [
              for (int i = 0; i < barCount; i++)
                Positioned(
                  left:
                      slotWidth * (startSlot + i) + (slotWidth - barWidth) / 2,
                  top: (32 - bars[i] * 32 * 0.9).clamp(0.0, 29.0) / 2,
                  width: barWidth,
                  height: (bars[i] * 32 * 0.9).clamp(3.0, 32.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(barWidth / 2),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SWIPE TO REPLY WRAPPER
// ─────────────────────────────────────────────────────────────────────────────
class _SwipeToReplyWrapper extends StatefulWidget {
  final Widget child;
  final bool isMe;
  final VoidCallback? onReply;
  const _SwipeToReplyWrapper({
    required this.child,
    required this.isMe,
    this.onReply,
  });

  @override
  State<_SwipeToReplyWrapper> createState() => _SwipeToReplyWrapperState();
}

class _SwipeToReplyWrapperState extends State<_SwipeToReplyWrapper>
    with SingleTickerProviderStateMixin {
  double _dragX = 0;
  bool _triggered = false;
  late AnimationController _snapBack;
  late Animation<double> _snapAnim;
  static const _triggerThreshold = 60.0;
  static const _maxDrag = 80.0;

  @override
  void initState() {
    super.initState();
    _snapBack = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _snapAnim = Tween<double>(begin: 0, end: 0).animate(_snapBack);
    _snapBack.addListener(() => setState(() => _dragX = _snapAnim.value));
  }

  @override
  void dispose() {
    _snapBack.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (widget.onReply == null) return;
    final delta = widget.isMe ? -d.delta.dx : d.delta.dx;
    if (delta < 0 && _dragX <= 0) return;
    setState(() => _dragX = (_dragX + delta).clamp(0, _maxDrag));
    if (_dragX >= _triggerThreshold && !_triggered) {
      _triggered = true;
      HapticFeedback.lightImpact();
    }
  }

  void _onDragEnd(DragEndDetails _) {
    if (_triggered) widget.onReply?.call();
    _triggered = false;
    _snapAnim = Tween<double>(
      begin: _dragX,
      end: 0,
    ).animate(CurvedAnimation(parent: _snapBack, curve: Curves.elasticOut));
    _snapBack.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final iconOpacity = (_dragX / _triggerThreshold).clamp(0.0, 1.0);
    return GestureDetector(
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      child: Stack(
        children: [
          Positioned.fill(
            child: Align(
              alignment: widget.isMe
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              child: AnimatedOpacity(
                opacity: _dragX > 12 ? iconOpacity : 0,
                duration: const Duration(milliseconds: 80),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: cs.primary.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.reply_rounded,
                      color: cs.primary,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: Offset(widget.isMe ? -_dragX : _dragX, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DATE DIVIDER
// ─────────────────────────────────────────────────────────────────────────────
class _DateDivider extends StatelessWidget {
  final dynamic timestamp;
  const _DateDivider({this.timestamp});

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _label() {
    if (timestamp == null) return '';
    final dt = (timestamp as Timestamp).toDate();
    final now = DateTime.now();
    final diff = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(dt.year, dt.month, dt.day)).inDays;
    if (diff == 0) return 'TODAY';
    if (diff == 1) return 'YESTERDAY';
    return '${dt.day} ${_months[dt.month - 1]} ${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: cs.surfaceVariant.withOpacity(0.8),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            _label(),
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurface.withOpacity(0.55),
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BLINKING REC DOT
// ─────────────────────────────────────────────────────────────────────────────
class _BlinkingRecDot extends StatefulWidget {
  const _BlinkingRecDot();
  @override
  State<_BlinkingRecDot> createState() => _BlinkingRecDotState();
}

class _BlinkingRecDotState extends State<_BlinkingRecDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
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
      opacity: Tween<double>(
        begin: 1.0,
        end: 0.2,
      ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut)),
      child: Container(
        width: 10,
        height: 10,
        decoration: const BoxDecoration(
          color: Colors.red,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MEDIA GALLERY SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class _MediaGalleryScreen extends StatelessWidget {
  final List<Map<String, dynamic>> legacyAnnouncements;
  const _MediaGalleryScreen({required this.legacyAnnouncements});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.background,
      appBar: AppBar(
        backgroundColor: cs.primary,
        foregroundColor: Colors.white,
        title: const Text(
          'Media',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('group_chat')
            .where('type', isEqualTo: kTypeImage)
            .snapshots(),
        builder: (context, snap) {
          final docs = snap.data?.docs ?? [];
          final legacyImages = legacyAnnouncements
              .where(
                (m) =>
                    m['mediaUrl'] != null &&
                    (m['mediaUrl'] as String).isNotEmpty,
              )
              .toList();
          final allImages =
              [
                    ...docs.map(
                      (d) => {
                        'url': (d.data() as Map)['mediaUrl'] as String?,
                        'senderName':
                            (d.data() as Map)['senderName'] ?? 'Member',
                        'createdAt': (d.data() as Map)['createdAt'],
                      },
                    ),
                    ...legacyImages.map(
                      (m) => {
                        'url': m['mediaUrl'] as String?,
                        'senderName': m['senderName'],
                        'createdAt': m['createdAt'],
                      },
                    ),
                  ]
                  .where(
                    (m) => m['url'] != null && (m['url'] as String).isNotEmpty,
                  )
                  .toList()
                // Sort newest first, client-side (avoids composite index)
                ..sort((a, b) {
                  final tsA = a['createdAt'] as Timestamp?;
                  final tsB = b['createdAt'] as Timestamp?;
                  if (tsA == null && tsB == null) return 0;
                  if (tsA == null) return 1;
                  if (tsB == null) return -1;
                  return tsB.compareTo(tsA);
                });

          if (allImages.isEmpty) {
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
                    'No media yet',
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
            itemCount: allImages.length,
            itemBuilder: (context, i) {
              final url = allImages[i]['url'] as String;
              return GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => _FullscreenImage(url: url)),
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
// CHAT BUBBLE
// ─────────────────────────────────────────────────────────────────────────────
class _ChatBubble extends StatelessWidget {
  final Map<String, dynamic> message;
  final bool isMe;
  final bool isLegacy;
  final Map<String, dynamic> reactions;
  final String currentUserId;
  final String messageId;
  final ValueNotifier<String?> activeVoiceId;
  final void Function(String url) onImageTap;
  final bool showSeenCount;

  const _ChatBubble({
    required this.message,
    required this.isMe,
    required this.isLegacy,
    required this.reactions,
    required this.currentUserId,
    required this.messageId,
    required this.activeVoiceId,
    required this.onImageTap,
    this.showSeenCount = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final type = message['type'] as String? ?? kTypeText;
    final senderName = message['senderName'] as String? ?? '';
    final ts = message['createdAt'] as Timestamp?;
    final time = ts != null ? _formatTime(ts.toDate()) : '';
    final replyTo = message['replyTo'] as Map<String, dynamic>?;
    final isAnnouncement = message['isAnnouncement'] == true || isLegacy;
    final seenBy = Map<String, dynamic>.from(message['seenBy'] ?? {});
    final seenCount = seenBy.entries
        .where((e) => e.key != message['senderId'])
        .length;

    Color bubbleColor;
    Color textColor;
    if (isLegacy) {
      bubbleColor = cs.primary.withOpacity(0.1);
      textColor = cs.onSurface;
    } else if (isMe) {
      bubbleColor = cs.primary;
      textColor = Colors.white;
    } else {
      bubbleColor = cs.surface;
      textColor = cs.onSurface;
    }

    final reactionCounts = <String, int>{};
    for (var e in reactions.values) {
      reactionCounts[e as String] = (reactionCounts[e] ?? 0) + 1;
    }

    final waveformRaw = message['waveform'];
    final waveform = waveformRaw != null
        ? (waveformRaw as List).map((v) => (v as num).toDouble()).toList()
        : <double>[];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe && type != kTypeVoice) ...[
            CircleAvatar(
              radius: 14,
              backgroundColor: cs.secondary,
              child: Text(
                senderName.isNotEmpty ? senderName[0].toUpperCase() : '?',
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (isAnnouncement)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3, left: 4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        '📢 Announcement',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.78,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: bubbleColor,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(16),
                        topRight: const Radius.circular(16),
                        bottomLeft: Radius.circular(isMe ? 16 : 4),
                        bottomRight: Radius.circular(isMe ? 4 : 16),
                      ),
                      border: isMe
                          ? null
                          : Border.all(
                              color: isLegacy
                                  ? cs.primary.withOpacity(0.3)
                                  : cs.onSurface.withOpacity(0.08),
                            ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x18000000),
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (replyTo != null)
                          _ReplyQuote(
                            replyTo: replyTo,
                            bubbleColor: bubbleColor,
                            textColor: textColor,
                          ),

                        if (type == kTypeRsvp)
                          _RsvpBubble(
                            message: message,
                            messageId: messageId,
                            currentUserId: currentUserId,
                            textColor: textColor,
                            bubbleColor: bubbleColor,
                          ),

                        if (type == kTypeImage ||
                            (isLegacy &&
                                message['mediaUrl'] != null &&
                                (message['mediaUrl'] as String).isNotEmpty))
                          GestureDetector(
                            onTap: () =>
                                onImageTap(message['mediaUrl'] as String),
                            child: Hero(
                              tag: message['mediaUrl'] as String,
                              child: ClipRRect(
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(
                                    replyTo == null ? 16 : 0,
                                  ),
                                ),
                                child: Image.network(
                                  message['mediaUrl'] as String,
                                  width: double.infinity,
                                  height: 200,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    height: 80,
                                    color: Colors.grey[300],
                                    child: const Icon(
                                      Icons.broken_image_outlined,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                        if (type == kTypeVoice)
                          _VoiceBubble(
                            key: ValueKey('voice_$messageId'),
                            messageId: messageId,
                            activeVoiceId: activeVoiceId,
                            url: message['mediaUrl'] as String? ?? '',
                            duration: message['voiceDuration'] as int? ?? 0,
                            waveform: waveform,
                            isMe: isMe,
                            textColor: textColor,
                            accentColor: cs.primary,
                            senderName: senderName,
                            time: time,
                            seenCount: seenCount,
                            showSeen: showSeenCount,
                          ),

                        if ((message['text'] as String?)?.isNotEmpty == true &&
                            type != kTypeRsvp)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!isMe && !isLegacy)
                                  Text(
                                    senderName,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: cs.primary,
                                    ),
                                  ),
                                if (!isMe && !isLegacy)
                                  const SizedBox(height: 2),
                                _TextWithTimestamp(
                                  text: message['text'] as String,
                                  time: time,
                                  textColor: textColor,
                                  seenCount: seenCount,
                                  showSeen: showSeenCount,
                                  accentColor: cs.primary,
                                ),
                              ],
                            ),
                          )
                        else if (type != kTypeVoice && type != kTypeRsvp)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                            child: _TimeAndTick(
                              time: time,
                              textColor: textColor,
                              seenCount: seenCount,
                              showSeen: showSeenCount,
                              accentColor: cs.primary,
                            ),
                          ),

                        if (type == kTypeRsvp)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                            child: _TimeAndTick(
                              time: time,
                              textColor: textColor,
                              seenCount: seenCount,
                              showSeen: showSeenCount,
                              accentColor: cs.primary,
                              alignEnd: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (reactionCounts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: _ReactionChip(
                      counts: reactionCounts,
                      accentColor: cs.primary,
                    ),
                  ),
              ],
            ),
          ),
          if (isMe) const SizedBox(width: 4),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

// ─────────────────────────────────────────────────────────────────────────────
// VOICE BUBBLE — WhatsApp-style: avatar↔speed swap, bare play icon,
// always-visible scrub dot, 60fps ticker-driven progress
// ─────────────────────────────────────────────────────────────────────────────
class _VoiceBubble extends StatefulWidget {
  final String messageId;
  final ValueNotifier<String?> activeVoiceId;
  final String url;
  final int duration;
  final List<double> waveform;
  final bool isMe;
  final Color textColor;
  final Color accentColor;
  final String senderName;
  final String time;
  final int seenCount;
  final bool showSeen;
  final VoidCallback? onTimeTap;

  const _VoiceBubble({
    super.key,
    required this.messageId,
    required this.activeVoiceId,
    required this.url,
    required this.duration,
    required this.waveform,
    required this.isMe,
    required this.textColor,
    required this.accentColor,
    required this.senderName,
    required this.time,
    required this.seenCount,
    required this.showSeen,
    this.onTimeTap,
  });

  @override
  State<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<_VoiceBubble>
    with SingleTickerProviderStateMixin {
  final _player = AudioPlayer();
  final GlobalKey _waveKey = GlobalKey();

  bool _playing = false;
  bool _isSeeking = false;
  double _progress = 0; // 0..1
  int _elapsed = 0;
  int _totalMs = 0; // milliseconds for accuracy
  double _speed = 1.0;

  // 60fps ticker for buttery progress interpolation
  late Ticker _ticker;
  Duration? _lastTickTime;
  // The "real" committed progress at last position event
  double _committedProgress = 0;
  // How many ms have elapsed since the last committed event
  double _interpolatedMs = 0;

  StreamSubscription? _posSub;
  StreamSubscription? _stateSub;
  StreamSubscription? _durSub;
  late VoidCallback _activeListener;

  // Build a normalised waveform: either use stored data or generate
  late final List<double> _bars;

  // Layout constants for the top control row — also used to indent the
  // duration text underneath so it lines up with the start of the waveform.
  static const double _leadW = 34; // avatar / speed-pill slot
  static const double _gap1 = 8;
  static const double _playW = 28; // play / pause icon slot
  static const double _gap2 = 8;

  @override
  void initState() {
    super.initState();

    // Use stored waveform if available, otherwise generate a pleasant pseudo one.
    // Bar count scales with duration so short clips get fewer bars than long ones.
    final durationSecs = widget.duration > 0 ? widget.duration : 1;
    // ~12.5 samples/sec (80 ms interval), cap at 40 so the widget never overflows.
    final barCount = (durationSecs * 12.5).round().clamp(4, 40);
    // Unique seed per message so generated waveforms all look different.
    final seed = widget.messageId.hashCode.abs();
    if (widget.waveform.isNotEmpty) {
      _bars = _normalise(widget.waveform, barCount, seed);
    } else {
      _bars = _generateBars(barCount, seed);
    }

    _totalMs = widget.duration * 1000;

    _ticker = createTicker(_onTick)..start();

    _posSub = _player.onPositionChanged.listen((pos) {
      if (!mounted || _isSeeking) return;
      final total = _totalMs > 0 ? _totalMs : widget.duration * 1000;
      final newProgress = total > 0
          ? (pos.inMilliseconds / total).clamp(0.0, 1.0)
          : 0.0;
      // Only move forward — streaming URLs can emit erratic position jumps
      // that would make the scrub dot bounce backwards ("repeating").
      if (newProgress >= _committedProgress - 0.005) {
        _committedProgress = newProgress.clamp(_committedProgress, 1.0);
        _interpolatedMs = 0;
        _elapsed = pos.inSeconds;
      }
    });

    _durSub = _player.onDurationChanged.listen((dur) {
      if (!mounted) return;
      setState(() => _totalMs = dur.inMilliseconds);
    });

    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      if (state == PlayerState.completed) {
        setState(() {
          _playing = false;
          _elapsed = 0;
          _committedProgress = 0;
          _interpolatedMs = 0;
          _progress = 0;
        });
      }
    });

    // Only one voice note plays at a time: if another bubble claims the
    // "active" slot while this one is playing, pause this one.
    _activeListener = () {
      if (widget.activeVoiceId.value != widget.messageId && _playing) {
        _player.pause();
        if (mounted) setState(() => _playing = false);
      }
    };
    widget.activeVoiceId.addListener(_activeListener);
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    if (_playing && !_isSeeking && _totalMs > 0) {
      final dt = _lastTickTime == null
          ? 0.0
          : (elapsed - _lastTickTime!).inMicroseconds / 1000.0;
      _interpolatedMs += dt * _speed;
      final total = _totalMs.toDouble();
      if (total <= 0) {
        _lastTickTime = elapsed;
        return;
      }
      final newProgress = (_committedProgress + _interpolatedMs / total).clamp(
        0.0,
        1.0,
      );
      if ((newProgress - _progress).abs() > 0.0001) {
        setState(() => _progress = newProgress);
      }
    }
    _lastTickTime = elapsed;
  }

  List<double> _normalise(List<double> raw, int count, [int seed = 0]) {
    if (raw.isEmpty) return _generateBars(count, seed);

    // Detect flat/stuck data: if the recorder returned constant dB values
    // (e.g. flutter_sound bug on some devices), variance will be near zero
    // and all bars would look identical. Fall back to generated bars instead.
    final rawMean = raw.reduce((a, b) => a + b) / raw.length;
    final rawVariance =
        raw.fold<double>(0.0, (s, v) => s + (v - rawMean) * (v - rawMean)) /
        raw.length;
    if (rawVariance < 0.002) {
      // Data is essentially flat — use natural-looking generated bars.
      return _generateBars(count, seed);
    }

    // RMS-based resampling — preserves perceived loudness better than plain
    // averaging and keeps peaks visible after downsampling.
    final out = <double>[];
    for (int i = 0; i < count; i++) {
      final start = (i / count * raw.length).floor();
      final end = ((i + 1) / count * raw.length).ceil().clamp(
        start + 1,
        raw.length,
      );
      final window = raw.sublist(start, end);
      // RMS (root-mean-square) gives a better loudness estimate than average.
      final sumSq = window.fold<double>(0.0, (s, v) => s + v * v);
      final rms = math.sqrt(sumSq / window.length);
      // Blend RMS with the peak in the window (70% RMS + 30% peak) so that
      // short loud transients aren't completely averaged away.
      final peak = window.reduce(math.max);
      out.add((0.7 * rms + 0.3 * peak).clamp(0.0, 1.0));
    }
    // Scale to use the full bar height: find the max and stretch it to 1.0
    // so every voice note looks lively regardless of recording volume.
    final maxVal = out.reduce(math.max);
    final minVal = out.reduce(math.min);
    final range = maxVal - minVal;
    if (range < 0.05) {
      // Resampled data is still too flat — mix with generated bars for
      // visual variety while keeping the overall loudness envelope.
      final gen = _generateBars(count, seed);
      for (int i = 0; i < count; i++) {
        out[i] = (out[i] * 0.4 + gen[i] * 0.6).clamp(0.06, 1.0);
      }
    } else if (maxVal > 0.08) {
      for (int i = 0; i < out.length; i++) {
        out[i] = ((out[i] - minVal) / range).clamp(0.06, 1.0);
      }
    }
    return out;
  }

  List<double> _generateBars(int count, [int seed = 0]) {
    // Natural-looking pseudo-random heights. The seed ensures each voice
    // message gets a unique waveform shape (not the same pattern everywhere).
    return List.generate(count, (i) {
      final t = i / count;
      // Bell-curve envelope: quiet start → loud middle → quiet end.
      final base = 0.2 + 0.55 * math.sin(t * math.pi);
      // Deterministic noise derived from both position and message seed.
      final h = ((i * 137 + seed * 31 + 7) % 97) / 97.0;
      final noise = h * 0.35;
      // Extra variation from a second hash for more organic feel.
      final h2 = ((i * 53 + seed * 17 + 23) % 71) / 71.0;
      final micro = h2 * 0.15;
      return (base + noise + micro).clamp(0.08, 1.0);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _posSub?.cancel();
    _stateSub?.cancel();
    _durSub?.cancel();
    widget.activeVoiceId.removeListener(_activeListener);
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    HapticFeedback.selectionClick();
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
    } else {
      widget.activeVoiceId.value = widget.messageId; // pauses every other note
      try {
        await _player.setPlaybackRate(_speed);
        await _player.play(UrlSource(widget.url));
        if (mounted) setState(() => _playing = true);
      } catch (e) {
        // Playback failed (expired URL, network error, etc.) — reset UI
        // so the play icon stays in sync and the user can retry.
        if (mounted) setState(() => _playing = false);
      }
    }
  }

  Future<void> _setSpeed(double speed) async {
    setState(() => _speed = speed);
    if (_playing) await _player.setPlaybackRate(speed);
  }

  void _handleSeekAt(Offset globalPos) {
    final box = _waveKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final localX = box.globalToLocal(globalPos).dx;
    final frac = (localX / box.size.width).clamp(0.0, 1.0);
    _seekTo(frac);
  }

  Future<void> _seekTo(double frac) async {
    final ms = (frac * _totalMs).toInt();
    await _player.seek(Duration(milliseconds: ms));
    setState(() {
      _committedProgress = frac;
      _interpolatedMs = 0;
      _progress = frac;
      _elapsed = ms ~/ 1000;
    });
  }

  String _fmt(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final displaySeconds = _playing
        ? _elapsed
        : (_totalMs > 0 ? _totalMs ~/ 1000 : widget.duration);

    Widget timeRow = _TimeAndTick(
      time: widget.time,
      textColor: widget.textColor,
      seenCount: widget.seenCount,
      showSeen: widget.showSeen,
      accentColor: widget.accentColor,
    );
    if (widget.onTimeTap != null) {
      timeRow = GestureDetector(onTap: widget.onTimeTap, child: timeRow);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Avatar (idle) ↔ playback-speed pill (playing) — WhatsApp swap
              SizedBox(
                width: _leadW,
                height: _leadW,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: CurvedAnimation(
                      parent: anim,
                      curve: Curves.easeOutBack,
                    ),
                    child: FadeTransition(opacity: anim, child: child),
                  ),
                  child: _playing
                      ? Center(
                          key: const ValueKey('speed'),
                          child: _SpeedChip(
                            speed: _speed,
                            textColor: widget.textColor,
                            onChanged: _setSpeed,
                          ),
                        )
                      : Stack(
                          key: const ValueKey('avatar'),
                          clipBehavior: Clip.none,
                          children: [
                            CircleAvatar(
                              radius: _leadW / 2,
                              backgroundColor: widget.textColor.withOpacity(
                                0.16,
                              ),
                              child: Text(
                                widget.senderName.isNotEmpty
                                    ? widget.senderName[0].toUpperCase()
                                    : '?',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: widget.textColor,
                                ),
                              ),
                            ),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: widget.accentColor,
                                ),
                                child: const Icon(
                                  Icons.mic_rounded,
                                  size: 10,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(width: _gap1),
              // Play / pause — bare icon, no filled background (WhatsApp style)
              GestureDetector(
                onTap: _toggle,
                child: SizedBox(
                  width: _playW,
                  height: 36,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: CurvedAnimation(
                          parent: anim,
                          curve: Curves.easeOutBack,
                        ),
                        child: child,
                      ),
                      child: Icon(
                        _playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        key: ValueKey(_playing),
                        color: widget.textColor,
                        size: 27,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: _gap2),
              // Waveform + always-visible scrub dot — one CustomPaint instead
              // of 40 AnimatedContainers fighting the 60fps ticker.
              Expanded(
                child: GestureDetector(
                  onTapDown: (d) {
                    setState(() => _isSeeking = true);
                    _handleSeekAt(d.globalPosition);
                  },
                  onTapUp: (_) => setState(() => _isSeeking = false),
                  onTapCancel: () => setState(() => _isSeeking = false),
                  onHorizontalDragStart: (_) =>
                      setState(() => _isSeeking = true),
                  onHorizontalDragUpdate: (d) =>
                      _handleSeekAt(d.globalPosition),
                  onHorizontalDragEnd: (_) =>
                      setState(() => _isSeeking = false),
                  child: SizedBox(
                    key: _waveKey,
                    height: 34,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final w = constraints.maxWidth;
                        final dotX = (_progress * w).clamp(6.0, w - 6.0);
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _PlaybackWavePainter(
                                  bars: _bars,
                                  progress: _progress,
                                  played: widget.textColor,
                                  unplayed: widget.textColor.withOpacity(0.28),
                                ),
                              ),
                            ),
                            // Scrub dot — the ticker already moves _progress
                            // at 60fps, so a plain Positioned glides smoothly
                            // and is cheaper than AnimatedPositioned.
                            Positioned(
                              left: dotX - (_isSeeking ? 8 : 6),
                              top: 0,
                              bottom: 0,
                              child: Center(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  curve: Curves.easeOut,
                                  width: _isSeeking ? 16 : 12,
                                  height: _isSeeking ? 16 : 12,
                                  decoration: BoxDecoration(
                                    color: widget.textColor,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.25),
                                        blurRadius: 3,
                                        offset: const Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          // Bottom row: duration aligned under the waveform + time/ticks at the end
          Padding(
            padding: const EdgeInsets.only(
              left: _leadW + _gap1 + _playW + _gap2,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _fmt(displaySeconds),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: widget.textColor.withOpacity(0.6),
                  ),
                ),
                timeRow,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PLAYBACK WAVE PAINTER  — one CustomPaint instead of 40 fighting tweens
// ─────────────────────────────────────────────────────────────────────────────
class _PlaybackWavePainter extends CustomPainter {
  final List<double> bars;
  final double progress; // 0..1
  final Color played;
  final Color unplayed;
  _PlaybackWavePainter({
    required this.bars,
    required this.progress,
    required this.played,
    required this.unplayed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = bars.length;
    if (n == 0) return;
    final slot = size.width / n;
    final bw = (slot * 0.58).clamp(2.0, 5.0);
    final cy = size.height / 2;
    // Use 92% of the height so bars never touch the edges.
    final maxH = size.height * 0.92;
    final paintPlayed = Paint()
      ..color = played
      ..strokeCap = StrokeCap.round
      ..strokeWidth = bw;
    final paintUnplayed = Paint()
      ..color = unplayed
      ..strokeCap = StrokeCap.round
      ..strokeWidth = bw;
    for (int i = 0; i < n; i++) {
      final x = slot * i + slot / 2;
      final h = (bars[i] * maxH).clamp(3.0, maxH);
      final isPlayed = (i / n) < progress;
      canvas.drawLine(
        Offset(x, cy - h / 2),
        Offset(x, cy + h / 2),
        isPlayed ? paintPlayed : paintUnplayed,
      );
    }
  }

  @override
  bool shouldRepaint(_PlaybackWavePainter old) =>
      old.progress != progress ||
      old.bars != bars ||
      old.played != played ||
      old.unplayed != unplayed;
}

// ─────────────────────────────────────────────────────────────────────────────
// SPEED CHIP  — cycles 1x → 1.5x → 2x → 1x
// ─────────────────────────────────────────────────────────────────────────────
class _SpeedChip extends StatelessWidget {
  final double speed;
  final Color textColor;
  final ValueChanged<double> onChanged;
  const _SpeedChip({
    required this.speed,
    required this.textColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final next = speed == 1.0
        ? 1.5
        : speed == 1.5
        ? 2.0
        : 1.0;
    final label = speed == 1.0
        ? '1×'
        : speed == 1.5
        ? '1.5×'
        : '2×';
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(next);
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        transitionBuilder: (child, anim) => ScaleTransition(
          scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
          child: FadeTransition(opacity: anim, child: child),
        ),
        child: Container(
          key: ValueKey(label),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: textColor.withOpacity(0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: textColor.withOpacity(0.85),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// RSVP BUBBLE
// ─────────────────────────────────────────────────────────────────────────────
class _RsvpBubble extends StatelessWidget {
  final Map<String, dynamic> message;
  final String messageId;
  final String currentUserId;
  final Color textColor;
  final Color bubbleColor;
  const _RsvpBubble({
    required this.message,
    required this.messageId,
    required this.currentUserId,
    required this.textColor,
    required this.bubbleColor,
  });

  Future<void> _submitResponse(String response) async {
    final ref = FirebaseFirestore.instance
        .collection('group_chat')
        .doc(messageId);
    final snap = await ref.get();
    final responses = Map<String, dynamic>.from(
      snap.data()?['responses'] ?? {},
    );
    if (responses[currentUserId] == response) {
      responses.remove(currentUserId);
    } else {
      responses[currentUserId] = response;
    }
    await ref.update({'responses': responses});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final responses = Map<String, dynamic>.from(message['responses'] ?? {});
    final inCount = responses.values.where((v) => v == 'in').length;
    final outCount = responses.values.where((v) => v == 'out').length;
    final myResponse = responses[currentUserId];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: textColor.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_available,
                size: 16,
                color: textColor.withOpacity(0.7),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  message['text'] ?? '',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _submitResponse('in'),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: myResponse == 'in'
                        ? cs.surface
                        : textColor.withOpacity(0.2),
                    foregroundColor: myResponse == 'in'
                        ? cs.primary
                        : textColor,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    "👍 I'm In ($inCount)",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _submitResponse('out'),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: myResponse == 'out'
                        ? Colors.redAccent
                        : textColor.withOpacity(0.1),
                    foregroundColor: myResponse == 'out'
                        ? Colors.white
                        : textColor,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    "👎 Can't ($outCount)",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TEXT + TIMESTAMP
// ─────────────────────────────────────────────────────────────────────────────
class _TextWithTimestamp extends StatelessWidget {
  final String text;
  final String time;
  final Color textColor;
  final int seenCount;
  final bool showSeen;
  final Color accentColor;
  const _TextWithTimestamp({
    required this.text,
    required this.time,
    required this.textColor,
    required this.seenCount,
    required this.showSeen,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        children: [
          TextSpan(
            text: '$text ',
            style: TextStyle(fontSize: 14.5, color: textColor, height: 1.4),
          ),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(left: 2, top: 3),
              child: _TimeAndTick(
                time: time,
                textColor: textColor,
                seenCount: seenCount,
                showSeen: showSeen,
                accentColor: accentColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TIME + SEEN TICKS
// ─────────────────────────────────────────────────────────────────────────────
class _TimeAndTick extends StatelessWidget {
  final String time;
  final Color textColor;
  final int seenCount;
  final bool showSeen;
  final Color accentColor;
  final bool alignEnd;
  const _TimeAndTick({
    required this.time,
    required this.textColor,
    required this.seenCount,
    required this.showSeen,
    required this.accentColor,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    final tStyle = TextStyle(
      fontSize: 10.5,
      color: textColor.withOpacity(0.55),
      height: 1,
    );
    return Row(
      mainAxisSize: alignEnd ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: alignEnd
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: [
        Text(time, style: tStyle),
        if (showSeen) ...[
          const SizedBox(width: 3),
          Icon(
            seenCount > 0 ? Icons.done_all : Icons.done,
            size: 14,
            color: seenCount > 0 ? accentColor : textColor.withOpacity(0.5),
          ),
        ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// REPLY PREVIEW BAR
// ─────────────────────────────────────────────────────────────────────────────
class _ReplyPreview extends StatelessWidget {
  final Map<String, dynamic> replyTo;
  final VoidCallback onCancel;
  const _ReplyPreview({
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

// ─────────────────────────────────────────────────────────────────────────────
// REPLY QUOTE (inside bubble)
// ─────────────────────────────────────────────────────────────────────────────
class _ReplyQuote extends StatelessWidget {
  final Map<String, dynamic> replyTo;
  final Color bubbleColor;
  final Color textColor;
  const _ReplyQuote({
    required this.replyTo,
    required this.bubbleColor,
    required this.textColor,
  });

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

// ─────────────────────────────────────────────────────────────────────────────
// REACTION CHIP
// ─────────────────────────────────────────────────────────────────────────────
class _ReactionChip extends StatelessWidget {
  final Map<String, int> counts;
  final Color accentColor;
  const _ReactionChip({required this.counts, required this.accentColor});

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

// ─────────────────────────────────────────────────────────────────────────────
// EMOJI PANEL
// ─────────────────────────────────────────────────────────────────────────────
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

// ─────────────────────────────────────────────────────────────────────────────
// FULLSCREEN IMAGE
// ─────────────────────────────────────────────────────────────────────────────

class _FullscreenImage extends StatelessWidget {
  final String url;
  const _FullscreenImage({required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: const [],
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
