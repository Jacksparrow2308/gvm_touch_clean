import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';
import 'youth_tracker.dart';

// ─── Firestore Model ────────────────────────────────────────────────────────

class MoodData {
  final String id;
  final String title;
  final String iconName; // e.g. "local_fire_department"
  final List<String> gradientHex; // e.g. ["#FF6B6B", "#FF3B3B"]
  final List<MoodVerse> verses;
  final List<String> prayers;
  final List<String> suggestions;
  final int order;

  const MoodData({
    required this.id,
    required this.title,
    required this.iconName,
    required this.gradientHex,
    required this.verses,
    required this.prayers,
    required this.suggestions,
    required this.order,
  });

  factory MoodData.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;

    final rawVerses = (d['verses'] as List<dynamic>? ?? []);
    final verses = rawVerses.map((v) {
      if (v is Map<String, dynamic>) {
        return MoodVerse(ref: v['ref'] ?? '', text: v['text'] ?? '');
      }
      return MoodVerse(ref: v.toString(), text: '');
    }).toList();

    return MoodData(
      id: doc.id,
      title: d['title'] ?? '',
      iconName: d['iconName'] ?? 'sentiment_satisfied',
      gradientHex: List<String>.from(
        d['gradientHex'] ?? ['#6C63FF', '#48C6EF'],
      ),
      verses: verses,
      prayers: List<String>.from(d['prayers'] ?? []),
      suggestions: List<String>.from(d['suggestions'] ?? []),
      order: (d['order'] ?? 0) as int,
    );
  }

  List<Color> get colors {
    try {
      return gradientHex.map((h) {
        final hex = h.replaceAll('#', '');
        return Color(int.parse('FF$hex', radix: 16));
      }).toList();
    } catch (_) {
      return [AppColors.primary, AppColors.primary.withValues(alpha: 0.6)];
    }
  }

  IconData get icon => MoodIconMapper.resolve(iconName);
}

class MoodVerse {
  final String ref;
  final String text;
  const MoodVerse({required this.ref, required this.text});
}

// ─── Icon Mapper ─────────────────────────────────────────────────────────────

