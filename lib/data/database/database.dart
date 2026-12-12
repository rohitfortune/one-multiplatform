import 'package:drift/drift.dart';
import 'connection/connection.dart' as impl;
import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(tables: [Passwords, SecureNotes, OfflineFiles, PaymentCards])
class AppDatabase extends _$AppDatabase {
  AppDatabase({QueryExecutor? e, String? hexKey})
      : super(e ?? impl.openConnection(hexKey));

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 5) {
          try {
            // Rename the old vault_items table to passwords first, so subsequent schema additions
            // (like from < 4) can reference the 'passwords' table correctly.
            await customStatement(
              'ALTER TABLE vault_items RENAME TO passwords;',
            );
          } catch (e) {
            // Ignore if vault_items doesn't exist
          }
        }

        if (from < 2) {
          await m.createTable(offlineFiles);
        }
        if (from < 3) {
          await m.createTable(paymentCards);
        }
        if (from < 4) {
          try {
            await m.addColumn(passwords, passwords.isDeleted);
          } catch (_) {}
          try {
            await m.addColumn(secureNotes, secureNotes.isDeleted);
          } catch (_) {}
          if (from >= 3) {
            try {
              await m.addColumn(paymentCards, paymentCards.isDeleted);
            } catch (_) {}
          }
        }
      },
    );
  }

  Future<void> clearAllData() async {
    await delete(passwords).go();
    await delete(secureNotes).go();
    await delete(offlineFiles).go();
    await delete(paymentCards).go();
  }
}
