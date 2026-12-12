import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkSetup();
  }

  Future<void> _checkSetup() async {
    final isSetup = await ref.read(masterPasswordServiceProvider).isSetup();
    if (mounted) {
      if (isSetup) {
        ref.read(authStateProvider.notifier).state = AuthState.unauthenticated;
      } else {
        ref.read(authStateProvider.notifier).state =
            AuthState.unauthenticated; // Will go to setup
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
