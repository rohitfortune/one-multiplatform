import 'package:flutter/material.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:google_sign_in_web/google_sign_in_web.dart';

/// Renders the official Google Sign-In button for the Web platform.
/// This is required because programmatic `signIn()` is blocked by modern
/// Google Identity Services SDK on Web.
Widget buildWebGoogleSignInButton({VoidCallback? onPressed}) {
  return (GoogleSignInPlatform.instance as GoogleSignInPlugin).renderButton(
    configuration: GSIButtonConfiguration(
      type: GSIButtonType.standard,
      theme: GSIButtonTheme.outline,
      size: GSIButtonSize.medium,
      text: GSIButtonText.signinWith,
    ),
  );
}
