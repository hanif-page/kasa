import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';

/// Whether the native browser Google Identity Services button is available.
bool get isGoogleWebButtonSupported => true;

@JS('kasaGoogleButton.mount')
external JSObject _mountGoogleButton(
  JSString clientId,
  JSBoolean isDark,
  JSFunction onToken,
  JSFunction onError,
);

/// Renders Google's official Identity Services Sign-In button inside Flutter Web
/// and emits the verified OIDC `id_token` (`credential`) directly to Kasa.
class GoogleWebSignInButton extends StatefulWidget {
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
  State<GoogleWebSignInButton> createState() => _GoogleWebSignInButtonState();
}

class _GoogleWebSignInButtonState extends State<GoogleWebSignInButton> {
  static int _nextViewId = 0;
  late String _viewType;

  @override
  void initState() {
    super.initState();
    _registerView();
  }

  @override
  void didUpdateWidget(covariant GoogleWebSignInButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clientId != widget.clientId ||
        oldWidget.isDark != widget.isDark) {
      _registerView();
    }
  }

  void _registerView() {
    _viewType = 'kasa-google-signin-${_nextViewId++}';
    final clientId = widget.clientId;
    final isDark = widget.isDark;

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      return _mountGoogleButton(
        clientId.toJS,
        isDark.toJS,
        ((JSString credential) {
          if (mounted) {
            widget.onIdToken(credential.toDart);
          }
        }).toJS,
        ((JSString message) {
          if (mounted) {
            widget.onError(message.toDart);
          }
        }).toJS,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: HtmlElementView(
        key: ValueKey(_viewType),
        viewType: _viewType,
      ),
    );
  }
}
