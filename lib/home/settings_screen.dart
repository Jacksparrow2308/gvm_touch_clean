import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final nameController = TextEditingController();
  final passwordController = TextEditingController();
  final memberNameCtrl = TextEditingController();

  bool loadingName = false;
  bool loadingPassword = false;
  bool isFamily = false;
  List<Map<String, dynamic>> familyMembers = [];

  final user = FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    if (user == null) return;

    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user!.uid)
        .get();

    if (doc.exists) {
      final data = doc.data()!;
      nameController.text = data['name'] ?? '';
      setState(() {
        isFamily = data['isFamily'] ?? false;
        familyMembers = List<Map<String, dynamic>>.from(
          data['familyMembers'] ?? [],
        );
      });
    }
  }

  Future<void> updateName() async {
    if (user == null || nameController.text.trim().isEmpty) return;
    setState(() => loadingName = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(user!.uid).set({
        'name': nameController.text.trim(),
        'email': user!.email,
      }, SetOptions(merge: true));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Name updated")));
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Update failed")));
    } finally {
      setState(() => loadingName = false);
    }
  }

  Future<void> updatePassword() async {
    if (user == null || passwordController.text.trim().length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Min 6 characters required")),
      );
      return;
    }
    setState(() => loadingPassword = true);
    try {
      await user!.updatePassword(passwordController.text.trim());
      passwordController.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Password updated")));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Re-login required to change password")),
      );
    } finally {
      setState(() => loadingPassword = false);
    }
  }

  Future<void> _saveFamilySettings() async {
    if (user == null) return;
    await FirebaseFirestore.instance.collection('users').doc(user!.uid).set({
      'isFamily': isFamily,
      'familyMembers': familyMembers,
    }, SetOptions(merge: true));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text("Family settings saved")));
  }

  void _addMember() {
    final name = memberNameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() {
      familyMembers.add({
        'id': FirebaseFirestore.instance.collection('_').doc().id,
        'name': name,
      });
      memberNameCtrl.clear();
    });
  }

  void _removeMember(int index) {
    setState(() => familyMembers.removeAt(index));
  }

  @override
  void dispose() {
    nameController.dispose();
    passwordController.dispose();
    memberNameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text("Settings")),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── NAME ──────────────────────────────────────────────
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: "Name"),
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: loadingName ? null : updateName,
              child: loadingName
                  ? const CircularProgressIndicator()
                  : const Text("Update Name"),
            ),

            const SizedBox(height: 30),

            // ── PASSWORD ──────────────────────────────────────────
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: "New Password"),
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: loadingPassword ? null : updatePassword,
              child: loadingPassword
                  ? const CircularProgressIndicator()
                  : const Text("Update Password"),
            ),

            const SizedBox(height: 30),
            const Divider(),
            const SizedBox(height: 10),

            // ── FAMILY ACCOUNT ────────────────────────────────────
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Family Account',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: const Text(
                'Manage family members under your account',
                style: TextStyle(fontSize: 12),
              ),
              value: isFamily,
              onChanged: (val) => setState(() => isFamily = val),
            ),

            if (isFamily) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: memberNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Member Name',
                        hintText: 'e.g. John Jr.',
                      ),
                      onSubmitted: (_) => _addMember(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _addMember,
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ...familyMembers.asMap().entries.map((entry) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    child: Icon(Icons.person, size: 16),
                  ),
                  title: Text(entry.value['name']),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, color: AppColors.danger),
                    onPressed: () => _removeMember(entry.key),
                  ),
                );
              }),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: _saveFamilySettings,
                child: const Text("Save Family Settings"),
              ),
            ],

            if (!isFamily)
              ElevatedButton(
                onPressed: _saveFamilySettings,
                child: const Text("Save Family Settings"),
              ),
          ],
        ),
      ),
    );
  }
}
