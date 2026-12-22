import 'package:flutter/widgets.dart';

/// Whether the native browser Google Identity Services button is available.
bool get isGoogleWebButtonSupported => false;

/// Non-web stub — mobile/desktop/tests use the fallback button in [AuthScreen].
class GoogleWebSignInButton extends StatelessWidget {
  const GoogleWebSignInButton({
    super.key,
    required this.clientId,
    required this.isDark,
    required this.onIdToken,
    required this.onError,
  });

  final String clientId;
  final bool isDark;
  final ValueChanged<String> onIdToken;
  final ValueChanged<String> onError;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
