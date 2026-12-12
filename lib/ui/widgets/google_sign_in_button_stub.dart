import 'package:flutter/material.dart';

/// Stub widget for non-web platforms.
/// This widget should never actually be rendered on non-web platforms,
/// as we use the standard TextButton login flow.
Widget buildWebGoogleSignInButton({VoidCallback? onPressed}) {
  return const SizedBox.shrink();
}
