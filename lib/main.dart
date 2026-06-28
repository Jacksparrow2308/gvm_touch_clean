import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:video_player/video_player.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'auth/auth_gate.dart';
import 'theme/app_theme.dart';
import 'models/theme_manager.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

final ValueNotifier<bool> appReady = ValueNotifier(false);

Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

Future<void> showLocalNotification(RemoteMessage message) async {
  const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
    'high_importance_channel',
    'High Importance Notifications',
    importance: Importance.max,
    priority: Priority.high,
    playSound: true,
  );
  await flutterLocalNotificationsPlugin.show(
    id: 0,
    title: message.notification?.title ?? "New Verse 📖",
    body: message.notification?.body ?? "",
    notificationDetails: const NotificationDetails(android: androidDetails),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Don't await — load theme from cache in background, app starts instantly
  unawaited(ThemeManager().init());
  runApp(const MyApp());
  _loadInBackground();
}

Future<void> _loadInBackground() async {
  try {
    await Firebase.initializeApp();
    debugPrint('🚀 Firebase ready');
    await ThemeManager().refresh();
    appReady.value = true;
  } catch (e) {
    debugPrint('❌ Firebase init failed: $e');
    appReady.value = true;
  }
}

// ---------------------------------------------------------------------------
// Root widget
// ---------------------------------------------------------------------------

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _themeManager = ThemeManager();

  @override
  void initState() {
    super.initState();
    appReady.addListener(_onAppReady);
  }

  void _onAppReady() {
    if (!appReady.value) return;
    Future.delayed(const Duration(seconds: 2), _setupFCM);
  }

  @override
  void dispose() {
    appReady.removeListener(_onAppReady);
    super.dispose();
  }

  // ── Create Android notification channel ──────────────────────────────────
  Future<void> _createNotificationChannel() async {
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'high_importance_channel',
      'High Importance Notifications',
      importance: Importance.max,
      enableVibration: true,
      playSound: true,
    );
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);
  }

  Future<void> _setupFCM() async {
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    try {
      await flutterLocalNotificationsPlugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      // ── Create channel so Android 8+ shows notifications properly ────────
      await _createNotificationChannel();
    } catch (e) {
      debugPrint('Local notification init error: $e');
    }

    FirebaseMessaging.onMessage.listen((message) {
      showLocalNotification(message);
      _showTopBanner(message);
    });

    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthGate()),
        (route) => false,
      );
    });

    unawaited(_saveTokenToFirestore());
  }

  Future<void> _saveTokenToFirestore() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      debugPrint("Permission: ${settings.authorizationStatus}");
      final token = await messaging.getToken();
      final user = FirebaseAuth.instance.currentUser;
      if (user != null && token != null) {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'fcmToken': token,
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint("❌ _saveTokenToFirestore error: $e");
    }
  }

  void _showTopBanner(RemoteMessage message) {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _AnimatedTopBanner(
        title: message.notification?.title ?? "New Verse",
        body: message.notification?.body ?? "",
        onTap: () {
          entry.remove();
          navigatorKey.currentState?.pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const AuthGate()),
            (route) => false,
          );
        },
      ),
    );
    overlay.insert(entry);
    Future.delayed(const Duration(seconds: 4), () {
      if (entry.mounted) entry.remove();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeManager,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: navigatorKey,
          debugShowCheckedModeBanner: false,
          theme: _themeManager.themeData,
          builder: (context, child) {
            final imageUrl = _themeManager.imageUrl;
            final backgroundColor = _themeManager.colors.background;
            final scrimColor = _themeManager.colors.imageScrim;

            if (imageUrl.isEmpty) {
              return Container(color: backgroundColor, child: child!);
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) =>
                      Container(color: backgroundColor),
                  loadingBuilder: (_, child, progress) {
                    if (progress == null) return child;
                    return Container(color: backgroundColor);
                  },
                ),
                Container(color: scrimColor),
                child!,
              ],
            );
          },
          home: const _VideoSplash(),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// VideoSplash — uses video_player for smooth, lightweight splash playback
// ---------------------------------------------------------------------------

class _VideoSplash extends StatefulWidget {
  const _VideoSplash();

  @override
  State<_VideoSplash> createState() => _VideoSplashState();
}

class _VideoSplashState extends State<_VideoSplash>
    with SingleTickerProviderStateMixin {
  VideoPlayerController? _videoController;
  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;
  bool _appReady = false;
  bool _videoNearEnd = false;
  bool _navigating = false;
  bool _showContent = false;

  @override
  void initState() {
    super.initState();

    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeAnim = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeInOut));
    _fadeCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _showContent = true);
      }
    });

    appReady.addListener(_onAppReady);
    if (appReady.value) _appReady = true;

    _initVideo();
  }

  Future<void> _initVideo() async {
    final ctrl = VideoPlayerController.asset(
      'assets/videos/church_intro.mp4',
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );

    await ctrl.initialize();
    await ctrl.setVolume(1.0);
    await ctrl.setLooping(false);

    if (!mounted) {
      ctrl.dispose();
      return;
    }

    _videoController = ctrl;
    _videoController!.addListener(_onVideoProgress);

    setState(() {});
    unawaited(_videoController!.play());
  }

  void _onVideoProgress() {
    final ctrl = _videoController;
    if (ctrl == null || _navigating || !mounted) return;
    final pos = ctrl.value.position;
    final dur = ctrl.value.duration;
    if (dur == Duration.zero) return;

    if (!_videoNearEnd && dur - pos <= const Duration(milliseconds: 750)) {
      _videoNearEnd = true;
      _tryFadeOut();
    }

    if (!ctrl.value.isPlaying && pos >= dur) {
      if (!_videoNearEnd) {
        _videoNearEnd = true;
        _tryFadeOut();
      }
    }
  }

  void _onAppReady() {
    if (!appReady.value || !mounted) return;
    setState(() => _appReady = true);
    _tryFadeOut();
  }

  void _tryFadeOut() {
    if (_videoNearEnd && _appReady && !_navigating && mounted) {
      _navigating = true;
      _fadeCtrl.forward();
    }
  }

  @override
  void dispose() {
    appReady.removeListener(_onAppReady);
    _videoController?.removeListener(_onVideoProgress);
    _videoController?.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_showContent) {
      return const AuthGate();
    }

    final ctrl = _videoController;
    final isReady = ctrl != null && ctrl.value.isInitialized;

    return Scaffold(
      backgroundColor: Colors.black,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: isReady
            ? SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: ctrl.value.size.width,
                    height: ctrl.value.size.height,
                    child: VideoPlayer(ctrl),
                  ),
                ),
              )
            : const ColoredBox(color: Colors.black),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Animated top banner
// ---------------------------------------------------------------------------

class _AnimatedTopBanner extends StatefulWidget {
  const _AnimatedTopBanner({
    required this.title,
    required this.body,
    required this.onTap,
  });

  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  State<_AnimatedTopBanner> createState() => _AnimatedTopBannerState();
}

class _AnimatedTopBannerState extends State<_AnimatedTopBanner>
    with SingleTickerProviderStateMixin {
  late AnimationController controller;
  late Animation<Offset> slide;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    slide = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: controller, curve: Curves.easeOut));
    controller.forward();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 40,
      left: 10,
      right: 10,
      child: SlideTransition(
        position: slide,
        child: GestureDetector(
          onTap: widget.onTap,
          child: Material(
            borderRadius: BorderRadius.circular(12),
            elevation: 6,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.menuOverlay,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.menu_book, color: AppColors.inverseText),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "${widget.title}\n${widget.body}",
                      style: const TextStyle(color: AppColors.inverseText),
                    ),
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
