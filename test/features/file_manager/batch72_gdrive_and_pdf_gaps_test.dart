import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';

class FakeCrashReportingService extends Fake
    implements CrashReportingService {
  @override
  Future<void> logMessage(String message) async {}

  @override
  Future<void> recordError(
    dynamic exception,
    StackTrace? stack, {
    String? reason,
    bool fatal = false,
  }) async {}
}

class _ErrorGoogleSignInPlatform extends GoogleSignInPlatform {
  final _ctrl = StreamController<AuthenticationEvent>.broadcast();
  bool throwOnAuth = false;
  bool throwOnScope = false;

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => _ctrl.stream;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async =>
      null;

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    if (throwOnAuth) {
      throwOnAuth = false;
      throw Exception('invalid_grant 401');
    }
    throw const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'cancelled',
    );
  }

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    if (throwOnScope) throw Exception('scope err');
    return null;
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async =>
      null;

  @override
  Future<void> signOut(SignOutParams params) async {
    throw Exception('signOut err');
  }

  @override
  Future<void> disconnect(DisconnectParams params) async {
    throw Exception('disconnect err');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GDriveService error edge cases', () {
    test('NotConnectedException.toString, logout catch, isLoggedIn catch, invalid_grant retry',
        () async {
      SharedPreferences.setMockInitialValues({'gdrive_connected': true});
      final settings = SettingsService();
      final gdrive = GDriveService(settings, FakeCrashReportingService());
      final plat = _ErrorGoogleSignInPlatform();
      GoogleSignInPlatform.instance = plat;

      expect(NotConnectedException('not conn').toString(), 'not conn');

      // logout catches signOut and disconnect errors
      await gdrive.logout();

      // isLoggedIn catches scope error
      await settings.setGoogleDriveConnected(true);
      plat.throwOnScope = true;
      expect(await gdrive.isLoggedIn(), false);
      plat.throwOnScope = false;

      // authenticate(interactive: true) retries once on invalid_grant
      plat.throwOnAuth = true;
      expect(await gdrive.authenticate(interactive: true), false);
    });
  });

  group('PdfAttachmentWidget share error', () {
    testWidgets('shows snackbar when Share throws', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('pdf72_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final pdfFile = File(p.join(tempDir.path, 'doc.pdf'))
        ..writeAsBytesSync([0x25, 0x50, 0x44, 0x46]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => throw PlatformException(code: 'share_err'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PdfAttachmentWidget(file: pdfFile),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to share PDF:'), findsOneWidget);
    });
  });
}
