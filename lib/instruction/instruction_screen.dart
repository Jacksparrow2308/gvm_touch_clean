import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/theme_manager.dart';
import '../models/dynamic_theme.dart';

class InstructionScreen extends StatefulWidget {
  const InstructionScreen({super.key});

  @override
  State<InstructionScreen> createState() => _InstructionScreenState();
}

class _InstructionScreenState extends State<InstructionScreen> {
  void _onThemeChanged() => setState(() {});

  @override
  void initState() {
    super.initState();
    ThemeManager().addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    ThemeManager().removeListener(_onThemeChanged);
    super.dispose();
  }

  Color _readableOn(Color color) {
    return ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
  }

  String getTodayId() {
    final now = DateTime.now().toLocal();
    return "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
  }

  Future<void> toggleInstruction(bool value, String docId) async {
    await FirebaseFirestore.instance
        .collection('instruction_status')
        .doc(docId)
        .set({
          'gotInstruction': value,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

    if (!value) {
      await FirebaseFirestore.instance
          .collection('instruction_status')
          .doc(docId)
          .set({'completed': false}, SetOptions(merge: true));
    }
  }

  Future<void> toggleCompleted(bool value, String docId) async {
    final today = getTodayId();
    await FirebaseFirestore.instance
        .collection('instruction_status')
        .doc(docId)
        .set({
          'completed': value,
          'date': today,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  Widget _buildToggle({required String label, required String docId}) {
    final today = getTodayId();

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('instruction_status')
          .doc(docId)
          .snapshots(),
      builder: (context, snapshot) {
        final themeColors = ThemeManager().colors;
        final instructionBox = Theme.of(context).appColors.instructionBox;
        final onInstructionBox = _readableOn(instructionBox);
        final data = snapshot.data?.data() as Map<String, dynamic>?;
        final gotInstruction = data?['gotInstruction'] ?? false;
        final savedDate = data?['date'];
        final isToday = savedDate == today;
        final completed = isToday ? (data?['completed'] ?? false) : false;
        final statusColor = completed
            ? themeColors.success
            : gotInstruction
            ? themeColors.warning
            : themeColors.danger;

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: instructionBox,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: instructionBox.withValues(alpha: 0.6),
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
                    color: onInstructionBox,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    gotInstruction
                        ? 'Got instruction'
                        : 'Did not get instruction',
                    style: TextStyle(
                      color: onInstructionBox.withValues(alpha: 0.88),
                    ),
                  ),
                  value: gotInstruction,
                  onChanged: (val) => toggleInstruction(val, docId),
                ),
                if (gotInstruction)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      completed ? 'Completed' : 'Not completed',
                      style: TextStyle(
                        color: onInstructionBox.withValues(alpha: 0.88),
                      ),
                    ),
                    value: completed,
                    onChanged: (val) => toggleCompleted(val, docId),
                  ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.30),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    gotInstruction
                        ? (completed
                              ? "Instruction completed"
                              : "Instruction received")
                        : "No instruction received",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: statusColor,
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

  @override
  Widget build(BuildContext context) {
    final themeColors = ThemeManager().colors;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return Center(
        child: Text("Not logged in", style: TextStyle(color: themeColors.text)),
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

        if (!userSnap.hasData) {
          return Center(child: CircularProgressIndicator(color: cs.primary));
        }

        final userData = userSnap.data!.data() as Map<String, dynamic>?;
        final isFamily = userData?['isFamily'] ?? false;
        final familyMembers = List<Map<String, dynamic>>.from(
          userData?['familyMembers'] ?? [],
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: cs.primary.withValues(alpha: 0.25),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  "Did you receive today's instruction?",
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              _buildToggle(label: userData?['name'] ?? 'Me', docId: user.uid),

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
            ],
          ),
        );
      },
    );
  }
}
