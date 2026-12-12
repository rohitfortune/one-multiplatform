import 'dart:math';
import 'package:flutter/material.dart';
import 'eff_word_list.dart';

enum StrengthLevel {
  veryWeak,
  weak,
  fair,
  strong,
  veryStrong,
}

class PassphraseStrength {
  final StrengthLevel level;
  final int score; // 0 to 4
  final String label;
  final Color color;
  final bool isAcceptable;

  const PassphraseStrength({
    required this.level,
    required this.score,
    required this.label,
    required this.color,
    required this.isAcceptable,
  });
}

class PassphraseGenerator {
  /// Generates a cryptographically secure 6-word Diceware passphrase
  /// using the EFF Long Word List (7,776 words) and Random.secure().
  /// Provides ~77.5 bits of cryptographic entropy.
  static String generatePassphrase({
    int wordCount = 6,
    String separator = '-',
  }) {
    final random = Random.secure();
    final words = <String>[];
    for (int i = 0; i < wordCount; i++) {
      final index = random.nextInt(effWordList.length);
      words.add(effWordList[index]);
    }
    return words.join(separator);
  }

  /// Generates a randomized password with customizable complexity options.
  static String generatePassword({
    int length = 20,
    bool includeUppercase = true,
    bool includeLowercase = true,
    bool includeNumbers = true,
    bool includeSymbols = true,
    bool excludeAmbiguous = true,
  }) {
    String lower = 'abcdefghijkmnopqrstuvwxyz';
    String upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    String digits = '23456789';
    String symbols = r'!@#$%^&*()-_=+[]{}|;:,.<>?';

    if (!excludeAmbiguous) {
      lower = 'abcdefghijklmnopqrstuvwxyz';
      upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
      digits = '0123456789';
    }

    String charPool = '';
    if (includeLowercase) charPool += lower;
    if (includeUppercase) charPool += upper;
    if (includeNumbers) charPool += digits;
    if (includeSymbols) charPool += symbols;

    if (charPool.isEmpty) {
      charPool = lower + digits;
    }

    final targetLength = length < 1 ? 1 : length;
    final random = Random.secure();
    final chars = <String>[];

    // Guarantee at least one character from each enabled category
    if (includeLowercase && lower.isNotEmpty) {
      chars.add(lower[random.nextInt(lower.length)]);
    }
    if (includeUppercase && upper.isNotEmpty) {
      chars.add(upper[random.nextInt(upper.length)]);
    }
    if (includeNumbers && digits.isNotEmpty) {
      chars.add(digits[random.nextInt(digits.length)]);
    }
    if (includeSymbols && symbols.isNotEmpty) {
      chars.add(symbols[random.nextInt(symbols.length)]);
    }

    // Fill remaining length from combined pool
    while (chars.length < targetLength) {
      chars.add(charPool[random.nextInt(charPool.length)]);
    }

    // If requested length is smaller than number of categories, trim to length
    if (chars.length > targetLength) {
      chars.length = targetLength;
    }

    // Cryptographic Fisher-Yates shuffle
    for (int i = chars.length - 1; i > 0; i--) {
      int j = random.nextInt(i + 1);
      final temp = chars[i];
      chars[i] = chars[j];
      chars[j] = temp;
    }

    return chars.join();
  }

  /// Evaluates passphrase strength with length and complexity / diceware heuristics.
  /// Minimum requirement: 12 characters and score >= 2.
  static PassphraseStrength evaluateStrength(String passphrase) {
    final trimmed = passphrase.trim();
    if (trimmed.isEmpty) {
      return const PassphraseStrength(
        level: StrengthLevel.veryWeak,
        score: 0,
        label: 'Empty',
        color: Colors.grey,
        isAcceptable: false,
      );
    }

    if (trimmed.length < 12) {
      return const PassphraseStrength(
        level: StrengthLevel.veryWeak,
        score: 0,
        label: 'Too Short (Min 12 characters)',
        color: Colors.red,
        isAcceptable: false,
      );
    }

    // Check if it is a multi-word Diceware passphrase (words separated by - or space)
    final words = trimmed.split(RegExp(r'[-\s_]')).where((w) => w.isNotEmpty).toList();
    if (words.length >= 6) {
      return const PassphraseStrength(
        level: StrengthLevel.veryStrong,
        score: 4,
        label: 'Very Strong (~77 bits entropy)',
        color: Colors.teal,
        isAcceptable: true,
      );
    } else if (words.length >= 4) {
      return const PassphraseStrength(
        level: StrengthLevel.strong,
        score: 3,
        label: 'Strong Diceware Passphrase',
        color: Colors.green,
        isAcceptable: true,
      );
    }

    // Character variety scoring for standard passwords
    int score = 1;
    final hasLower = RegExp(r'[a-z]').hasMatch(trimmed);
    final hasUpper = RegExp(r'[A-Z]').hasMatch(trimmed);
    final hasDigits = RegExp(r'[0-9]').hasMatch(trimmed);
    final hasSpecial = RegExp(r'[^a-zA-Z0-9]').hasMatch(trimmed);

    int varietyCount = 0;
    if (hasLower) varietyCount++;
    if (hasUpper) varietyCount++;
    if (hasDigits) varietyCount++;
    if (hasSpecial) varietyCount++;

    if (trimmed.length >= 16 && varietyCount >= 3) {
      score = 4;
    } else if (trimmed.length >= 14 && varietyCount >= 2) {
      score = 3;
    } else if (trimmed.length >= 12 && varietyCount >= 2) {
      score = 2;
    } else {
      score = 1;
    }

    switch (score) {
      case 4:
        return const PassphraseStrength(
          level: StrengthLevel.veryStrong,
          score: 4,
          label: 'Very Strong',
          color: Colors.teal,
          isAcceptable: true,
        );
      case 3:
        return const PassphraseStrength(
          level: StrengthLevel.strong,
          score: 3,
          label: 'Strong',
          color: Colors.green,
          isAcceptable: true,
        );
      case 2:
        return const PassphraseStrength(
          level: StrengthLevel.fair,
          score: 2,
          label: 'Fair (Acceptable)',
          color: Colors.amber,
          isAcceptable: true,
        );
      case 1:
      default:
        return const PassphraseStrength(
          level: StrengthLevel.weak,
          score: 1,
          label: 'Weak (Add numbers, symbols or words)',
          color: Colors.orange,
          isAcceptable: false,
        );
    }
  }
}

