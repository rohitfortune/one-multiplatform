import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/auth_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class MockClipboardSecurityService extends Mock
    implements ClipboardSecurityService {}

class FakeFilePicker extends Fake
    with MockPlatformInterfaceMixin
    implements FilePicker {
  FilePickerResult? nextResult;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      nextResult;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthScreen Diceware & .onevault restore', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockVaultBackupService mockBackup;
    late MockClipboardSecurityService mockClip;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockBackup = MockVaultBackupService();
      mockClip = MockClipboardSecurityService();

      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockClip.copySensitiveSecret(any()))
          .thenAnswer((_) async {});
    });

    testWidgets('generates Diceware passphrase and restores from .onevault file',
        (tester) async {
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed by')) return;
        prevOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = prevOnError);

      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakePicker = FakeFilePicker();
      FilePicker.platform = fakePicker;

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            vaultBackupServiceProvider.overrideWithValue(mockBackup),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(home: AuthScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap Generate Diceware
      final dicewareBtn = find.textContaining('Diceware');
      await tester.ensureVisible(dicewareBtn.first);
      await tester.tap(dicewareBtn.first);
      await tester.pumpAndSettle();
      verify(() => mockClip.copySensitiveSecret(any())).called(1);
      ScaffoldMessenger.of(tester.element(find.byType(AuthScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 2. Switch to Restore tab -> Offline .onevault File
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      // 2a. Null bytes -> shows 'Failed to read backup file.'
      fakePicker.nextResult = FilePickerResult([
        PlatformFile(name: 'empty.onevault', size: 0, bytes: null),
      ]);
      await tester.tap(find.text('Offline .onevault File'));
      await tester.pumpAndSettle();
      expect(find.text('Failed to read backup file.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(AuthScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 2b. Valid bytes -> opens dialog -> error then success
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      fakePicker.nextResult = FilePickerResult([
        PlatformFile(name: 'vault.onevault', size: 4, bytes: bytes),
      ]);
      when(() => mockBackup.restoreInitialVaultFromBackup(
            backupBytes: bytes,
            passphrase: 'bad-p',
            secretKey: 'BAD-KEY',
            existingDbToClose: any(named: 'existingDbToClose'),
          )).thenThrow(Exception('Invalid backup'));

      await tester.tap(find.text('Offline .onevault File'));
      await tester.pumpAndSettle();
      expect(find.text('Restore .onevault Backup'), findsOneWidget);

      final dialogFields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogFields.at(0), 'bad-p');
      await tester.enterText(dialogFields.at(1), 'BAD-KEY');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Restore'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Restore failed:'), findsOneWidget);

      // 2c. Valid bytes + valid credentials -> authenticates
      final restoredDb = AppDatabase(e: NativeDatabase.memory());
      when(() => mockBackup.restoreInitialVaultFromBackup(
            backupBytes: bytes,
            passphrase: 'good-p',
            secretKey: 'GOOD-KEY',
            existingDbToClose: any(named: 'existingDbToClose'),
          )).thenAnswer((_) async => restoredDb);

      await tester.tap(find.text('Offline .onevault File'));
      await tester.pumpAndSettle();

      final dialogFields2 = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogFields2.at(0), 'good-p');
      await tester.enterText(dialogFields2.at(1), 'GOOD-KEY');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Restore'),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(authStateProvider), AuthState.authenticated);
      await restoredDb.close();
    });
  });
}
