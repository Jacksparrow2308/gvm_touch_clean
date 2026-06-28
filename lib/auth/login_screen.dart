import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rive/rive.dart';
import '../theme/app_theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final nameCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final confirmPassCtrl = TextEditingController();
  final memberNameCtrl = TextEditingController();
  final nameFocus = FocusNode();
  final emailFocus = FocusNode();
  final passFocus = FocusNode();
  final confirmPassFocus = FocusNode();

  SMIBool? _isChecking;
  SMIBool? _isHandsUp;
  SMINumber? _numLook;

  bool isLogin = true;
  bool loading = false;
  bool showPassword = false;
  bool showConfirmPassword = false;

  bool isFamilyAccount = false;
  List<String> familyMembers = [];

  @override
  void initState() {
    super.initState();
    nameCtrl.addListener(_syncTeddyWithFocus);
    emailCtrl.addListener(_syncTeddyWithFocus);
    passCtrl.addListener(_syncTeddyWithFocus);
    confirmPassCtrl.addListener(_syncTeddyWithFocus);
    nameFocus.addListener(_syncTeddyWithFocus);
    emailFocus.addListener(_syncTeddyWithFocus);
    passFocus.addListener(_syncTeddyWithFocus);
    confirmPassFocus.addListener(_syncTeddyWithFocus);
  }

  @override
  void dispose() {
    nameFocus.dispose();
    emailFocus.dispose();
    passFocus.dispose();
    confirmPassFocus.dispose();
    nameCtrl.dispose();
    emailCtrl.dispose();
    passCtrl.dispose();
    confirmPassCtrl.dispose();
    memberNameCtrl.dispose();
    super.dispose();
  }

  void _initTeddy(Artboard artboard) {
    final controller = StateMachineController.fromArtboard(
      artboard,
      'Login Machine',
    );
    if (controller == null) return;

    artboard.addController(controller);
    _isChecking = controller.getBoolInput('isChecking');
    _isHandsUp = controller.getBoolInput('isHandsUp');
    _numLook = controller.getNumberInput('numLook');
    _syncTeddyWithFocus();
  }

  void _syncTeddyWithFocus() {
    if (_isChecking == null || _isHandsUp == null || _numLook == null) return;

    if (passFocus.hasFocus) {
      _setTeddyPasswordMode(passCtrl.text, showPassword);
      return;
    }

    if (confirmPassFocus.hasFocus) {
      _setTeddyPasswordMode(confirmPassCtrl.text, showConfirmPassword);
      return;
    }

    final activeText = emailFocus.hasFocus
        ? emailCtrl.text
        : nameFocus.hasFocus
        ? nameCtrl.text
        : '';

    _isHandsUp!.value = false;
    _isChecking!.value = activeText.isNotEmpty;
    _numLook!.value = _lookValueFor(activeText);
  }

  void _setTeddyPasswordMode(String text, bool isVisible) {
    _isHandsUp!.value = !isVisible;
    _isChecking!.value = isVisible && text.isNotEmpty;
    _numLook!.value = _lookValueFor(text);
  }

  double _lookValueFor(String text) {
    return (text.length * 2.0).clamp(0.0, 100.0);
  }

  void _addMember() {
    final name = memberNameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() {
      familyMembers.add(name);
      memberNameCtrl.clear();
    });
  }

  void _removeMember(int index) {
    setState(() => familyMembers.removeAt(index));
  }

  Future<void> forgotPassword() async {
    final email = emailCtrl.text.trim();
    if (email.isEmpty) {
      _showMessage("Enter your email first");
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      _showMessage("Password reset link sent to your email");
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') {
        _showMessage("No account found with this email.");
      } else {
        _showMessage(e.message ?? "Error sending reset email");
      }
    }
  }

  Future<void> submit() async {
    final email = emailCtrl.text.trim();
    final password = passCtrl.text.trim();
    final confirmPassword = confirmPassCtrl.text.trim();
    final name = nameCtrl.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showMessage("Please fill all required fields");
      return;
    }

    if (!isLogin) {
      if (name.isEmpty) {
        _showMessage("Please enter your name");
        return;
      }
      if (password != confirmPassword) {
        _showMessage("Passwords do not match");
        return;
      }
    }

    setState(() => loading = true);

    try {
      if (isLogin) {
        final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );

        await cred.user!.reload();
        final freshUser = FirebaseAuth.instance.currentUser!;

        if (!freshUser.emailVerified) {
          _showMessage("Please verify your email before logging in.");
          await FirebaseAuth.instance.signOut();
          return;
        }

        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(freshUser.uid)
            .get();

        if (!doc.exists) {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(freshUser.uid)
              .set({
                'name': freshUser.displayName ?? name,
                'email': freshUser.email,
                'role': 'member',
                'createdAt': Timestamp.now(),
              });
        }
      } else {
        final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );

        await cred.user!.updateDisplayName(name);

        final List<Map<String, dynamic>> members = [];
        if (isFamilyAccount && familyMembers.isNotEmpty) {
          for (final memberName in familyMembers) {
            members.add({
              'id': FirebaseFirestore.instance.collection('_').doc().id,
              'name': memberName,
            });
          }
        }

        await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .set({
              'name': name,
              'email': email,
              'role': 'member',
              'createdAt': Timestamp.now(),
              'isFamily': isFamilyAccount,
              'familyMembers': members,
            });

        await cred.user!.sendEmailVerification();

        _showMessage(
          "Verification email sent. Please verify before logging in.",
        );

        await FirebaseAuth.instance.signOut();
        setState(() => isLogin = true);
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') {
        _showMessage("No account found with this email.");
      } else if (e.code == 'wrong-password') {
        _showMessage("Incorrect password.");
      } else if (e.code == 'email-already-in-use') {
        _showMessage("Email already registered.");
      } else {
        _showMessage(e.message ?? "Authentication error");
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    final loginFieldTheme = Theme.of(context).inputDecorationTheme.copyWith(
      filled: true,
      fillColor: AppColors.darkSurface.withValues(alpha: 0.62),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: TextStyle(color: AppColors.text.withValues(alpha: 0.85)),
      floatingLabelStyle: TextStyle(color: AppColors.primary),
      hintStyle: TextStyle(color: AppColors.text.withValues(alpha: 0.5)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(
          color: AppColors.primary.withValues(alpha: 0.16),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(
          color: AppColors.primary.withValues(alpha: 0.75),
          width: 1.2,
        ),
      ),
    );

    final loginInputTextStyle = TextStyle(color: AppColors.text);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(isLogin ? 'Login' : 'Create Account'),
        backgroundColor: Colors.transparent,
      ),
      body: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  // 1️⃣ BOTTOM: Card
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 100),
                    padding: const EdgeInsets.fromLTRB(18, 110, 18, 20),
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.1),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.shadowStrong.withValues(alpha: 0.2),
                          blurRadius: 30,
                          offset: const Offset(0, 18),
                        ),
                      ],
                    ),
                    child: Theme(
                      data: Theme.of(
                        context,
                      ).copyWith(inputDecorationTheme: loginFieldTheme),
                      child: Column(
                        children: [
                          if (!isLogin) ...[
                            TextField(
                              controller: nameCtrl,
                              focusNode: nameFocus,
                              style: loginInputTextStyle,
                              decoration: const InputDecoration(
                                labelText: 'Full Name',
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],

                          // email field placeholder space
                          const SizedBox(height: 56),
                          const SizedBox(height: 12),

                          TextField(
                            controller: passCtrl,
                            focusNode: passFocus,
                            obscureText: !showPassword,
                            style: loginInputTextStyle,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              suffixIcon: IconButton(
                                icon: Icon(
                                  showPassword
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                  color: AppColors.text.withValues(alpha: 0.7),
                                ),
                                onPressed: () {
                                  setState(() => showPassword = !showPassword);
                                  _syncTeddyWithFocus();
                                },
                              ),
                            ),
                          ),

                          if (isLogin)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: forgotPassword,
                                child: const Text("Forgot Password?"),
                              ),
                            ),

                          if (!isLogin) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: confirmPassCtrl,
                              focusNode: confirmPassFocus,
                              obscureText: !showConfirmPassword,
                              style: loginInputTextStyle,
                              decoration: InputDecoration(
                                labelText: 'Confirm Password',
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    showConfirmPassword
                                        ? Icons.visibility
                                        : Icons.visibility_off,
                                    color: AppColors.text.withValues(
                                      alpha: 0.7,
                                    ),
                                  ),
                                  onPressed: () {
                                    setState(
                                      () => showConfirmPassword =
                                          !showConfirmPassword,
                                    );
                                    _syncTeddyWithFocus();
                                  },
                                ),
                              ),
                            ),

                            const SizedBox(height: 18),
                            Divider(
                              color: AppColors.primary.withValues(alpha: 0.12),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Family Account',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              subtitle: const Text(
                                'Add family members under your account',
                                style: TextStyle(fontSize: 12),
                              ),
                              value: isFamilyAccount,
                              onChanged: (val) =>
                                  setState(() => isFamilyAccount = val),
                            ),

                            if (isFamilyAccount) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: memberNameCtrl,
                                      style: loginInputTextStyle,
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
                                  title: Text(entry.value),
                                  trailing: IconButton(
                                    icon: const Icon(
                                      Icons.close,
                                      color: AppColors.danger,
                                    ),
                                    onPressed: () => _removeMember(entry.key),
                                  ),
                                );
                              }),
                            ],
                            Divider(
                              color: AppColors.primary.withValues(alpha: 0.12),
                            ),
                          ],

                          const SizedBox(height: 18),

                          loading
                              ? const CircularProgressIndicator()
                              : SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton(
                                    onPressed: submit,
                                    child: Text(
                                      isLogin ? 'Login' : 'Create Account',
                                    ),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  ),

                  // 2️⃣ MIDDLE: Panda
                  Positioned(
                    top: -10,
                    left: 0,
                    right: 0,
                    child: SizedBox(
                      height: 220,
                      child: RiveAnimation.asset(
                        'assets/animations/login-teddy.riv',
                        fit: BoxFit.contain,
                        onInit: _initTeddy,
                      ),
                    ),
                  ),

                  // 3️⃣ TOP: Email input — on top of panda
                  Positioned(
                    top: isLogin
                        ? 210
                        : 278, // ✅ fixed: pushed down in signup mode to avoid overlap with name field
                    left: 18,
                    right: 18,
                    child: Theme(
                      data: Theme.of(
                        context,
                      ).copyWith(inputDecorationTheme: loginFieldTheme),
                      child: TextField(
                        controller: emailCtrl,
                        focusNode: emailFocus,
                        style: loginInputTextStyle,
                        decoration: const InputDecoration(labelText: 'Email'),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 30),
              const Divider(),
              const SizedBox(height: 10),

              Text(
                isLogin ? 'New member?' : 'Already have an account?',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 10),

              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.surface,
                ),
                onPressed: () {
                  setState(() {
                    isLogin = !isLogin;
                    isFamilyAccount = false;
                    familyMembers.clear();
                  });
                },
                child: Text(
                  isLogin ? 'Create Account' : 'Back to Login',
                  style: const TextStyle(color: AppColors.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
