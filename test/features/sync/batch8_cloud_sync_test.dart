import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockGDriveService extends Mock implements GDriveService {}

class _MockSettingsService extends Mock implements SettingsService {}

class _MockMediaStorageService extends Mock implements MediaStorageService {}

class _MockSecretKeyService extends Mock implements SecretKeyService {}

void main() {
  late Directory tempRoot;
  late Directory mediaDir;
  late CryptoService crypto;
  late _MockMasterPasswordService mockMp;
  late _MockGDriveService mockGDrive;
  late _MockSettingsService mockSettings;
  late _MockMediaStorageService mockMedia;
  late _MockSecretKeyService mockSk;
  late AppDatabase db;
  late SecretKey key;

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(File(''));
    registerFallbackValue(DateTime(2026));
  });

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('cloud_sync_test_');
    mediaDir = Directory(p.join(tempRoot.path, 'Media'))..createSync();
    crypto = CryptoService();
    mockMp = _MockMasterPasswordService();
    mockGDrive = _MockGDriveService();
    mockSettings = _MockSettingsService();
    mockMedia = _MockMediaStorageService();
    mockSk = _MockSecretKeyService();
    db = AppDatabase(e: NativeDatabase.memory());
    key = SecretKey(List.filled(32, 5));

    when(() => mockMp.activeKey).thenReturn(key);
    when(() => mockMp.getSaltBase64())
        .thenAnswer((_) async => base64Encode(List.filled(32, 1)));
    when(() => mockMp.getVerificationEncrypted())
        .thenAnswer((_) async => 'verif');
    when(() => mockMp.retrievePasswordForBiometrics())
        .thenAnswer((_) async => 'bio-pass');
    when(() => mockSk.getSecretKey()).thenAnswer((_) async => 'ABCD-EFGH');
    when(() => mockSk.encryptSecretKeyForCloud(any(), any()))
        .thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
    when(() => mockMedia.getMediaDirectory()).thenAnswer((_) async => mediaDir);
    when(() => mockSettings.getSyncProvider()).thenAnswer((_) async => 'gdrive');
    when(() => mockSettings.setLastSyncTime(any())).thenAnswer((_) async {});
    when(() => mockGDrive.getDirectoryContents(
      any(),
      interactive: any(named: 'interactive'),
      spaces: any(named: 'spaces'),
    )).thenAnswer((_) async => []);
    when(() => mockGDrive.createFolder(
      any(),
      any(),
      interactive: any(named: 'interactive'),
    )).thenAnswer((_) async => 'media_folder_id');
    when(() => mockGDrive.uploadFileAsBytes(
      any(),
      any(),
      any(),
      overwrite: any(named: 'overwrite'),
      interactive: any(named: 'interactive'),
    )).thenAnswer((_) async => 'file_id');
  });

  tearDown(() async {
    await db.close();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  Future<Uint8List> buildRemotePayload({
    List<Map<String, dynamic>> passwords = const [],
    List<Map<String, dynamic>> notes = const [],
    List<Map<String, dynamic>> cards = const [],
  }) async {
    final backupData = {
      'format': 'json_v1',
      'passwords': passwords,
      'notes': notes,
      'cards': cards,
    };
    final enc = await crypto.encryptBytes(utf8.encode(jsonEncode(backupData)), key);
    final jsonBytes = utf8.encode(jsonEncode({'salt': 's', 'verification': 'v'}));
    final len = ByteData(4)..setUint32(0, jsonBytes.length, Endian.big);
    return Uint8List.fromList([...len.buffer.asUint8List(), ...jsonBytes, ...enc]);
  }

  group('CloudSyncService full coverage', () {
    test('sync guards: no provider, locked vault, collision guard', () async {
      final service = CloudSyncService(
        crypto,
        mockMp,
        mockGDrive,
        mockSettings,
        db,
        mockMedia,
        mockSk,
      );

      when(() => mockSettings.getSyncProvider()).thenAnswer((_) async => 'none');
      await expectLater(() => service.sync(), throwsException);

      when(() => mockSettings.getSyncProvider()).thenAnswer((_) async => 'gdrive');
      when(() => mockMp.activeKey).thenReturn(null);
      await expectLater(() => service.sync(), throwsException);

      when(() => mockMp.activeKey).thenReturn(key);
      when(() => mockSettings.getLastSyncTime()).thenAnswer((_) async => null);
      when(() => mockGDrive.getFileMetadata(
        CloudSyncService.backupFileName,
        'appDataFolder',
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => {'id': 'r1', 'modifiedTime': DateTime(2026)});

      await expectLater(
        () => service.sync(isDatabaseEmpty: () async => false),
        throwsException,
      );
    });

    test('sync initial upload, forceBackup, and media upload', () async {
      final localMediaFile = File(p.join(mediaDir.path, 'pic.png.enc'))
        ..writeAsBytesSync([9, 8, 7]);
      when(() => mockGDrive.uploadFile(
        any(),
        any(),
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async {});

      final service = CloudSyncService(
        crypto,
        mockMp,
        mockGDrive,
        mockSettings,
        db,
        mockMedia,
        mockSk,
      );

      when(() => mockSettings.getLastSyncTime()).thenAnswer((_) async => null);
      when(() => mockGDrive.getFileMetadata(
        any(),
        any(),
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => null);

      await service.sync();
      verify(() => mockGDrive.uploadFileAsBytes(
        any(),
        CloudSyncService.backupFileName,
        'appDataFolder',
        overwrite: true,
        interactive: true,
      )).called(1);
      verify(() => mockGDrive.uploadFile(
        any(that: isA<File>().having((f) => f.path, 'path', localMediaFile.path)),
        'media_folder_id',
        interactive: false,
      )).called(1);

      await service.forceBackup();
      verify(() => mockSettings.setLastSyncTime(any())).called(4);
    });

    test('sync first-time restore, forceRestore, and media download', () async {
      final service = CloudSyncService(
        crypto,
        mockMp,
        mockGDrive,
        mockSettings,
        db,
        mockMedia,
        mockSk,
      );

      final t = DateTime(2026, 2, 1);
      final remoteBytes = await buildRemotePayload(
        passwords: [
          Password(
            id: 'p1',
            type: 'login',
            encryptedTitle: 'encT',
            createdAt: t,
            updatedAt: t,
            isDeleted: false,
          ).toJson(),
        ],
        notes: [
          SecureNote(
            id: 'n1',
            encryptedTitle: 'encNT',
            encryptedContent: 'encNC',
            createdAt: t,
            updatedAt: t,
            isDeleted: false,
          ).toJson(),
        ],
        cards: [
          PaymentCard(
            id: 'c1',
            encryptedTitle: 'encCT',
            encryptedCardholderName: 'encCH',
            encryptedCardNumber: 'encCN',
            encryptedExpiryDate: 'encCE',
            encryptedCvv: 'encCV',
            createdAt: t,
            updatedAt: t,
            isDeleted: false,
          ).toJson(),
        ],
      );

      when(() => mockSettings.getLastSyncTime()).thenAnswer((_) async => null);
      when(() => mockGDrive.getFileMetadata(
        CloudSyncService.backupFileName,
        'appDataFolder',
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => {'id': 'rem_id', 'modifiedTime': t});
      when(() => mockGDrive.downloadFileAsBytes(
        'rem_id',
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => remoteBytes);

      bool beforeRestoreCalled = false;
      await service.sync(
        isDatabaseEmpty: () async => true,
        onBeforeRestore: () async => beforeRestoreCalled = true,
      );
      expect(beforeRestoreCalled, isTrue);
      expect((await db.select(db.passwords).get()).length, 1);
      expect((await db.select(db.secureNotes).get()).length, 1);
      expect((await db.select(db.paymentCards).get()).length, 1);

      // forceRestore
      await service.forceRestore();

      // forceRestore throws if no backup
      when(() => mockGDrive.getFileMetadata(
        CloudSyncService.backupFileName,
        'appDataFolder',
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => null);
      await expectLater(() => service.forceRestore(), throwsException);
    });

    test('sync LWW mergeFromCloud and local-newer backup', () async {
      final service = CloudSyncService(
        crypto,
        mockMp,
        mockGDrive,
        mockSettings,
        db,
        mockMedia,
        mockSk,
      );

      final tOld = DateTime(2026, 1, 1);
      final tLastSync = DateTime(2026, 1, 5);
      final tRemoteNewer = DateTime(2026, 1, 10);

      // Seed local DB with older records
      await db.into(db.passwords).insert(PasswordsCompanion.insert(
        id: 'p1',
        type: 'login',
        encryptedTitle: 'old',
        createdAt: tOld,
        updatedAt: tOld,
      ));
      await db.into(db.secureNotes).insert(SecureNotesCompanion.insert(
        id: 'n1',
        encryptedTitle: 'oldN',
        encryptedContent: 'oldC',
        createdAt: tOld,
        updatedAt: tOld,
      ));
      await db.into(db.paymentCards).insert(PaymentCardsCompanion.insert(
        id: 'c1',
        encryptedTitle: 'oldC',
        encryptedCardholderName: 'h',
        encryptedCardNumber: 'num',
        encryptedExpiryDate: 'exp',
        encryptedCvv: 'cvv',
        createdAt: tOld,
        updatedAt: tOld,
      ));

      final remoteBytes = await buildRemotePayload(
        passwords: [
          Password(
            id: 'p1',
            type: 'login',
            encryptedTitle: 'new_p1',
            createdAt: tOld,
            updatedAt: tRemoteNewer,
            isDeleted: false,
          ).toJson(),
        ],
        notes: [
          SecureNote(
            id: 'n1',
            encryptedTitle: 'new_n1',
            encryptedContent: 'new_c1',
            createdAt: tOld,
            updatedAt: tRemoteNewer,
            isDeleted: false,
          ).toJson(),
        ],
        cards: [
          PaymentCard(
            id: 'c1',
            encryptedTitle: 'new_c1',
            encryptedCardholderName: 'h',
            encryptedCardNumber: 'num',
            encryptedExpiryDate: 'exp',
            encryptedCvv: 'cvv',
            createdAt: tOld,
            updatedAt: tRemoteNewer,
            isDeleted: false,
          ).toJson(),
        ],
      );

      when(() => mockSettings.getLastSyncTime())
          .thenAnswer((_) async => tLastSync);
      when(() => mockGDrive.getFileMetadata(
        CloudSyncService.backupFileName,
        'appDataFolder',
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => {'id': 'rem_id', 'modifiedTime': tRemoteNewer});
      when(() => mockGDrive.getFileMetadata(
        CloudSyncService.secretKeyFileName,
        'appDataFolder',
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => {'id': 'sk_id'});
      when(() => mockGDrive.downloadFileAsBytes(
        'rem_id',
        interactive: any(named: 'interactive'),
      )).thenAnswer((_) async => remoteBytes);

      await service.sync();
      final p1 = await (db.select(db.passwords)..where((t) => t.id.equals('p1'))).getSingle();
      expect(p1.encryptedTitle, 'new_p1');

      // Now local is newer than remote -> shouldBackup path
      final tLocalNewest = DateTime(2026, 2, 1);
      await (db.update(db.passwords)..where((t) => t.id.equals('p1'))).write(
        PasswordsCompanion(updatedAt: Value(tLocalNewest)),
      );
      await service.sync();
      verify(() => mockGDrive.uploadFileAsBytes(
        any(),
        CloudSyncService.backupFileName,
        'appDataFolder',
        overwrite: true,
        interactive: true,
      )).called(2);
    });
  });
}
