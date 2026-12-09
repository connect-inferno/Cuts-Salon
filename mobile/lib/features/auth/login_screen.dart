import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../firebase/salon_auth.dart';
import '../../theme.dart';
import '../../widgets/app_dialog.dart';
import '../legal/legal_pages.dart';
import 'auth_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}


class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  // Empty, not pre-filled: this same build ships to every salon, so the
  // cuts-salon test account that used to sit here was visible to real
  // customers - along with the demo password the submit handler fell back to.
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  // Safari caps script-writable storage at 7 days without a visit, so a
  // stylist who doesn't open the app for a week gets signed out. Nothing in
  // a serverless app can extend that - but adding the app to the Home Screen
  // takes it out of the cap entirely, so tell them once, on the screen where
  // it matters.
  bool get _showSafariTip =>
      kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void initState() {
    super.initState();
    // Saves re-typing after a session expires. Cleared on explicit logout,
    // so this only ever pre-fills for someone who didn't choose to sign out.
    SalonAuth.lastSignedInEmail().then((email) {
      if (!mounted || email == null || email.isEmpty) return;
      if (_emailController.text.isNotEmpty) return;
      setState(() => _emailController.text = email);
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showForgotPasswordDialog() {
    final email = TextEditingController(text: _emailController.text.trim());
    bool sending = false;
    String? error;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.envelopeSimple,
          title: 'Reset your password',
          subtitle: "We'll email you a link to choose a new one",
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: appDialogFieldDecoration(label: 'Your sign-in email', icon: PhosphorIconsRegular.envelopeSimple),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: const TextStyle(fontSize: 12.5, color: AppTheme.accentRed)),
              ],
            ],
          ),
          actions: AppDialogActions(
            submitLabel: 'Send link',
            submitting: sending,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              final value = email.text.trim();
              if (!value.contains('@') || !value.contains('.')) {
                setDialogState(() => error = 'Enter the email you sign in with.');
                return;
              }
              setDialogState(() {
                sending = true;
                error = null;
              });
              try {
                await SalonAuth.sendResetEmailForLogin(value);
                if (ctx.mounted) Navigator.pop(ctx);
                // The same words whether or not the account exists, so this
                // can't be used to find out who has one.
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('If $value has an account, a reset link is on its way. Check spam if it doesn\'t arrive.'),
                    behavior: SnackBarBehavior.floating,
                    duration: const Duration(seconds: 6),
                  ));
                }
              } catch (e) {
                setDialogState(() {
                  sending = false;
                  error = e.toString();
                });
              }
            },
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      ref.read(authControllerProvider.notifier).login(
            _emailController.text.trim(),
            _passwordController.text,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);

    ref.listen(authControllerProvider, (previous, next) {
      if (next.error != null && next.error != previous?.error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.error ?? 'Authentication failed'),
            backgroundColor: AppTheme.accentRed,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    });

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 22.0, vertical: 24.0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Plain page, as the design has it: wordmark, a big
                      // greeting, two filled fields and one button.
                      const Text('Stylux',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue, letterSpacing: -0.3)),
                      const SizedBox(height: 72),
                      const Text('Welcome back',
                          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppTheme.slateDark, letterSpacing: -0.8)),
                      const SizedBox(height: 4),
                      const Text('Sign in to your salon', style: TextStyle(fontSize: 14, color: AppTheme.slateLight)),
                      const SizedBox(height: 28),
                      Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _label('Email'),
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              style: const TextStyle(fontSize: 15, color: AppTheme.slateDark),
                              decoration: _field('you@yoursalon.com'),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Please enter your email';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            _label('Password'),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              style: const TextStyle(fontSize: 15, color: AppTheme.slateDark),
                              decoration: _field('Enter your password').copyWith(
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                                  icon: Icon(
                                    _obscurePassword ? PhosphorIconsRegular.eyeSlash : PhosphorIconsRegular.eye,
                                    size: 19,
                                    color: AppTheme.slateLight,
                                  ),
                                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                ),
                              ),
                              onFieldSubmitted: (_) => state.isLoading ? null : _submit(),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter your password';
                                }
                                return null;
                              },
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              // Sends a real reset link.
                              child: TextButton(
                                onPressed: _showForgotPasswordDialog,
                                child: const Text('Forgot password?'),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 52,
                              child: ElevatedButton(
                                onPressed: state.isLoading ? null : _submit,
                                child: state.isLoading
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                      )
                                    : const Text('Sign in'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 48),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(PhosphorIconsRegular.lockSimple, size: 14, color: AppTheme.slateLight),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text("Your salon's data stays in its own private space",
                                style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Readable before signing in, as app stores expect.
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TextButton(
                            onPressed: () => openPrivacyPolicy(context),
                            child: const Text('Privacy policy', style: TextStyle(fontSize: 12.5)),
                          ),
                          const Text('·', style: TextStyle(color: AppTheme.textMuted)),
                          TextButton(
                            onPressed: () => openDisclaimer(context),
                            child: const Text('Disclaimer', style: TextStyle(fontSize: 12.5)),
                          ),
                        ],
                      ),

                      if (_showSafariTip) ...[
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            color: AppTheme.bgSubtle,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.borderSubtle),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(PhosphorIconsRegular.info, size: 15, color: AppTheme.slateLight),
                              const SizedBox(width: 9),
                              Expanded(
                                child: RichText(
                                  text: const TextSpan(
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.45,
                                      fontWeight: FontWeight.w500,
                                      color: AppTheme.slateLight,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: 'Using Safari? ',
                                        style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.slateMedium),
                                      ),
                                      TextSpan(
                                        text: 'Add Stylux to your Home Screen to stay signed in. '
                                            'Otherwise Safari ends the session after about a week without opening it.',
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
      );

  static InputDecoration _field(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 14),
        filled: true,
        fillColor: AppTheme.bgMuted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
        ),
      );
}
