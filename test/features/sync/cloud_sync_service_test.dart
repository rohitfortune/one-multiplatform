import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:one/data/database/database.dart';

void main() {
  group('Database Models JSON Serialization', () {
    test('Password.fromJson handles missing isDeleted field from legacy backups gracefully when provided a default', () {
      final Map<String, dynamic> legacyJson = {
        'id': 'test-id',
        'type': 'login',
        'encryptedTitle': 'title',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        // isDeleted is intentionally omitted
      };

      // Simulating the fallback logic added to CloudSyncService.restoreFromCloud
      final map = Map<String, dynamic>.from(legacyJson);
      map['isDeleted'] ??= false;

      final password = Password.fromJson(map);
      
      expect(password.id, 'test-id');
      expect(password.isDeleted, false);
    });

    test('SecureNote and PaymentCard handle missing isDeleted field gracefully when provided a default', () {
      final Map<String, dynamic> legacyNoteJson = {
        'id': 'note-1',
        'encryptedTitle': 'enc-title',
        'encryptedContent': 'enc-content',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };
      final noteMap = Map<String, dynamic>.from(legacyNoteJson);
      noteMap['isDeleted'] ??= false;
      final note = SecureNote.fromJson(noteMap);
      expect(note.id, equals('note-1'));
      expect(note.isDeleted, isFalse);

      final Map<String, dynamic> legacyCardJson = {
        'id': 'card-1',
        'encryptedTitle': 'enc-card',
        'encryptedCardholderName': 'holder',
        'encryptedCardNumber': '1234',
        'encryptedExpiryDate': '12/28',
        'encryptedCvv': '123',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };
      final cardMap = Map<String, dynamic>.from(legacyCardJson);
      cardMap['isDeleted'] ??= false;
      final card = PaymentCard.fromJson(cardMap);
      expect(card.id, equals('card-1'));
      expect(card.isDeleted, isFalse);
    });

    test('Password.fromJson fails if isDeleted is completely omitted (verifying root cause of crash)', () {
      final Map<String, dynamic> legacyJson = {
        'id': 'test-id',
        'type': 'login',
        'encryptedTitle': 'title',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };

      // Without the fallback logic, the generated fromJson throws a TypeError because isDeleted is non-nullable.
      expect(() => Password.fromJson(legacyJson), throwsA(isA<TypeError>()));
    });
  });

  group('Cloud LWW Merge Determinism & Collision Resilience', () {
    test('Identical timestamp tie-breaking favors tombstone deletion', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      final now = DateTime.now();

      final localItem = Password(
        id: 'pwd-tie-1',
        type: 'login',
        encryptedTitle: 'Local Title',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );
      await db.into(db.passwords).insert(localItem);

      final remoteItem = Password(
        id: 'pwd-tie-1',
        type: 'login',
        encryptedTitle: 'Remote Title',
        createdAt: now,
        updatedAt: now,
        isDeleted: true, // Deleted remotely at exact same millisecond
      );

      // Execute LWW merge logic
      final local = (await db.select(db.passwords).get()).first;
      if (remoteItem.updatedAt.isAfter(local.updatedAt)) {
        await db.update(db.passwords).replace(remoteItem);
      } else if (remoteItem.updatedAt.isAtSameMomentAs(local.updatedAt)) {
        if (remoteItem.isDeleted && !local.isDeleted) {
          await db.update(db.passwords).replace(remoteItem);
        }
      }

      final merged = (await db.select(db.passwords).get()).first;
      expect(merged.isDeleted, isTrue);

      await db.close();
    });

    test('Duplicate remote items with same ID do not crash SQLite with PRIMARY KEY violation', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      final now = DateTime.now();

      final remoteDuplicate1 = Password(
        id: 'pwd-dup-1',
        type: 'login',
        encryptedTitle: 'Title 1',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );

      final remoteDuplicate2 = Password(
        id: 'pwd-dup-1',
        type: 'login',
        encryptedTitle: 'Title 2 Updated',
        createdAt: now,
        updatedAt: now.add(const Duration(seconds: 1)),
        isDeleted: false,
      );

      final remoteList = [remoteDuplicate1, remoteDuplicate2];

      await db.transaction(() async {
        final localPasswords = await db.select(db.passwords).get();
        final localPasswordMap = {for (var item in localPasswords) item.id: item};

        for (final remote in remoteList) {
          final local = localPasswordMap[remote.id];
          if (local == null) {
            await db.into(db.passwords).insertOnConflictUpdate(remote);
            localPasswordMap[remote.id] = remote;
          } else if (remote.updatedAt.isAfter(local.updatedAt)) {
            await db.update(db.passwords).replace(remote);
            localPasswordMap[remote.id] = remote;
          }
        }
      });

      final result = await db.select(db.passwords).get();
      expect(result.length, equals(1));
      expect(result.first.encryptedTitle, equals('Title 2 Updated'));

      await db.close();
    });
  });
}
