import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets.dart';
import 'intro_video.dart';

/// Sign in, or make a new account.
class AuthScreen extends StatefulWidget {
  final AppModel app;
  const AuthScreen(this.app, {super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  bool creating = false;
  bool hidden = true;
  bool busy = false;
  Role role = Role.rider; // when creating an account
  String? error;

  @override
  void dispose() {
    for (final c in [name, email, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    // Let the spinner appear before the password is hashed.
    await Future.delayed(const Duration(milliseconds: 50));
    final problem = await action();
    if (!mounted) return;
    setState(() {
      busy = false;
      error = problem;
    });
  }

  void _submit() {
    if (!form.currentState!.validate()) return;
    _run(
      () => creating
          ? widget.app.accounts.register(name.text, email.text, password.text, role: role)
          : widget.app.accounts.signIn(email.text, password.text),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    String? Function(String)? check,
    bool secret = false,
    TextInputType? keyboard,
    bool last = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      obscureText: secret && hidden,
      keyboardType: keyboard,
      autocorrect: false,
      enableSuggestions: !secret,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => _submit() : null,
      validator: (v) => check?.call(v ?? ''),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        errorMaxLines: 2,
        suffixIcon: secret
            ? IconButton(
                tooltip: hidden ? 'Show password' : 'Hide password',
                icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => hidden = !hidden),
              )
            : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: lightBars,
    // Back leaves the sign-up form instead of closing the app.
    child: PopScope(
      canPop: !creating,
      onPopInvokedWithResult: (closed, _) {
        if (!closed && !busy) _switch();
      },
      child: _page(),
    ),
  );

  /// Between signing in and making an account.
  void _switch() => setState(() {
    creating = !creating;
    error = null;
    form.currentState?.reset();
  });

  Widget _page() => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: form,
              // Errors disappear as soon as the field is put right.
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!creating)
                    const Center(
                      child: IntroVideo(fallback: Art('welcome.png', size: 180, fallback: Logo())),
                    ),
                  const SizedBox(height: 14),
                  const Text(
                    'RouteWatch',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 24),
                  if (creating) ...[
                    SegmentedButton<Role>(
                      segments: [for (final r in Role.values) ButtonSegment(value: r, label: Text(r.label))],
                      selected: {role},
                      showSelectedIcon: false,
                      onSelectionChanged: (choice) => setState(() => role = choice.first),
                    ),
                    const SizedBox(height: 16),
                  ],
                    if (creating) _field(name, 'Name', Icons.person_outline, check: Accounts.checkName),
                    _field(
                      email,
                      'Email',
                      Icons.mail_outline,
                      check: Accounts.checkEmail,
                      keyboard: TextInputType.emailAddress,
                    ),
                    _field(
                      password,
                      'Password',
                      Icons.lock_outline,
                      // Only a new password has rules; an old one is simply right or wrong.
                      check: creating ? Accounts.checkPassword : (v) => v.isEmpty ? 'Enter your password' : null,
                      secret: true,
                      last: true,
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          error!,
                          style: const TextStyle(color: bad),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    FilledButton(
                      onPressed: busy ? null : _submit,
                      child: busy
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(creating ? 'Create account' : 'Sign in'),
                    ),
                  TextButton(
                    onPressed: busy ? null : _switch,
                    child: Text(creating ? 'I already have an account' : 'New here? Create an account'),
                  ),
                  if (!creating) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final r in Role.values)
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => _run(() async {
                                    await widget.app.useDemo(r);
                                    return null;
                                  }),
                            child: Text('Demo ${r.label.toLowerCase()}'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
