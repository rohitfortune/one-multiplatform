import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart';

QueryExecutor openConnection([String? hexKey]) {
  return DatabaseConnection.delayed(
    Future(() async {
      final result = await WasmDatabase.open(
        databaseName: 'secure_vault_web',
        sqlite3Uri: Uri.parse('sqlite3.wasm'),
        driftWorkerUri: Uri.parse('drift_worker.js'),
      );

      if (result.missingFeatures.isNotEmpty) {
        debugPrint('Using less ideal Wasm setup: ${result.missingFeatures}');
      }

      return result.resolvedExecutor;
    }),
  );
}

Future<void> deleteDatabaseFiles() async {}
