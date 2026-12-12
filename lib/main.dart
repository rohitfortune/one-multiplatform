import 'core/io_compat.dart' as io;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:secure_application/secure_application.dart';
import 'core/theme.dart';
import 'core/haptic_splash_factory.dart';
import 'core/router.dart';
import 'core/providers.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'ui/widgets/app_lock_overlay.dart';
import 'core/app_scroll_behavior.dart';

import 'package:sentry_flutter/sentry_flutter.dart';

SentryEvent? _sanitizeSentryEvent(SentryEvent event, {Hint? hint}) {
  if (event.user != null) {
    event.user!.ipAddress = '{{auto}}';
    event.user!.email = null;
    event.user!.username = null;
    event.user!.id = null;
  }

  if (event.request != null) {
    event.request = SentryRequest(
      url: event.request?.url,
      method: event.request?.method,
      headers: {'content-type': 'application/json'},
    );
  }

  return event;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await SentryFlutter.init(
    (options) {
      options.dsn = const String.fromEnvironment('SENTRY_DSN');
      options.sendDefaultPii = false;
      options.tracesSampleRate = 0.2;
      options.beforeSend = (event, hint) => _sanitizeSentryEvent(event, hint: hint);
    },
    appRunner: () => runApp(const ProviderScope(child: VaultApp())),
  );
}

class VaultApp extends ConsumerStatefulWidget {
  const VaultApp({super.key});

  @override
  ConsumerState<VaultApp> createState() => _VaultAppState();
}

class _VaultAppState extends ConsumerState<VaultApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _checkAutoSync(state);
    }
  }

  Future<void> _checkAutoSync(AppLifecycleState state) async {
    final settings = ref.read(settingsServiceProvider);
    final autoSync = await settings.isAutoSyncEnabled();
    final provider = await settings.getSyncProvider();

    if (autoSync && provider != 'none') {
      final isUnlocked =
          ref.read(masterPasswordServiceProvider).activeKey != null;
      if (!isUnlocked) {
        return; // Do not trigger sync if the app is on the lockscreen (vault is locked)
      }

      final lastSyncTime =
          await settings.getLastSyncTime() ??
          DateTime.fromMillisecondsSinceEpoch(0);

      if (kIsWeb) return; // DB file check not applicable on web

      bool needsBackup = false;
      bool needsRestoreCheck =
          DateTime.now().difference(lastSyncTime).inMinutes > 15;

      if (!kIsWeb) {
        final dbFolder = await getApplicationDocumentsDirectory();
        // Since we conditionally import dart:io, we can't use File directly without dynamic or generic type if we want it to compile on web.
        // Actually, since we only run this on !kIsWeb, we can just defer it.
        // But to be completely web safe, let's use a dynamic getter or move this to CloudSyncService.
        final dbFile = io.File(p.join(dbFolder.path, 'secure_vault.sqlite'));
        if (await dbFile.exists()) {
          final localModifiedTime = await dbFile.lastModified();
          needsBackup = localModifiedTime.isAfter(
            lastSyncTime.add(const Duration(seconds: 1)),
          );
        }
      }

      if (state == AppLifecycleState.resumed) {
        if (needsBackup || needsRestoreCheck) {
          // Trigger non-blocking background sync
          ref.read(syncNotifierProvider.notifier).syncNow(interactive: false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final hapticLevel = ref.watch(hapticFeedbackProvider);

    final app = MaterialApp.router(
      title: 'One Vault',
      scrollBehavior: AppScrollBehavior(),
      theme: AppTheme.lightTheme.copyWith(
        splashFactory: HapticSplashFactory(
          InkRipple.splashFactory,
          hapticLevel,
        ),
      ),
      darkTheme: AppTheme.darkTheme.copyWith(
        splashFactory: HapticSplashFactory(
          InkRipple.splashFactory,
          hapticLevel,
        ),
      ),
      themeMode: themeMode,
      routerConfig: router,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en', 'US')],
      debugShowCheckedModeBanner: false,
      builder: (context, child) => AppLockOverlay(child: child!),
    );

    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      return SecureApplication(
        nativeRemoveDelay: 100,
        autoUnlockNative: true,
        child: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              SecureApplicationProvider.of(context, listen: false)?.secure();
            });
            return app;
          },
        ),
      );
    }

    return app;
  }
}
