import 'package:flutter/widgets.dart';
import 'package:kasa_app/app/kasa_controller.dart';

/// InheritedNotifier exposing [KasaController] to the widget tree.
class KasaScope extends InheritedNotifier<KasaController> {
  const KasaScope({
    super.key,
    required KasaController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Subscribes the calling widget to [KasaController] notifications.
  static KasaController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<KasaScope>();
    assert(scope != null, 'No KasaScope found in widget tree.');
    return scope!.notifier!;
  }

  /// Reads the [KasaController] without subscribing to rebuilds.
  static KasaController read(BuildContext context) {
    final element =
        context.getElementForInheritedWidgetOfExactType<KasaScope>();
    assert(element != null, 'No KasaScope found in widget tree.');
    return (element!.widget as KasaScope).notifier!;
  }
}
