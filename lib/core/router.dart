import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'providers.dart';
import '../ui/screens/splash_screen.dart';
import '../ui/screens/auth_screen.dart';
import '../ui/screens/dashboard_screen.dart';
import '../ui/screens/password_item_screen.dart';
import '../features/notes/presentation/note_editor_screen.dart';
import '../data/repositories/password_repository.dart';
import '../features/notes/domain/note_model.dart';
import '../features/file_manager/presentation/trash_screen.dart';
import '../features/file_manager/presentation/wifi_transfer_screen.dart';
import '../features/cards/presentation/card_editor_screen.dart';
import '../features/cards/domain/card_model.dart';
import '../features/cards/domain/scanned_card_data.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // Use a ValueNotifier to trigger router refreshes without destroying the GoRouter instance
  final authStateNotifier = ValueNotifier<AuthState>(
    ref.read(authStateProvider),
  );

  ref.listen<AuthState>(authStateProvider, (_, next) {
    authStateNotifier.value = next;
  });

  ref.onDispose(() {
    authStateNotifier.dispose();
  });

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: authStateNotifier,
    errorBuilder: (context, state) {
      final errorStr = state.error?.toString() ?? 'Unknown route';
      debugPrint(
        '\n\n=== GOROUTER_ERROR ===\n$errorStr\nLocation: ${state.uri}\n======================\n\n',
      );
      if (errorStr.contains('onevault://auth')) {
        return DashboardScreen(initialIndex: kIsWeb ? 1 : 0);
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Error')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(errorStr, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/dashboard'),
                  child: const Text('Return to Dashboard'),
                ),
              ],
            ),
          ),
        ),
      );
    },
    redirect: (context, state) {
      // 1. Intercept OAuth deep links and keep the user on the dashboard
      if (state.uri.toString().startsWith('onevault://')) {
        return '/dashboard';
      }

      final authState = authStateNotifier.value;
      final isAuth = authState == AuthState.authenticated;
      final isSplash = state.uri.path == '/splash';

      if (authState == AuthState.initializing) {
        return isSplash ? null : '/splash';
      }

      final isLoggingIn = state.uri.path == '/auth';

      if (!isAuth) {
        return isLoggingIn ? null : '/auth';
      }

      if (isLoggingIn || isSplash) {
        return '/dashboard';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(path: '/auth', builder: (context, state) => const AuthScreen()),
      GoRoute(
        path: '/dashboard',
        builder: (context, state) {
          int index = kIsWeb ? 1 : 0;
          if (state.extra is int) {
            index = state.extra as int;
          } else if (state.uri.queryParameters.containsKey('tab')) {
            index = int.tryParse(state.uri.queryParameters['tab']!) ?? index;
          }
          return DashboardScreen(initialIndex: index);
        },
      ),
      GoRoute(
        path: '/password-list',
        builder: (context, state) => const DashboardScreen(initialIndex: 1),
      ),
      GoRoute(
        path: '/password-item/:id',
        builder: (context, state) {
          final item =
              state.extra is PasswordModel ? state.extra as PasswordModel : null;
          return PasswordItemScreen(item: item);
        },
      ),
      GoRoute(
        path: '/notes-list',
        builder: (context, state) => const DashboardScreen(initialIndex: 3),
      ),
      GoRoute(
        path: '/note-editor',
        builder: (context, state) {
          final note =
              state.extra is NoteModel ? state.extra as NoteModel : null;
          return NoteEditorScreen(note: note);
        },
      ),
      if (!kIsWeb)
        GoRoute(
          path: '/file-manager',
          builder: (context, state) => const DashboardScreen(initialIndex: 0),
          routes: [
            GoRoute(
              path: 'trash',
              builder: (context, state) => const TrashScreen(),
            ),
            GoRoute(
              path: 'wifi-transfer',
              builder: (context, state) => const WifiTransferScreen(),
            ),
          ],
        ),
      GoRoute(
        path: '/cards-list',
        builder: (context, state) => const DashboardScreen(initialIndex: 2),
      ),
      GoRoute(
        path: '/card-editor',
        builder: (context, state) {
          if (state.extra is PaymentCardModel) {
            return CardEditorScreen(card: state.extra as PaymentCardModel);
          } else if (state.extra is ScannedCardData) {
            return CardEditorScreen(
              scannedData: state.extra as ScannedCardData,
            );
          }
          return const CardEditorScreen();
        },
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const DashboardScreen(initialIndex: 4),
      ),
    ],
  );
});
