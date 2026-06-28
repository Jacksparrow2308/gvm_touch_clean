import 'dart:developer' as developer;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

// =============================================================================
//  📊 YouthTracker — call these static methods from anywhere in youth screens
//
//  Firestore structure:
//  youth_activity/{YYYY-MM-DD}/{uid}/info
//  youth_activity/{YYYY-MM-DD}/{uid}/info/sessions/{sessionId}
//    └── sessionStart        : Timestamp
//    └── sessionEnd          : Timestamp
//    └── totalDurationSeconds: int
//    └── tabEvents           : List<Map>
//          { tab, openedAt, type:'open' }
//          { tab, closedAt, durationSeconds, type:'close' }
//    └── moodTaps            : List<Map>
//          { mood, tappedAt }
//    └── moodDetailViews     : List<Map>
//          { mood, openedAt, closedAt, durationSeconds }
// =============================================================================
class YouthTracker {
  YouthTracker._();

  static final _db = FirebaseFirestore.instance;
  static const List<String> tabNames = ['Mood', 'Bible'];

  static String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'unknown';

  /// Returns today's date string e.g. "2025-07-21"
  static String get _today {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  /// Base ref: youth_activity/{YYYY-MM-DD}/{uid}/info
  static DocumentReference _dateDocFor(String date) =>
      _db.collection('youth_activity').doc(date).collection(_uid).doc('info');

  /// Sessions ref: youth_activity/{YYYY-MM-DD}/{uid}/info/sessions/{sessionId}
  static CollectionReference _sessionsColFor(String date) =>
      _dateDocFor(date).collection('sessions');

  // ── Active session tracking ───────────────────────────────────────────────
  static String? _sessionId;
  static String? _sessionDate;
  static DateTime? _sessionStart;
  static DateTime? _tabStart;
  static String? _currentTab;

  // ── Active mood detail tracking ───────────────────────────────────────────
  static String? _activeMoodTitle;
  static DateTime? _moodDetailStart;

  static Future<void> _queue = Future.value();

  static DocumentReference? get _activeSessionDoc {
    if (_sessionDate == null || _sessionId == null) return null;
    return _sessionsColFor(_sessionDate!).doc(_sessionId);
  }

  static Future<void> _runQueued(Future<void> Function() action) {
    _queue = _queue.then((_) => action()).catchError((error, stackTrace) {
      developer.log('YouthTracker error', error: error, stackTrace: stackTrace);
    });
    return _queue;
  }

  // ── Called when user enters Youth page ────────────────────────────────────
  static Future<void> onYouthPageOpen() => _runQueued(() async {
    if (_sessionId != null) return;

    final date = _today;
    final sessionsCol = _sessionsColFor(date);

    _sessionDate = date;
    _sessionStart = DateTime.now();
    _sessionId = sessionsCol.doc().id;

    await _dateDocFor(date).set({
      'uid': _uid,
      'date': date,
      'lastOpened': FieldValue.serverTimestamp(),
      'totalOpens': FieldValue.increment(1),
    }, SetOptions(merge: true));

    await sessionsCol.doc(_sessionId).set({
      'sessionStart': FieldValue.serverTimestamp(),
      'tabEvents': [],
      'moodTaps': [],
      'moodDetailViews': [],
    });
  });

  // ── Called when user leaves Youth page ────────────────────────────────────
  static Future<void> onYouthPageClose() => _runQueued(() async {
    if (_sessionId == null || _sessionStart == null || _sessionDate == null) {
      return;
    }

    final sessionDate = _sessionDate!;
    final sessionDoc = _activeSessionDoc;

    // Close any open mood detail first
    if (_activeMoodTitle != null) {
      await _logMoodDetailEnd();
    }

    // Close any open tab timer
    if (_currentTab != null) {
      await _logTabEnd();
    }

    final totalSeconds = DateTime.now().difference(_sessionStart!).inSeconds;

    await sessionDoc?.update({
      'sessionEnd': FieldValue.serverTimestamp(),
      'totalDurationSeconds': totalSeconds,
    });

    await _dateDocFor(sessionDate).set({
      'totalTimeSeconds': FieldValue.increment(totalSeconds),
    }, SetOptions(merge: true));

    _sessionId = null;
    _sessionDate = null;
    _sessionStart = null;
    _currentTab = null;
    _tabStart = null;
    _activeMoodTitle = null;
    _moodDetailStart = null;
  });

  // ── Called on tab switch ──────────────────────────────────────────────────
  static Future<void> onTabChanged(int index) => _runQueued(() async {
    if (index < 0 || index >= tabNames.length) return;

    final tabName = tabNames[index];
    if (_currentTab == tabName) return;

    if (_currentTab != null) {
      await _logTabEnd();
    }

    _currentTab = tabName;
    _tabStart = DateTime.now();

    final sessionDoc = _activeSessionDoc;
    if (sessionDoc == null || _sessionDate == null) return;

    await sessionDoc.update({
      'tabEvents': FieldValue.arrayUnion([
        {
          'tab': tabName,
          'openedAt': DateTime.now().toIso8601String(),
          'type': 'open',
        },
      ]),
    });

    await _dateDocFor(_sessionDate!).set({
      'tabOpens.$tabName': FieldValue.increment(1),
    }, SetOptions(merge: true));
  });

  // ── Internal: close current tab and log duration ──────────────────────────
  static Future<void> _logTabEnd() async {
    if (_currentTab == null || _tabStart == null || _sessionDate == null) {
      return;
    }

    final secs = DateTime.now().difference(_tabStart!).inSeconds;
    final tabName = _currentTab!;
    final closedAt = DateTime.now().toIso8601String();
    final sessionDoc = _activeSessionDoc;

    await sessionDoc?.update({
      'tabEvents': FieldValue.arrayUnion([
        {
          'tab': tabName,
          'closedAt': closedAt,
          'durationSeconds': secs,
          'type': 'close',
        },
      ]),
    });

    await _dateDocFor(_sessionDate!).set({
      'tabTimeSeconds.$tabName': FieldValue.increment(secs),
    }, SetOptions(merge: true));

    _currentTab = null;
    _tabStart = null;
  }

  // ── Called when a mood card is tapped (list tap, before detail opens) ─────
  static Future<void> onMoodTapped(String moodTitle) async {
    final sessionDoc = _activeSessionDoc;
    final tappedAt = DateTime.now().toIso8601String();

    if (sessionDoc != null) {
      await sessionDoc.update({
        'moodTaps': FieldValue.arrayUnion([
          {'mood': moodTitle, 'tappedAt': tappedAt},
        ]),
      });
    }

    await _dateDocFor(_sessionDate ?? _today).set({
      'moodTaps.$moodTitle': FieldValue.increment(1),
    }, SetOptions(merge: true));
  }

  // ── Called when MoodDetailScreen opens ────────────────────────────────────
  static Future<void> onMoodDetailOpen(String moodTitle) =>
      _runQueued(() async {
        // If somehow a previous detail is still open, close it first
        if (_activeMoodTitle != null) {
          await _logMoodDetailEnd();
        }
        _activeMoodTitle = moodTitle;
        _moodDetailStart = DateTime.now();
      });

  // ── Called when MoodDetailScreen closes ───────────────────────────────────
  static Future<void> onMoodDetailClose() => _runQueued(() async {
    if (_activeMoodTitle == null) return;
    await _logMoodDetailEnd();
  });

  // ── Internal: write mood detail view entry to Firestore ───────────────────
  static Future<void> _logMoodDetailEnd() async {
    if (_activeMoodTitle == null || _moodDetailStart == null) return;

    final mood = _activeMoodTitle!;
    final openedAt = _moodDetailStart!.toIso8601String();
    final closedAt = DateTime.now().toIso8601String();
    final durationSeconds = DateTime.now()
        .difference(_moodDetailStart!)
        .inSeconds;

    final sessionDoc = _activeSessionDoc;

    if (sessionDoc != null) {
      await sessionDoc.update({
        'moodDetailViews': FieldValue.arrayUnion([
          {
            'mood': mood,
            'openedAt': openedAt,
            'closedAt': closedAt,
            'durationSeconds': durationSeconds,
          },
        ]),
      });
    }

    // Accumulate per-mood time on the info doc
    await _dateDocFor(_sessionDate ?? _today).set({
      'moodDetailSeconds.$mood': FieldValue.increment(durationSeconds),
    }, SetOptions(merge: true));

    _activeMoodTitle = null;
    _moodDetailStart = null;
  }
}
