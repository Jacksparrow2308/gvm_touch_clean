import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:path_provider/path_provider.dart';
import 'recorder_view.dart';
import '../theme/app_theme.dart';
import 'recorded_list_view.dart';

class RecorderHomeView extends StatefulWidget {
  const RecorderHomeView({super.key});

  @override
  State<RecorderHomeView> createState() => _RecorderHomeViewState();
}

class _RecorderHomeViewState extends State<RecorderHomeView> {
  bool _uploading = false;

  // "Send as" selection — null means parent (self)
  String? _selectedMemberId; // member's id from familyMembers array
  String? _selectedMemberName; // member's name

  String _fmtDuration(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // Stable per-recording cache location used when a recording's original
  // localPath no longer exists on this device (fresh install, cleared
  // storage, new device, etc.) and it has to be redownloaded from Storage.
  Future<File> _cacheFileFor(String docId) async {
    final dir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory('${dir.path}/voice_cache');
    if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
    return File('${cacheDir.path}/$docId.m4a');
  }

  Future<void> _onRecordSaved(String path, Duration duration) async {
    setState(() => _uploading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('Not logged in');

      final docRef = FirebaseFirestore.instance
          .collection('voice_recordings')
          .doc();

      final storageRef = FirebaseStorage.instance
          .ref()
          .child('voice_recordings')
          .child(user.uid)
          .child('${docRef.id}.m4a');

      final snapshot = await storageRef.putFile(File(path));
      final audioUrl = await snapshot.ref.getDownloadURL();

      // Determine sender name
      String senderName;
      if (_selectedMemberId != null && _selectedMemberName != null) {
        senderName = _selectedMemberName!;
      } else {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        senderName = userDoc.data()?['name'] ?? 'Unknown';
      }

      await docRef.set({
        'recordingId': docRef.id,
        'userId': user.uid,
        'audioUrl': audioUrl,
        'localPath': path,
        'duration': _fmtDuration(duration),
        'durationSeconds': duration.inSeconds,
        'createdAt': FieldValue.serverTimestamp(),
        'isDone': false,
        'response': '',
        'senderName': senderName,
        'memberId': _selectedMemberId ?? user.uid,
      });
    } catch (e) {
      debugPrint('Upload error: $e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _toggleStatus(String docId, bool newValue) async {
    await FirebaseFirestore.instance
        .collection('voice_recordings')
        .doc(docId)
        .update({'isDone': newValue});
  }

  Future<void> _onDelete(String path) async {
    try {
      final user = FirebaseAuth.instance.currentUser;

      final query = await FirebaseFirestore.instance
          .collection('voice_recordings')
          .where('userId', isEqualTo: user?.uid)
          .where('localPath', isEqualTo: path)
          .limit(1)
          .get();

      for (final doc in query.docs) {
        final audioUrl = doc['audioUrl'];
        if (audioUrl != null) {
          try {
            await FirebaseStorage.instance.refFromURL(audioUrl).delete();
          } catch (_) {}
        }
        final cacheFile = await _cacheFileFor(doc.id);
        if (await cacheFile.exists()) await cacheFile.delete();
        await doc.reference.delete();
      }

      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('Delete error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user?.uid)
          .snapshots(),
      builder: (context, userSnap) {
        final userData = userSnap.data?.data() as Map<String, dynamic>?;
        final isFamily = userData?['isFamily'] == true;
        final familyMembers = List<Map<String, dynamic>>.from(
          userData?['familyMembers'] ?? [],
        );
        final parentName = userData?['name'] ?? 'Me';

        return Column(
          children: [
            // ── "Send as" dropdown (family only) ──────────────────
            if (isFamily && familyMembers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.recorderBg.withOpacity(0.85),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.recorderBorder.withOpacity(0.1),
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String?>(
                      isExpanded: true,
                      dropdownColor: AppColors.recorderBg,
                      value: _selectedMemberId,
                      hint: Text(
                        'Send as: $parentName (You)',
                        style: const TextStyle(color: AppColors.mutedText),
                      ),
                      items: [
                        // Parent option
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            '$parentName (You)',
                            style: const TextStyle(
                              color: AppColors.inverseText,
                            ),
                          ),
                        ),
                        // Family members
                        ...familyMembers.map(
                          (m) => DropdownMenuItem<String?>(
                            value: m['id'] as String,
                            child: Text(
                              m['name'] as String,
                              style: const TextStyle(
                                color: AppColors.inverseText,
                              ),
                            ),
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        setState(() {
                          _selectedMemberId = val;
                          _selectedMemberName = val == null
                              ? parentName
                              : familyMembers.firstWhere(
                                  (m) => m['id'] == val,
                                )['name'];
                        });
                      },
                    ),
                  ),
                ),
              ),

            // ── Recordings list ───────────────────────────────────
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('voice_recordings')
                    .where('userId', isEqualTo: user?.uid)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final records = snapshot.data!.docs.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    return {
                      'path': data['localPath'],
                      'audioUrl': data['audioUrl'],
                      'isDone': data['isDone'] ?? false,
                      'docId': doc.id,
                      'createdAt': data['createdAt'],
                      'response': data['response'] ?? '',
                      'senderName': data['senderName'] ?? '',
                    };
                  }).toList();

                  records.sort((a, b) {
                    final aTime =
                        (a['createdAt'] as Timestamp?)
                            ?.millisecondsSinceEpoch ??
                        0;
                    final bTime =
                        (b['createdAt'] as Timestamp?)
                            ?.millisecondsSinceEpoch ??
                        0;
                    return bTime.compareTo(aTime);
                  });

                  return RecordListView(
                    records: records,
                    onDelete: _onDelete,
                    onStatusToggle: _toggleStatus,
                  );
                },
              ),
            ),

            // ── Recorder ──────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.all(16),
              child: RecorderView(onSaved: _onRecordSaved),
            ),
          ],
        );
      },
    );
  }
}