class MoodIconMapper {
  static const Map<String, IconData> _map = {
    'local_fire_department': Icons.local_fire_department,
    'remove_red_eye': Icons.remove_red_eye,
    'visibility': Icons.visibility,
    'visibility_off': Icons.visibility_off,
    'self_improvement': Icons.self_improvement,
    'water_drop': Icons.water_drop,
    'sentiment_very_satisfied': Icons.sentiment_very_satisfied,
    'sentiment_satisfied': Icons.sentiment_satisfied,
    'sentiment_dissatisfied': Icons.sentiment_dissatisfied,
    'sentiment_neutral': Icons.sentiment_neutral,
    'favorite': Icons.favorite,
    'favorite_border': Icons.favorite_border,
    'cloud': Icons.cloud,
    'psychology': Icons.psychology,
    'link': Icons.link,
    'bolt': Icons.bolt,
    'shield': Icons.shield,
    'star': Icons.star,
    'brightness_5': Icons.brightness_5,
    'nightlight_round': Icons.nightlight_round,
    'spa': Icons.spa,
    'anchor': Icons.anchor,
    'celebration': Icons.celebration,
    'healing': Icons.healing,
    'emoji_people': Icons.emoji_people,
    'volunteer_activism': Icons.volunteer_activism,
    'church': Icons.church,
    'military_tech': Icons.military_tech,
    'handshake': Icons.handshake,
    'support': Icons.support,
    'music_note': Icons.music_note,
    'menu_book': Icons.menu_book,
    'wb_sunny': Icons.wb_sunny,
    'nights_stay': Icons.nights_stay,
    'waves': Icons.waves,
    'terrain': Icons.terrain,
    'lightbulb': Icons.lightbulb,
    'directions_run': Icons.directions_run,
    'flare': Icons.flare,
    'wb_twilight': Icons.wb_twilight,
    'flight_takeoff': Icons.flight_takeoff,
    'lens_blur': Icons.lens_blur,
    'cloudy_snowing': Icons.cloudy_snowing,
    'storm': Icons.storm,
    'dark_mode': Icons.dark_mode,
    'sentiment_very_dissatisfied': Icons.sentiment_very_dissatisfied,
    'bedtime': Icons.bedtime,
    'grain': Icons.grain,
    'eco': Icons.eco,
    'air': Icons.air,
    'filter_vintage': Icons.filter_vintage,
    'emoji_nature': Icons.emoji_nature,
    'warning_amber': Icons.warning_amber,
    'crisis_alert': Icons.crisis_alert,
    'do_not_disturb': Icons.do_not_disturb,
    'report_problem': Icons.report_problem,
    'speed': Icons.speed,
    'compress': Icons.compress,
    'electric_bolt': Icons.electric_bolt,
    'timer': Icons.timer,
    'hourglass_empty': Icons.hourglass_empty,
    'pending': Icons.pending,
    'more_time': Icons.more_time,
    'watch_later': Icons.watch_later,
    'whatshot': Icons.whatshot,
    'sports_esports': Icons.sports_esports,
    'remove_circle_outline': Icons.remove_circle_outline,
    'block': Icons.block,
    'emoji_events': Icons.emoji_events,
    'workspace_premium': Icons.workspace_premium,
    'grade': Icons.grade,
    'thumb_up': Icons.thumb_up,
    'help_outline': Icons.help_outline,
    'question_mark': Icons.question_mark,
    'device_unknown': Icons.device_unknown,
    'blur_on': Icons.blur_on,
    'emoji_emotions': Icons.emoji_emotions,
    'mood': Icons.mood,
    'auto_awesome': Icons.auto_awesome,
    'sunny_snowing': Icons.sunny_snowing,
    'visibility_outlined': Icons.visibility_outlined,
    'compare_arrows': Icons.compare_arrows,
    'trending_up': Icons.trending_up,
    'social_distance': Icons.social_distance,
    'local_florist': Icons.local_florist,
    'fluorescent': Icons.fluorescent,
    'replay_circle_filled': Icons.replay_circle_filled,
    'loop': Icons.loop,
    'all_inclusive': Icons.all_inclusive,
    'refresh': Icons.refresh,
    'heart_broken': Icons.heart_broken,
    'remove_circle': Icons.remove_circle,
    'umbrella': Icons.umbrella,
    'wb_cloudy': Icons.wb_cloudy,
    'medical_services': Icons.medical_services,
    'health_and_safety': Icons.health_and_safety,
    'restore': Icons.restore,
    'psychology_alt': Icons.psychology_alt,
    'emergency': Icons.emergency,
  };

  static IconData resolve(String name) =>
      _map[name] ?? Icons.sentiment_satisfied;
}

// ─── MoodTab (Grid screen) ────────────────────────────────────────────────────

