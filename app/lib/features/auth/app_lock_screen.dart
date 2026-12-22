import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';
import 'package:local_auth/local_auth.dart';

/// Biometric / PIN app lock gate matching P02 and Tablet App Lock designs.
///
/// Gracefully degrades on Web and unsupported platforms with a clear fallback
/// unlock button so users are never permanently trapped.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({
    super.key,
    this.autoPrompt = true,
  });

  final bool autoPrompt;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _isAuthenticating = false;
  bool _biometricsUnavailable = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    if (widget.autoPrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final controller = KasaScope.read(context);
        if (!controller.isWeb) {
          _authenticateWithBiometrics();
        }
      });
    }
  }

  Future<void> _authenticateWithBiometrics() async {
    final controller = KasaScope.read(context);
    if (controller.isWeb) {
      setState(() {
        _biometricsUnavailable = true;
        _statusMessage =
            'Biometric unlock is available on iOS and Android. Use the fallback button below on web.';
      });
      return;
    }

    setState(() {
      _isAuthenticating = true;
      _statusMessage = null;
    });

    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      if (!canCheck && !isSupported) {
        if (!mounted) return;
        setState(() {
          _biometricsUnavailable = true;
          _statusMessage =
              'Device biometrics are not configured. Use the fallback button to unlock.';
        });
        return;
      }

      final didAuthenticate = await _localAuth.authenticate(
        localizedReason: 'Unlock your private Kasa workspace',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      if (!mounted) return;
      if (didAuthenticate) {
        controller.unlockApp();
      } else {
        setState(() {
          _statusMessage = 'Authentication cancelled. Try again to unlock.';
        });
      }
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _biometricsUnavailable = true;
        _statusMessage =
            'Biometric plugin is unavailable on this platform. Use the fallback button to unlock.';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _biometricsUnavailable = true;
        _statusMessage = error.message ??
            'Biometric verification failed. Use the fallback button to unlock.';
      });
    } finally {
      if (mounted) {
        setState(() => _isAuthenticating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final isWebOrUnavailable = controller.isWeb || _biometricsUnavailable;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(KasaSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: KasaCard(
                padding: const EdgeInsets.all(KasaSpacing.xxxl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: KasaBrandMark(size: 48)),
                    const SizedBox(height: KasaSpacing.xl),
                    Text(
                      'Kasa is locked',
                      textAlign: TextAlign.center,
                      style: KasaTypography.sectionTitle.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: KasaSpacing.sm),
                    Text(
                      controller.currentUser?.email ??
                          'Verify your identity to view balances and transactions.',
                      textAlign: TextAlign.center,
                      style: KasaTypography.rowTitle.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: KasaSpacing.xxl),
                    Center(
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: colors.bgAccent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.brandAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(
                          isWebOrUnavailable
                              ? Icons.lock_outline_rounded
                              : Icons.fingerprint_rounded,
                          size: 32,
                          color: colors.income,
                        ),
                      ),
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: KasaSpacing.lg),
                      Text(
                        _statusMessage!,
                        textAlign: TextAlign.center,
                        style: KasaTypography.timestamp.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: KasaSpacing.xxl),
                    if (!controller.isWeb)
                      FilledButton.icon(
                        key: const Key('app_lock_biometric_button'),
                        onPressed: _isAuthenticating
                            ? null
                            : _authenticateWithBiometrics,
                        icon: const Icon(Icons.fingerprint_rounded, size: 20),
                        label: const Text('Unlock with Biometrics'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: KasaSpacing.md + 2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: KasaRadii.smAll,
                          ),
                        ),
                      ),
                    if (!controller.isWeb)
                      const SizedBox(height: KasaSpacing.md),
                    OutlinedButton.icon(
                      key: const Key('app_lock_fallback_unlock_button'),
                      onPressed: controller.unlockApp,
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text(
                        controller.isWeb
                            ? 'Unlock Workspace'
                            : 'Unlock with Device Fallback',
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: KasaSpacing.md + 2,
                        ),
                        side: BorderSide(color: colors.border),
                        foregroundColor: colors.textPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: KasaRadii.smAll,
                        ),
                      ),
                    ),
                    const SizedBox(height: KasaSpacing.md),
                    TextButton(
                      onPressed: controller.signOut,
                      child: Text(
                        'Sign out',
                        style: KasaTypography.rowTitle.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
