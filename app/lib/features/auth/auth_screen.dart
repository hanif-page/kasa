import 'package:flutter/material.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/features/auth/google_web_button.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Minimalist sign-in screen supporting Google OIDC and optional local dev auth.
///
/// Adapts between a stacked mobile layout (P01) and a split hero/form desktop
/// layout (D01).
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _emailController = TextEditingController();
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _didWarmUp = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didWarmUp) {
      _didWarmUp = true;
      KasaScope.read(context).warmUpBackend();
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submitDevSignIn(KasaController controller) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await controller.signInWithDev(
      email: _emailController.text,
      displayName: _nameController.text,
    );
  }

  void _handleGoogleSignIn(BuildContext context, KasaController controller) {
    final colors = KasaColors.of(context);
    if (controller.googleWebClientId.trim().isEmpty) {
      showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Google Sign-In Setup Required'),
            content: Text(
              'Pass your Google Web Client ID at build/run time:\n\n'
              'flutter run --dart-define=GOOGLE_WEB_CLIENT_ID=<your-client-id>',
              style: KasaTypography.rowTitle.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w400,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
      return;
    }

    final tokenController = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Verify Google ID Token'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste a Google OIDC id_token issued for the configured Web Client ID to sign in via the Kasa backend.',
                style: KasaTypography.timestamp.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: KasaSpacing.md),
              TextField(
                controller: tokenController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Google ID Token',
                  hintText: 'eyJhbGciOiJSUzI1NiIs...',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final token = tokenController.text.trim();
                Navigator.of(dialogContext).pop();
                if (token.isNotEmpty) {
                  await controller.signInWithGoogleIdToken(token);
                }
              },
              child: const Text('Sign In'),
            ),
          ],
        );
      },
    ).whenComplete(tokenController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isSplit = constraints.maxWidth >= 960;
            if (isSplit) {
              return Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: _HeroPanel(colors: colors),
                  ),
                  Expanded(
                    flex: 6,
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(KasaSpacing.xxxl),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: _buildFormCard(context, controller, colors),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(KasaSpacing.xl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _CompactBrandHeader(colors: colors),
                      const SizedBox(height: KasaSpacing.xxl),
                      _buildFormCard(context, controller, colors),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFormCard(
    BuildContext context,
    KasaController controller,
    KasaColors colors,
  ) {
    final isBusy = controller.isBusyAuth;
    final authError = controller.authError;

    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Sign in to Kasa',
                  style: KasaTypography.sectionTitle.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: Theme.of(context).brightness == Brightness.dark
                    ? 'Switch to light mode'
                    : 'Switch to dark mode',
                onPressed: () => controller.toggleThemeMode(
                  currentBrightness: Theme.of(context).brightness,
                ),
                icon: Icon(
                  Theme.of(context).brightness == Brightness.dark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: KasaSpacing.xs),
          Text(
            'Your personal ledger lives locally first and syncs quietly when online.',
            style: KasaTypography.rowTitle.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: KasaSpacing.xl),
          if (isGoogleWebButtonSupported &&
              controller.googleWebClientId.trim().isNotEmpty)
            IgnorePointer(
              ignoring: isBusy,
              child: Opacity(
                opacity: isBusy ? 0.6 : 1,
                child: GoogleWebSignInButton(
                  clientId: controller.googleWebClientId.trim(),
                  isDark: Theme.of(context).brightness == Brightness.dark,
                  onIdToken: (idToken) async {
                    controller.setAuthError(null);
                    await controller.signInWithGoogleIdToken(idToken);
                  },
                  onError: (message) => controller.setAuthError(message),
                ),
              ),
            )
          else
            OutlinedButton.icon(
              key: const Key('auth_google_button'),
              onPressed: isBusy
                  ? null
                  : () => _handleGoogleSignIn(context, controller),
              icon: const Icon(Icons.account_circle_outlined, size: 20),
              label: const Text('Continue with Google'),
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(vertical: KasaSpacing.md + 2),
                side: BorderSide(color: colors.border),
                foregroundColor: colors.textPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: KasaRadii.smAll,
                ),
              ),
            ),
          if (authError != null) ...[
            const SizedBox(height: KasaSpacing.lg),
            Container(
              key: const Key('auth_error_banner'),
              padding: const EdgeInsets.all(KasaSpacing.md),
              decoration: BoxDecoration(
                color: colors.bgExpense,
                borderRadius: KasaRadii.smAll,
                border: Border.all(
                  color: colors.expense.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: colors.expense,
                  ),
                  const SizedBox(width: KasaSpacing.sm),
                  Expanded(
                    child: Text(
                      authError,
                      style: KasaTypography.timestamp.copyWith(
                        color: colors.expense,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (controller.devAuthEnabled) ...[
            const SizedBox(height: KasaSpacing.xl),
            Row(
              children: [
                Expanded(child: Divider(color: colors.border, height: 1)),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: KasaSpacing.md),
                  child: Text(
                    'LOCAL DEV SIGN-IN',
                    style: KasaTypography.statusLabel.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ),
                Expanded(child: Divider(color: colors.border, height: 1)),
              ],
            ),
            const SizedBox(height: KasaSpacing.lg),
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: const Key('auth_dev_email_field'),
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    enabled: !isBusy,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      hintText: 'you@example.com',
                    ),
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty || !trimmed.contains('@')) {
                        return 'Enter a valid email address.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: KasaSpacing.md),
                  TextFormField(
                    key: const Key('auth_dev_name_field'),
                    controller: _nameController,
                    textInputAction: TextInputAction.done,
                    enabled: !isBusy,
                    onFieldSubmitted: (_) => _submitDevSignIn(controller),
                    decoration: const InputDecoration(
                      labelText: 'Display name (optional)',
                      hintText: 'Personal workspace',
                    ),
                  ),
                  const SizedBox(height: KasaSpacing.lg),
                  FilledButton(
                    key: const Key('auth_dev_submit_button'),
                    onPressed:
                        isBusy ? null : () => _submitDevSignIn(controller),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        vertical: KasaSpacing.md + 2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: KasaRadii.smAll,
                      ),
                    ),
                    child: isBusy
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.brandOnPrimary,
                            ),
                          )
                        : const Text('Sign in (Dev)'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: KasaSpacing.xl),
          Text(
            'Single-user private workspace. No shared accounts or ads.',
            textAlign: TextAlign.center,
            style: KasaTypography.timestamp.copyWith(
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactBrandHeader extends StatelessWidget {
  const _CompactBrandHeader({required this.colors});

  final KasaColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const KasaBrandMark(size: 44),
        const SizedBox(height: KasaSpacing.md),
        Text(
          'Kasa',
          style: KasaTypography.displayAmount.copyWith(
            fontSize: 28,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: KasaSpacing.xs),
        Text(
          'Calm, local-first personal finance.',
          style: KasaTypography.rowTitle.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

class _HeroPanel extends StatelessWidget {
  const _HeroPanel({required this.colors});

  final KasaColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(KasaSpacing.lg),
      padding: const EdgeInsets.all(KasaSpacing.xxxl + KasaSpacing.lg),
      decoration: BoxDecoration(
        color: colors.brandHero,
        borderRadius: KasaRadii.lgAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const KasaBrandMark(size: 36, onDark: true),
              const SizedBox(width: KasaSpacing.md),
              Text(
                'Kasa',
                style: KasaTypography.sectionTitle.copyWith(
                  color: colors.brandHeroInk,
                  fontSize: 22,
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            'Clarity for every\nRupiah you hold.',
            style: KasaTypography.displayAmount.copyWith(
              color: colors.brandHeroInk,
              fontSize: 38,
              height: 1.12,
            ),
          ),
          const SizedBox(height: KasaSpacing.lg),
          Text(
            'Instant local-first tracking across phone, tablet, and web with exact integer math.',
            style: KasaTypography.rowTitle.copyWith(
              color: colors.brandHeroMuted,
              fontWeight: FontWeight.w400,
              fontSize: 15,
              height: 1.5,
            ),
          ),
          const SizedBox(height: KasaSpacing.xxl),
          _HeroFeatureLine(
            colors: colors,
            icon: Icons.bolt_rounded,
            label: 'Reads directly from on-device SQLite — zero waiting',
          ),
          const SizedBox(height: KasaSpacing.md),
          _HeroFeatureLine(
            colors: colors,
            icon: Icons.swap_horiz_rounded,
            label: 'Atomic transfers excluded from income & expense KPIs',
          ),
          const SizedBox(height: KasaSpacing.md),
          _HeroFeatureLine(
            colors: colors,
            icon: Icons.visibility_off_outlined,
            label: 'One-tap Privacy Mode across every balance and chart',
          ),
          const Spacer(),
          Text(
            'Personal workspace · Strictly isolated per account',
            style: KasaTypography.timestamp.copyWith(
              color: colors.brandHeroMuted.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroFeatureLine extends StatelessWidget {
  const _HeroFeatureLine({
    required this.colors,
    required this.icon,
    required this.label,
  });

  final KasaColors colors;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: colors.brandAccent.withValues(alpha: 0.18),
            borderRadius: KasaRadii.smAll,
          ),
          child: Icon(icon, size: 16, color: colors.brandHeroInk),
        ),
        const SizedBox(width: KasaSpacing.md),
        Expanded(
          child: Text(
            label,
            style: KasaTypography.rowTitle.copyWith(
              color: colors.brandHeroInk,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}
