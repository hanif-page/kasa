import 'package:uuid/uuid.dart';

/// Generates client-side time-ordered UUIDv7 primary keys for offline-first entities.
abstract final class KasaIds {
  static const Uuid _uuid = Uuid();

  /// Returns a newly generated RFC 9562 UUIDv7 string.
  static String newId() => _uuid.v7();
}
