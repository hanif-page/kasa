import 'package:drift/drift.dart';

QueryExecutor openConnection() {
  throw UnsupportedError(
    'No Drift database connection implementation is available for this platform.',
  );
}

QueryExecutor openInMemoryConnection() {
  throw UnsupportedError(
    'No in-memory Drift database implementation is available for this platform.',
  );
}
