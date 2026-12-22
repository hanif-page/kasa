import 'package:flutter/material.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/features/auth/app_lock_screen.dart';
import 'package:kasa_app/features/auth/auth_screen.dart';
import 'package:kasa_app/features/shell/adaptive_shell.dart';
import 'package:kasa_app/theme/theme.dart';

/// Root widget configuring Kasa themes, scope, auth gate, and adaptive shell.
class KasaApp extends StatelessWidget {
  const KasaApp({
    super.key,
    required this.controller,
  });

  final KasaController controller;

  @override
  Widget build(BuildContext context) {
    return KasaScope(
      controller: controller,
      child: Builder(
        builder: (context) {
          final appController = KasaScope.of(context);
          return MaterialApp(
            title: 'Kasa',
            debugShowCheckedModeBanner: false,
            theme: KasaTheme.light(),
            darkTheme: KasaTheme.dark(),
            themeMode: appController.themeMode,
            home: const _KasaRootGate(),
          );
        },
      ),
    );
  }
}

class _KasaRootGate extends StatelessWidget {
  const _KasaRootGate();

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    if (!controller.isInitialized) {
      return Scaffold(
        backgroundColor: KasaColors.of(context).canvas,
      );
    }
    if (!controller.isSignedIn) {
      return const AuthScreen();
    }
    if (controller.isAppLocked) {
      return const AppLockScreen();
    }
    return const AdaptiveShell();
  }
}