class MoodTab extends StatelessWidget {
  const MoodTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('moods')
          .orderBy('order')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Something went wrong.\nPlease try again later.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.text.withValues(alpha: 0.6)),
            ),
          );
        }

        final docs = snapshot.data?.docs ?? [];

        if (docs.isEmpty) {
          return const Center(
            child: Text(
              'No moods added yet.',
              style: TextStyle(color: AppColors.text),
            ),
          );
        }

        final moods = docs.map(MoodData.fromFirestore).toList();

        return SafeArea(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
            ),
            itemCount: moods.length,
            itemBuilder: (context, index) {
              final mood = moods[index];
              return MoodCard(
                title: mood.title,
                icon: mood.icon,
                colors: mood.colors,
                onTap: () {
                  YouthTracker.onMoodTapped(mood.title);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MoodDetailScreen(mood: mood),
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}

// ─── MoodCard ─────────────────────────────────────────────────────────────────

class MoodCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback? onTap;

  const MoodCard({
    super.key,
    required this.title,
    required this.icon,
    required this.colors,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            colors: colors.length >= 2 ? colors : [colors.first, colors.first],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
            color: AppColors.primary.withValues(alpha: 0.20),
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: 0.5),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 42, color: AppColors.inverseText),
              const SizedBox(height: 12),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.inverseText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── MoodDetailScreen ─────────────────────────────────────────────────────────

class MoodDetailScreen extends StatefulWidget {
  final MoodData mood;
  const MoodDetailScreen({super.key, required this.mood});

  @override
  State<MoodDetailScreen> createState() => _MoodDetailScreenState();
}

class _MoodDetailScreenState extends State<MoodDetailScreen> {
  final Set<int> _expandedVerses = {};

  @override
  void initState() {
    super.initState();
    YouthTracker.onMoodDetailOpen(widget.mood.title);
  }

  @override
  void dispose() {
    YouthTracker.onMoodDetailClose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mood = widget.mood;
    final gradColors = mood.colors;
    final hasPrayers = mood.prayers.isNotEmpty;
    final hasSuggestions = mood.suggestions.isNotEmpty;

    // ── bottom safe area so content clears the device nav bar ──
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            // ── Header banner ──
            SliverAppBar(
              expandedHeight: 180,
              pinned: true,
              backgroundColor: AppColors.background,
              iconTheme: const IconThemeData(color: AppColors.primary),
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  mood.title,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                background: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: gradColors.length >= 2
                          ? gradColors
                          : [gradColors.first, gradColors.first],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      mood.icon,
                      size: 72,
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                ),
              ),
            ),

            SliverPadding(
              // ✅ bottom inset added so content clears the device nav bar
              padding: EdgeInsets.fromLTRB(16, 20, 16, bottomInset + 32),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // ── Bible Verses ──────────────────────────────────
                  _SectionHeader(
                    icon: Icons.menu_book_rounded,
                    label: 'Bible Verses',
                    color: AppColors.primary,
                  ),
                  const SizedBox(height: 10),

                  if (mood.verses.isEmpty)
                    const _EmptyState(message: 'No verses added yet.')
                  else
                    ...mood.verses.asMap().entries.map((e) {
                      final index = e.key;
                      final verse = e.value;
                      final isOpen = _expandedVerses.contains(index);
                      return GestureDetector(
                        onTap: () => setState(() {
                          isOpen
                              ? _expandedVerses.remove(index)
                              : _expandedVerses.add(index);
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.22),
                              width: 0.8,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadowMedium,
                                blurRadius: 6,
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      verse.ref,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    isOpen
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                    color: AppColors.primary,
                                  ),
                                ],
                              ),
                              if (isOpen && verse.text.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Text(
                                  verse.text,
                                  style: const TextStyle(
                                    color: AppColors.text,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),

                  // ── Prayers ───────────────────────────────────────
                  if (hasPrayers) ...[
                    const SizedBox(height: 28),
                    _SectionHeader(
                      icon: Icons.volunteer_activism_rounded,
                      label: 'Prayers',
                      color: const Color(0xFF9B59B6),
                    ),
                    const SizedBox(height: 10),
                    ...mood.prayers.map(
                      (prayer) => Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(
                              0xFF9B59B6,
                            ).withValues(alpha: 0.22),
                            width: 0.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.shadowMedium,
                              blurRadius: 6,
                            ),
                          ],
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.volunteer_activism_rounded,
                              color: Color(0xFF9B59B6),
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                prayer,
                                style: const TextStyle(
                                  color: AppColors.text,
                                  height: 1.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // ── Suggestions ───────────────────────────────────
                  if (hasSuggestions) ...[
                    const SizedBox(height: 28),
                    _SectionHeader(
                      icon: Icons.lightbulb_rounded,
                      label: 'Suggestions',
                      color: const Color(0xFFF0932B),
                    ),
                    const SizedBox(height: 10),
                    ...mood.suggestions.asMap().entries.map(
                      (e) => Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(
                              0xFFF0932B,
                            ).withValues(alpha: 0.22),
                            width: 0.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.shadowMedium,
                              blurRadius: 6,
                            ),
                          ],
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFF0932B,
                                ).withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Text(
                                  '${e.key + 1}',
                                  style: const TextStyle(
                                    color: Color(0xFFF0932B),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                e.value,
                                style: const TextStyle(
                                  color: AppColors.text,
                                  height: 1.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Section Header ───────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _SectionHeader({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}

// ─── Empty State ──────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final String message;
  const _EmptyState({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        message,
        style: TextStyle(color: AppColors.text.withValues(alpha: 0.4)),
      ),
    );
  }
}
