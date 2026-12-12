import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/wifi_transfer_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/file_manager/services/tls_certificate_helper.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/ui/screens/dashboard_screen.dart';
import 'package:one/ui/screens/password_item_screen.dart';

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockMediaStorageService extends Mock implements MediaStorageService {}

class _MockNotesRepository extends Mock implements NotesRepository {}

class _MockPasswordRepository extends Mock implements PasswordRepository {}

class _MockCardsRepository extends Mock implements CardsRepository {}

class _MockLocalStorageService extends Mock implements LocalStorageService {}

class _MockGDriveService extends Mock implements GDriveService {}

class _MockOneDriveService extends Mock implements OneDriveService {}

class _MockWifiTransferService extends Mock implements WifiTransferService {}

class _DirectHttpOverrides extends HttpOverrides {}

class _FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  _FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<void> clearAllOfflineFiles() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 107: Remaining coverable UI & service lines', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap107_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/messages'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/events-media'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/quick_actions'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
    });

    tearDown(() {
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'receive_sharing_intent/messages',
        'receive_sharing_intent/events-media',
        'plugins.flutter.io/quick_actions',
        'plugins.it_nomads.com/flutter_secure_storage',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'DrawingScreen 201+ Clear Canvas redo cap (206) & out-of-max-bounds width<=0 (252)',
      (tester) async {
        final strokes201 = List.generate(
          201,
          (i) => Stroke(
            points: [Offset(100 + i.toDouble(), 100)],
            color: Colors.black,
            strokeWidth: 4,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(home: DrawingScreen(initialStrokes: strokes201)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Clear Canvas'));
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).push(
                    MaterialPageRoute(
                      builder: (_) => DrawingScreen(
                        initialStrokes: [
                          Stroke(
                            points: const [Offset(100050, 100050)],
                            color: Colors.black,
                            strokeWidth: 4,
                          ),
                        ],
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.check));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'PasswordItemScreen (477) done onEditingComplete unfocus',
      (tester) async {
        final mockPassRepo = _MockPasswordRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              passwordRepositoryProvider.overrideWithValue(mockPassRepo),
            ],
            child: const MaterialApp(home: PasswordItemScreen()),
          ),
        );
        await tester.pumpAndSettle();
        final passDoneFields = tester.widgetList<TextField>(
          find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                w.textInputAction == TextInputAction.done &&
                w.onEditingComplete != null,
          ),
        );
        for (final tf in passDoneFields) {
          tf.onEditingComplete!();
        }
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'CardEditorScreen (1000) done onEditingComplete unfocus',
      (tester) async {
        final mockCardsRepo = _MockCardsRepository();
        when(() => mockCardsRepo.getAllCards()).thenAnswer((_) async => []);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cardsRepositoryProvider.overrideWithValue(mockCardsRepo),
            ],
            child: const MaterialApp(home: CardEditorScreen()),
          ),
        );
        await tester.pumpAndSettle();
        final cardDoneFields = tester.widgetList<TextField>(
          find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                w.textInputAction == TextInputAction.done &&
                w.onEditingComplete != null,
          ),
        );
        for (final tf in cardDoneFields) {
          tf.onEditingComplete!();
        }
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'DashboardScreen ModernBottomBar onTap(4) (192) & _NavBarItem onTapCancel (429)',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockLocal = _MockLocalStorageService();
        final mockGDrive = _MockGDriveService();
        final mockOneDrive = _MockOneDriveService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any()))
            .thenAnswer((_) async => []);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith(
                (ref) => _FakeOfflineFilesNotifier(null, ref),
              ),
            ],
            child: const MaterialApp(home: DashboardScreen()),
          ),
        );
        await tester.pumpAndSettle();

        final navDetector = tester.widgetList<GestureDetector>(
          find.byWidgetPredicate(
            (w) => w is GestureDetector && w.onTapCancel != null,
          ),
        ).first;
        navDetector.onTapCancel!();
        await tester.pump();

        final bottomBar = tester.widget<ModernBottomBar>(
          find.byType(ModernBottomBar),
        );
        bottomBar.onTap(4);
        await tester.pumpAndSettle();
      },
    );

    test(
      'FileManagerNotifier jumpToLocalPath catch sets error state (516, 518)',
      () async {
        final mockLocal = _MockLocalStorageService();
        final mockGDrive = _MockGDriveService();
        final mockOneDrive = _MockOneDriveService();
        var callCount = 0;
        when(() => mockLocal.getRootDirectory()).thenAnswer((_) async {
          callCount++;
          if (callCount > 1) throw Exception('root fail');
          return tempDir.path;
        });
        when(() => mockLocal.getDirectoryContents(any()))
            .thenAnswer((_) async => []);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(fileManagerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await notifier.jumpToLocalPath('${tempDir.path}/sub');

        final localState = container
            .read(fileManagerProvider)
            .tabStates[FileManagerTab.local]!;
        expect(localState.items.hasError, isTrue);
      },
    );

    test(
      'WifiTransferService upload handles empty query path + form path (441) and malformed body (497)',
      () async {
        await HttpOverrides.runWithHttpOverrides(() async {
          final service = WifiTransferService();
          final bundle = await TlsCertificateHelper.createSelfSignedContext(
            ipAddresses: ['127.0.0.1'],
          );
          await service.startServer(
            tempDir.path,
            securityContext: bundle.securityContext,
          );
          addTearDown(service.stopServer);

          final client = HttpClient()..badCertificateCallback = (_, _, _) => true;
          addTearDown(client.close);

          final baseUrl = 'https://127.0.0.1:${service.serverPort}';
          final pairReq = await client.getUrl(Uri.parse('$baseUrl/'));
          final pairRes = await pairReq.close();
          final pairHtml = await utf8.decodeStream(pairRes);
          final pairingId = RegExp(r"const pairingId = '([^']+)';")
              .firstMatch(pairHtml)!
              .group(1)!;
          expect(service.approvePairing('one-pair:$pairingId'), isTrue);
          final statusReq = await client.getUrl(
            Uri.parse('$baseUrl/api/pair/status?id=$pairingId'),
          );
          final statusRes = await statusReq.close();
          final cookie = statusRes.headers.value('set-cookie')!.split(';').first;
          await statusRes.drain();

          final homeReq = await client.getUrl(Uri.parse('$baseUrl/'));
          homeReq.headers.set('cookie', cookie);
          final homeRes = await homeReq.close();
          final homeHtml = await utf8.decodeStream(homeRes);
          final csrfToken = RegExp(r"const csrfToken = '([^']+)';")
              .firstMatch(homeHtml)!
              .group(1)!;

          // 1. Multipart upload without ?path= query param, using form field 'path'
          const boundary = '----TestBoundary107';
          const body = '--$boundary\r\n'
              'Content-Disposition: form-data; name="path"\r\n\r\n'
              'sub107\r\n'
              '--$boundary\r\n'
              'Content-Disposition: form-data; name="file"; filename="hello.txt"\r\n'
              'Content-Type: text/plain\r\n\r\n'
              'hi\r\n'
              '--$boundary--\r\n';
          final req1 = await client.postUrl(Uri.parse('$baseUrl/upload'));
          req1.headers.set('cookie', cookie);
          req1.headers.set('x-csrf-token', csrfToken);
          req1.headers.set(
            'content-type',
            'multipart/form-data; boundary=$boundary',
          );
          req1.write(body);
          final resp1 = await req1.close();
          expect(resp1.statusCode, 200);
          expect(File('${tempDir.path}/sub107/hello.txt').existsSync(), isTrue);

          // 2. Malformed multipart body -> catch 500
          final req2 = await client.postUrl(Uri.parse('$baseUrl/upload'));
          req2.headers.set('cookie', cookie);
          req2.headers.set('x-csrf-token', csrfToken);
          req2.headers.set(
            'content-type',
            'multipart/form-data; boundary=$boundary',
          );
          req2.write('not-valid-multipart');
          final resp2 = await req2.close();
          expect(resp2.statusCode, 500);
        }, _DirectHttpOverrides());
      },
    );
  });
}
