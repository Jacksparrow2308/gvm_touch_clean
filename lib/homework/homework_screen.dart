import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/theme_manager.dart';
import '../models/dynamic_theme.dart';

class HomeworkScreen extends StatefulWidget {
  const HomeworkScreen({super.key});

  @override
  State<HomeworkScreen> createState() => _HomeworkScreenState();
}

class _HomeworkScreenState extends State<HomeworkScreen> {
  bool saving = false;

  final _doubtController = TextEditingController();
  bool _postingDoubt = false;

  void _onThemeChanged() => setState(() {});

  @override
  void initState() {
    super.initState();
    ThemeManager().addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    ThemeManager().removeListener(_onThemeChanged);
    _doubtController.dispose();
    super.dispose();
  }

  Color _readableOn(Color color) {
    return ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
  }

  Future<void> toggleHomework(bool value, String docId) async {
    setState(() => saving = true);
    try {
      await FirebaseFirestore.instance
          .collection('member_homework')
          .doc(docId)
          .set({
            'completed': value,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Toggle error: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _postDoubt(String userName) async {
    final text = _doubtController.text.trim();
    if (text.isEmpty) return;

    setState(() => _postingDoubt = true);
    try {
      final user = FirebaseAuth.instance.currentUser!;
      await FirebaseFirestore.instance.collection('doubts').add({
        'text': text,
        'userId': user.uid,
        'userName': userName,
        'createdAt': FieldValue.serverTimestamp(),
        'resolved': false,
      });

      if (!mounted) return;
      _doubtController.clear();
      FocusScope.of(context).unfocus();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Doubt posted to pastor ✅'),
          backgroundColor: ThemeManager().colors.success,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Failed to post doubt'),
          backgroundColor: ThemeManager().colors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _postingDoubt = false);
    }
  }

  Future<void> _deleteDoubt(String docId) async {
    final cs = Theme.of(context).colorScheme;
    final themeColors = ThemeManager().colors;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cs.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete Doubt?',
          style: TextStyle(color: cs.onSurface, fontWeight: FontWeight.bold),
        ),
        content: Text(
          "This will permanently delete your doubt and the pastor's reply.",
          style: TextStyle(color: themeColors.mutedText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: TextStyle(color: themeColors.mutedText),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Delete',
              style: TextStyle(
                color: themeColors.danger,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await FirebaseFirestore.instance.collection('doubts').doc(docId).delete();
      if (mounted) {
        final cs = Theme.of(context).colorScheme;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Doubt deleted'),
            backgroundColor: cs.surface,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to delete'),
            backgroundColor: ThemeManager().colors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _buildToggle({required String label, required String docId}) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('member_homework')
          .doc(docId)
          .snapshots(),
      builder: (context, snapshot) {
        final themeColors = ThemeManager().colors;
        final homeworkBox = Theme.of(context).appColors.homeworkBox;
        final onHomeworkBox = _readableOn(homeworkBox);
        final data = snapshot.data?.data() as Map<String, dynamic>?;
        final completed = data?['completed'] ?? false;

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: homeworkBox,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: homeworkBox.withValues(alpha: 0.6),
              width: 0.8,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: onHomeworkBox,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    completed ? 'Completed' : 'Not completed',
                    style: TextStyle(
                      color: onHomeworkBox.withValues(alpha: 0.88),
                    ),
                  ),
                  value: completed,
                  onChanged: saving
                      ? null
                      : (val) => toggleHomework(val, docId),
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: completed
                        ? themeColors.success.withValues(alpha: 0.12)
                        : themeColors.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: completed
                          ? themeColors.success.withValues(alpha: 0.30)
                          : themeColors.danger.withValues(alpha: 0.25),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    completed
                        ? "Homework marked as completed"
                        : "Not completed yet",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: completed
                          ? themeColors.success
                          : themeColors.danger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDoubtSection(String userName) {
    final uid = FirebaseAuth.instance.currentUser!.uid;

    return Builder(
      builder: (context) {
        final cs = Theme.of(context).colorScheme;
        final themeColors = ThemeManager().colors;
        final homeworkBox = Theme.of(context).appColors.homeworkBox;
        final onHomeworkBox = _readableOn(homeworkBox);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Section divider ──────────────────────────────────────
            Row(
              children: [
                Expanded(child: Divider(color: themeColors.divider)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.help_outline,
                        size: 16,
                        color: cs.primary.withValues(alpha: 0.7),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Got a Doubt?',
                        style: TextStyle(
                          color: cs.primary.withValues(alpha: 0.7),
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: Divider(color: themeColors.divider)),
              ],
            ),

            const SizedBox(height: 16),

            // ── Post doubt box ───────────────────────────────────────
            Container(
              decoration: BoxDecoration(
                color: homeworkBox,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: homeworkBox.withValues(alpha: 0.6),
                  width: 0.8,
                ),
              ),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Ask the Pastor',
                    style: TextStyle(
                      color: onHomeworkBox,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Your doubt will be sent privately to the pastor.',
                    style: TextStyle(
                      color: onHomeworkBox.withValues(alpha: 0.70),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _doubtController,
                    maxLines: 4,
                    style: TextStyle(color: cs.onSurface),
                    decoration: InputDecoration(
                      hintText:
                          'e.g. What does Genesis 1:1 mean by "the deep"?',
                      hintStyle: TextStyle(
                        color: themeColors.mutedText.withValues(alpha: 0.6),
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor: cs.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: cs.primary.withValues(alpha: 0.2),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: cs.primary.withValues(alpha: 0.15),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: cs.primary.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _postingDoubt
                        ? null
                        : () => _postDoubt(userName),
                    icon: _postingDoubt
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: themeColors.inverseText,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      _postingDoubt ? 'Posting...' : 'Send to Pastor',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: cs.primary,
                      foregroundColor: cs.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ── My past doubts ───────────────────────────────────────
            Text(
              'My Doubts',
              style: TextStyle(
                color: cs.primary,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 10),

            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('doubts')
                  .where('userId', isEqualTo: uid)
                  .snapshots(),
              builder: (context, snap) {
                final cs = Theme.of(context).colorScheme;
                final themeColors = ThemeManager().colors;

                if (snap.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: CircularProgressIndicator(color: cs.primary),
                    ),
                  );
                }

                if (snap.hasError) {
                  debugPrint('Doubts load error: ${snap.error}');
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: themeColors.danger.withOpacity(0.25),
                      ),
                    ),
                    child: Text(
                      'Unable to load doubts right now.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: themeColors.mutedText,
                        fontSize: 13,
                      ),
                    ),
                  );
                }

                final docs = (snap.data?.docs ?? []).toList()
                  ..sort((a, b) {
                    final aData = a.data() as Map<String, dynamic>;
                    final bData = b.data() as Map<String, dynamic>;
                    final aCreatedAt = aData['createdAt'] as Timestamp?;
                    final bCreatedAt = bData['createdAt'] as Timestamp?;
                    if (aCreatedAt == null && bCreatedAt == null) return 0;
                    if (aCreatedAt == null) return 1;
                    if (bCreatedAt == null) return -1;
                    return bCreatedAt.compareTo(aCreatedAt);
                  });

                if (docs.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: cs.primary.withOpacity(0.10)),
                    ),
                    child: Text(
                      'No doubts posted yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: themeColors.mutedText,
                        fontSize: 13,
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final cs = Theme.of(context).colorScheme;
                    final themeColors = ThemeManager().colors;
                    final doc = docs[i];
                    final data = doc.data() as Map<String, dynamic>;
                    final text = data['text'] ?? '';
                    final resolved = data['resolved'] ?? false;
                    final ts = data['createdAt'] as Timestamp?;
                    final date = ts != null ? _formatDate(ts.toDate()) : '';
                    final reply = data['reply'] as String?;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: resolved
                              ? themeColors.success.withOpacity(0.3)
                              : cs.primary.withOpacity(0.15),
                          width: 0.8,
                        ),
                      ),
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // ── Top row: date + badge + delete ──────────
                          Row(
                            children: [
                              if (date.isNotEmpty)
                                Text(
                                  date,
                                  style: TextStyle(
                                    color: themeColors.mutedText,
                                    fontSize: 11,
                                  ),
                                ),
                              const Spacer(),
                              // Status badge
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: resolved
                                      ? themeColors.success.withOpacity(0.12)
                                      : cs.primary.withOpacity(0.10),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  resolved ? '✅ Answered' : '⏳ Pending',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: resolved
                                        ? themeColors.success
                                        : cs.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              // 🗑️ Delete button
                              GestureDetector(
                                onTap: () => _deleteDoubt(doc.id),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: themeColors.danger.withOpacity(0.10),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: themeColors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 8),

                          // ── Doubt text ───────────────────────────────
                          Text(
                            text,
                            style: TextStyle(
                              color: cs.onSurface,
                              fontSize: 14,
                              height: 1.5,
                            ),
                          ),

                          // ── Pastor reply ─────────────────────────────
                          if (reply != null && reply.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: themeColors.success.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: themeColors.success.withOpacity(0.25),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.church,
                                    size: 14,
                                    color: themeColors.success.withOpacity(0.8),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      reply,
                                      style: TextStyle(
                                        color: cs.onSurface.withOpacity(0.85),
                                        fontSize: 13,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),

            const SizedBox(height: 30),
          ],
        );
      },
    );
  }

  String _formatDate(DateTime dt) {
    const months = [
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
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return Center(
        child: Text(
          "Not logged in",
          style: TextStyle(color: ThemeManager().colors.text),
        ),
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(),
      builder: (context, userSnap) {
        final cs = Theme.of(context).colorScheme;
        final themeColors = ThemeManager().colors;
        final bottomInset = MediaQuery.of(context).viewPadding.bottom;

        if (!userSnap.hasData) {
          return Center(child: CircularProgressIndicator(color: cs.primary));
        }

        final userData = userSnap.data!.data() as Map<String, dynamic>?;
        final isFamily = userData?['isFamily'] ?? false;
        final familyMembers = List<Map<String, dynamic>>.from(
          userData?['familyMembers'] ?? [],
        );
        final userName = userData?['name'] ?? 'Member';

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 18),

              // ── Header pill ──────────────────────────────────────
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: cs.primary.withOpacity(0.25),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  "Have you completed today's homework?",
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // ── Main member toggle ───────────────────────────────
              _buildToggle(label: userName, docId: user.uid),

              // ── Family members ───────────────────────────────────
              if (isFamily && familyMembers.isNotEmpty) ...[
                Divider(color: themeColors.divider),
                const SizedBox(height: 8),
                Text(
                  'Family Members',
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 12),
                ...familyMembers.map(
                  (member) => _buildToggle(
                    label: member['name'],
                    docId: '${user.uid}_${member['id']}',
                  ),
                ),
              ],

              const SizedBox(height: 8),

              // ── Doubt section ────────────────────────────────────
              _buildDoubtSection(userName),
            ],
          ),
        );
      },
    );
  }
}
