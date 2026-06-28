import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'youth_tracker.dart';
import 'mood_tab.dart';
import 'bible_reminder_tab.dart';

class YouthScreen extends StatefulWidget {
  const YouthScreen({super.key});

  @override
  State<YouthScreen> createState() => _YouthScreenState();
}

class _YouthScreenState extends State<YouthScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: YouthTracker.tabNames.length,
      vsync: this,
    );
    _tabController.addListener(_onTabChanged);
    WidgetsBinding.instance.addObserver(this);

    // 📊 Log page open + default tab (Mood)
    YouthTracker.onYouthPageOpen().then((_) {
      YouthTracker.onTabChanged(0);
    });
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    YouthTracker.onTabChanged(_tabController.index);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // App went to background — close session
      YouthTracker.onYouthPageClose();
    } else if (state == AppLifecycleState.resumed) {
      // App came back — start new session
      YouthTracker.onYouthPageOpen().then((_) {
        YouthTracker.onTabChanged(_tabController.index);
      });
    }
  }

  @override
  void dispose() {
    // 📊 Log page close when navigating away
    YouthTracker.onYouthPageClose();
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Youth'),
        backgroundColor: AppColors.background,
        iconTheme: const IconThemeData(color: AppColors.primary),
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.25),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.shadowStrong,
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: false,
              indicator: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(26),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: AppColors.transparent,
              labelColor: AppColors.background,
              unselectedLabelColor: AppColors.mutedText,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
              tabs: YouthTracker.tabNames
                  .map((name) => Tab(text: name))
                  .toList(growable: false),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [MoodTab(), BibleReminderTab()],
            ),
          ),
        ],
      ),
    );
  }
}
