import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/dynamic_theme.dart';
import '../models/theme_manager.dart';

// ─────────────────────────────────────────────────────────────────────────────
// GVM CALENDAR — MEMBERS SIDE (read-only)
// Pastor posts events; members see them here.
// Firestore collection: gvm_calendar
// ─────────────────────────────────────────────────────────────────────────────

class GvmCalendarScreen extends StatefulWidget {
  const GvmCalendarScreen({super.key});

  @override
  State<GvmCalendarScreen> createState() => _GvmCalendarScreenState();
}

class _GvmCalendarScreenState extends State<GvmCalendarScreen> {
  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _selectedDay;

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<Map<String, dynamic>> _eventsForDay(
    List<QueryDocumentSnapshot> docs,
    DateTime day,
  ) {
    return docs
        .where((doc) {
          final d = doc.data() as Map<String, dynamic>;
          final ts = d['date'] as Timestamp?;
          if (ts == null) return false;
          return _sameDay(ts.toDate(), day);
        })
        .map((doc) {
          return {'id': doc.id, ...(doc.data() as Map<String, dynamic>)};
        })
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final themeColors = ThemeManager().colors;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.primary,
        foregroundColor: Colors.white,
        title: const Text(
          'GVM Calendar',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('gvm_calendar')
            .orderBy('date')
            .snapshots(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return Center(child: CircularProgressIndicator(color: cs.primary));
          }

          final docs = snap.data?.docs ?? [];

          return Column(
            children: [
              // ── Month header ─────────────────────────────────────────────
              _MemberCalendarHeader(
                focusedMonth: _focusedMonth,
                primaryColor: cs.primary,
                onPrev: () => setState(
                  () => _focusedMonth = DateTime(
                    _focusedMonth.year,
                    _focusedMonth.month - 1,
                  ),
                ),
                onNext: () => setState(
                  () => _focusedMonth = DateTime(
                    _focusedMonth.year,
                    _focusedMonth.month + 1,
                  ),
                ),
              ),

              // ── Calendar grid ────────────────────────────────────────────
              _MemberCalendarGrid(
                focusedMonth: _focusedMonth,
                selectedDay: _selectedDay,
                docs: docs,
                eventsForDay: (day) => _eventsForDay(docs, day),
                onDayTap: (day) => setState(() => _selectedDay = day),
                primaryColor: cs.primary,
                surfaceColor: cs.surface,
              ),

              Divider(
                height: 1,
                color: themeColors.mutedText.withValues(alpha: 0.2),
              ),

              // ── Events list ──────────────────────────────────────────────
              Expanded(
                child: _MemberEventsList(
                  docs: docs,
                  selectedDay: _selectedDay,
                  focusedMonth: _focusedMonth,
                  eventsForDay: _eventsForDay,
                  cs: cs,
                  themeColors: themeColors,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MEMBER CALENDAR HEADER
// ─────────────────────────────────────────────────────────────────────────────

class _MemberCalendarHeader extends StatelessWidget {
  final DateTime focusedMonth;
  final Color primaryColor;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  const _MemberCalendarHeader({
    required this.focusedMonth,
    required this.primaryColor,
    required this.onPrev,
    required this.onNext,
  });

  static const _months = [
    '',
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

  @override
  Widget build(BuildContext context) {
    return Container(
      color: primaryColor,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left, color: Colors.white),
            onPressed: onPrev,
          ),
          Expanded(
            child: Text(
              '${_months[focusedMonth.month]} ${focusedMonth.year}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right, color: Colors.white),
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MEMBER CALENDAR GRID
// ─────────────────────────────────────────────────────────────────────────────

class _MemberCalendarGrid extends StatelessWidget {
  final DateTime focusedMonth;
  final DateTime? selectedDay;
  final List<QueryDocumentSnapshot> docs;
  final List<Map<String, dynamic>> Function(DateTime) eventsForDay;
  final void Function(DateTime) onDayTap;
  final Color primaryColor;
  final Color surfaceColor;

  const _MemberCalendarGrid({
    required this.focusedMonth,
    required this.selectedDay,
    required this.docs,
    required this.eventsForDay,
    required this.onDayTap,
    required this.primaryColor,
    required this.surfaceColor,
  });

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final firstDay = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final daysInMonth = DateTime(
      focusedMonth.year,
      focusedMonth.month + 1,
      0,
    ).day;
    final startOffset = (firstDay.weekday - 1) % 7;
    final today = DateTime.now();

    return Container(
      color: surfaceColor,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Column(
        children: [
          Row(
            children: ['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((d) {
              return Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: cs.onSurface.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              childAspectRatio: 1,
            ),
            itemCount: startOffset + daysInMonth,
            itemBuilder: (_, i) {
              if (i < startOffset) return const SizedBox.shrink();
              final day = DateTime(
                focusedMonth.year,
                focusedMonth.month,
                i - startOffset + 1,
              );
              final isSelected =
                  selectedDay != null && _sameDay(day, selectedDay!);
              final isToday = _sameDay(day, today);
              final hasEvent = eventsForDay(day).isNotEmpty;

              return GestureDetector(
                onTap: () => onDayTap(day),
                child: Container(
                  decoration: BoxDecoration(
                    color: isSelected
                        ? primaryColor
                        : isToday
                        ? primaryColor.withValues(alpha: 0.15)
                        : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Text(
                        '${day.day}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isToday || isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isSelected
                              ? Colors.white
                              : isToday
                              ? primaryColor
                              : cs.onSurface,
                        ),
                      ),
                      if (hasEvent)
                        Positioned(
                          bottom: 3,
                          child: Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              color: isSelected ? Colors.white : primaryColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MEMBER EVENTS LIST
// ─────────────────────────────────────────────────────────────────────────────

class _MemberEventsList extends StatelessWidget {
  final List<QueryDocumentSnapshot> docs;
  final DateTime? selectedDay;
  final DateTime focusedMonth;
  final List<Map<String, dynamic>> Function(
    List<QueryDocumentSnapshot>,
    DateTime,
  )
  eventsForDay;
  final ColorScheme cs;
  final dynamic themeColors;

  const _MemberEventsList({
    required this.docs,
    required this.selectedDay,
    required this.focusedMonth,
    required this.eventsForDay,
    required this.cs,
    required this.themeColors,
  });

  List<Map<String, dynamic>> get _displayEvents {
    if (selectedDay != null) {
      return eventsForDay(docs, selectedDay!);
    }
    return docs
        .where((doc) {
          final d = doc.data() as Map<String, dynamic>;
          final ts = d['date'] as Timestamp?;
          if (ts == null) return false;
          final date = ts.toDate();
          return date.year == focusedMonth.year &&
              date.month == focusedMonth.month;
        })
        .map((doc) {
          return {'id': doc.id, ...(doc.data() as Map<String, dynamic>)};
        })
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final events = _displayEvents;

    if (events.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_outlined,
              size: 50,
              color: themeColors.mutedText.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 10),
            Text(
              selectedDay != null
                  ? 'No events on this day'
                  : 'No events this month',
              style: TextStyle(color: themeColors.mutedText, fontSize: 14),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: events.length,
      itemBuilder: (_, i) =>
          _MemberEventCard(event: events[i], cs: cs, themeColors: themeColors),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MEMBER EVENT CARD
// ─────────────────────────────────────────────────────────────────────────────

class _MemberEventCard extends StatelessWidget {
  final Map<String, dynamic> event;
  final ColorScheme cs;
  final dynamic themeColors;

  const _MemberEventCard({
    required this.event,
    required this.cs,
    required this.themeColors,
  });

  @override
  Widget build(BuildContext context) {
    final ts = event['date'] as Timestamp?;
    final date = ts?.toDate();
    final title = event['title'] as String? ?? '';
    final desc = event['description'] as String? ?? '';
    final imageUrl = event['imageUrl'] as String?;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
        border: Border(left: BorderSide(color: cs.primary, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (imageUrl != null && imageUrl.isNotEmpty)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(14),
              ),
              child: Image.network(
                imageUrl,
                width: double.infinity,
                height: 140,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Date badge
                if (date != null)
                  Container(
                    width: 44,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${date.day}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: cs.primary,
                          ),
                        ),
                        Text(
                          _shortMonth(date.month),
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: cs.onSurface,
                        ),
                      ),
                      if (date != null) ...[
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Icon(
                              Icons.access_time,
                              size: 13,
                              color: themeColors.mutedText,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _formatTime(date),
                              style: TextStyle(
                                fontSize: 12,
                                color: themeColors.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (desc.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          desc,
                          style: TextStyle(
                            fontSize: 13,
                            color: themeColors.mutedText,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _shortMonth(int m) => [
    '',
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
  ][m];

  String _formatTime(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    final ampm = d.hour < 12 ? 'AM' : 'PM';
    return '$h:$m $ampm';
  }
}
