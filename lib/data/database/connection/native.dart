import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

QueryExecutor openConnection([String? hexKey]) {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'secure_vault.sqlite'));

    return NativeDatabase(
      file,
      setup: (rawDb) {
        rawDb.execute('PRAGMA cipher_memory_security = ON;');
        if (hexKey != null && hexKey.isNotEmpty) {
          rawDb.execute("PRAGMA key = \"x'$hexKey'\";");
        }
      },
    );
  });
}

Future<void> deleteDatabaseFiles() async {
  try {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'secure_vault.sqlite'));
    final walFile = File(p.join(dbFolder.path, 'secure_vault.sqlite-wal'));
    final shmFile = File(p.join(dbFolder.path, 'secure_vault.sqlite-shm'));

    if (await file.exists()) await file.delete();
    if (await walFile.exists()) await walFile.delete();
    if (await shmFile.exists()) await shmFile.delete();
  } catch (e) {
    // Ignore deletion errors on reset
  }
}
