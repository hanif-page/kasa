import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

QueryExecutor openConnection() {
  return LazyDatabase(() async {
    final result = await WasmDatabase.open(
      databaseName: 'kasa_db',
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.js'),
    );
    return result.resolvedExecutor;
  });
}

QueryExecutor openInMemoryConnection() {
  throw UnsupportedError(
    'NativeDatabase.memory() is unavailable on Web; pass an explicit WasmDatabase executor.',
  );
}
