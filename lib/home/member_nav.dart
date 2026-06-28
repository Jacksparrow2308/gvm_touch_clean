import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/theme_manager.dart'; // 🎨 NEW
import '../models/theme_page.dart'; // 🎨 NEW
import 'member_home.dart';
import '../homework/homework_screen.dart';
import '../instruction/instruction_screen.dart';
import '../youth/youth_screen.dart';
import '../voice/recorder_home_view.dart';
import '../announcements/announcements_screen.dart';
import '../announcements/gvm_calendar_screen.dart';
import 'settings_screen.dart';
import 'feedback_screen.dart';

class MemberNav extends StatefulWidget {
  const MemberNav({super.key});

  @override
  State<MemberNav> createState() => _MemberNavState();
}

class _MemberNavState extends State<MemberNav> {
  int _index = 0;
  final _themeManager = ThemeManager(); // 🎨 NEW

  static const _titles = [
    'Home',
    'Instruction',
    'Homework',
    'Announcements',
    'Prayer',
  ];

  final List<Widget> _pages = [
    const MemberHome(),
    const InstructionScreen(),
    const HomeworkScreen(),
    const AnnouncementsScreen(),
    RecorderHomeView(),
  ];

  @override
  void initState() {
    super.initState();
    _themeManager.addListener(_onThemeChanged); // 🎨 NEW
  }

  @override
  void dispose() {
    _themeManager.removeListener(_onThemeChanged); // 🎨 NEW
    super.dispose();
  }

  // 🎨 Rebuild nav when theme changes so colors update instantly
  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
  }

  Stream<bool> _youthAccessStream() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(false);
    return FirebaseFirestore.instance
        .collection('youth_permission')
        .doc(uid)
        .snapshots()
        .map((doc) => doc.data()?['enabled'] == true);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: _youthAccessStream(),
      builder: (context, youthSnap) {
        final hasYouthAccess = youthSnap.data ?? false;
        final danger = ThemeManager().colors.destructive;

        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text(_titles[_index]),
            actions: [
              PopupMenuButton<String>(
                icon: const Icon(Icons.menu),
                color: Theme.of(context).colorScheme.surface,
                onSelected: (value) {
                  switch (value) {
                    case 'youth':
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const YouthScreen()),
                      );
                      break;

                    case 'calendar':
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const GvmCalendarScreen(),
                        ),
                      );
                      break;

                    // 🎨 NEW — opens theme picker
                    case 'theme':
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ThemePage()),
                      );
                      break;

                    case 'settings':
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SettingsScreen(),
                        ),
                      );
                      break;

                    case 'feedback':
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const FeedbackScreen(),
                        ),
                      );
                      break;

                    case 'logout':
                      _logout();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  // ── Youth (only shown if pastor enabled it) ──
                  if (hasYouthAccess)
                    const PopupMenuItem(
                      value: 'youth',
                      child: Row(
                        children: [
                          Icon(Icons.groups),
                          SizedBox(width: 10),
                          Text('Youth'),
                        ],
                      ),
                    ),

                  // ── GVM Calendar ──
                  const PopupMenuItem(
                    value: 'calendar',
                    child: Row(
                      children: [
                        Icon(Icons.calendar_month),
                        SizedBox(width: 10),
                        Text('Calendar'),
                      ],
                    ),
                  ),

                  // 🎨 ── Theme ──
                  PopupMenuItem(
                    value: 'theme',
                    child: Row(
                      children: [
                        Icon(
                          Icons.palette_outlined,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        const Text('Theme'),
                        const Spacer(),
                        // Show active theme name as a small pill
                        if (_themeManager.activeTheme != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(
                              _themeManager.activeTheme!.name,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // ── Settings ──
                  const PopupMenuItem(
                    value: 'settings',
                    child: Row(
                      children: [
                        Icon(Icons.person),
                        SizedBox(width: 10),
                        Text('Settings'),
                      ],
                    ),
                  ),

                  // ── Feedback ──
                  const PopupMenuItem(
                    value: 'feedback',
                    child: Row(
                      children: [
                        Icon(Icons.feedback),
                        SizedBox(width: 10),
                        Text('Feedback'),
                      ],
                    ),
                  ),

                  const PopupMenuDivider(),

                  // ── Logout ──
                  PopupMenuItem(
                    value: 'logout',
                    child: Row(
                      children: [
                        Icon(Icons.logout, color: danger),
                        const SizedBox(width: 10),
                        Text('Logout', style: TextStyle(color: danger)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: IndexedStack(index: _index, children: _pages),
          bottomNavigationBar: SafeArea(
            top: false,
            child: BottomNavigationBar(
              type: BottomNavigationBarType.fixed,
              currentIndex: _index,
              onTap: (i) => setState(() => _index = i),
              items: const [
                BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
                BottomNavigationBarItem(
                  icon: Icon(Icons.campaign),
                  label: 'Instruction',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.book),
                  label: 'Homework',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.announcement_outlined),
                  label: 'Announcements',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.favorite),
                  label: 'Prayer',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
