import '../domain/scanned_card_data.dart';

/// Pure utility class to extract card number, expiration date,
/// and cardholder name from raw OCR scanned text.
class CardParser {
  CardParser._();

  /// Known keywords that should not be mistaken for cardholder names
  static final Set<String> _blacklistWords = {
    'VISA',
    'MASTERCARD',
    'MASTER',
    'CARD',
    'AMEX',
    'AMERICAN',
    'EXPRESS',
    'DISCOVER',
    'RUPAY',
    'DINERS',
    'CLUB',
    'JCB',
    'MAESTRO',
    'CIRRUS',
    'PLUS',
    'DEBIT',
    'CREDIT',
    'PREPAID',
    'BUSINESS',
    'PLATINUM',
    'GOLD',
    'SILVER',
    'TITANIUM',
    'INFINITE',
    'SIGNATURE',
    'REWARDS',
    'REWARD',
    'WORLD',
    'ELITE',
    'CLASSIC',
    'CORPORATE',
    'VALID',
    'THRU',
    'THRW',
    'THROUGH',
    'GOOD',
    'EXPIRES',
    'EXPIRE',
    'EXP',
    'DATE',
    'FROM',
    'START',
    'ISSUED',
    'UNTIL',
    'MONTH',
    'YEAR',
    'BANK',
    'FEDERAL',
    'CHASE',
    'CITI',
    'CITIBANK',
    'WELLS',
    'FARGO',
    'CAPITAL',
    'ONE',
    'BARCLAYS',
    'HSBC',
    'HDFC',
    'ICICI',
    'SBI',
    'AXIS',
    'STANDARD',
    'CHARTERED',
    'CARDHOLDER',
    'NAME',
    'ELECTRONIC',
    'USE',
    'ONLY',
    'AUTHORIZED',
    'MEMBER',
    'SINCE',
    'NOT',
    'TRANSFERABLE',
    'SECURITY',
    'CODE',
    'CVV',
    'CVC',
    'CID',
    'PIN',
    'INTERNATIONAL',
    'DOMESTIC',
    'ACCESS',
    'LEVEL',
  };

  /// Parses all lines of OCR text into structured [ScannedCardData].
  static ScannedCardData parse(String rawText) {
    if (rawText.trim().isEmpty) {
      return const ScannedCardData();
    }

    final lines = rawText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final cardNumber = _extractCardNumber(lines, rawText);
    final expiryDate = _extractExpiryDate(lines, rawText);
    final cardholderName = _extractCardholderName(lines);
    final cardType = _detectCardType(cardNumber, rawText);

    return ScannedCardData(
      cardNumber: cardNumber,
      expiryDate: expiryDate,
      cardholderName: cardholderName,
      cardType: cardType,
    );
  }

  /// Extracts card number from OCR text.
  static String? _extractCardNumber(List<String> lines, String fullText) {
    final candidates = <String>[];

    // 1. Look for spaced/dashed digit groups e.g. "4111 2222 3333 4444"
    final spacedRegex = RegExp(
      r'(?:\b|\D)(\d{4}[ -]\d{4}[ -]\d{4}[ -]\d{1,7}|\d{4}[ -]\d{6}[ -]\d{5})(?:\b|\D)',
    );
    for (final match in spacedRegex.allMatches(fullText)) {
      final matched = match.group(1);
      if (matched != null) {
        final clean = matched.replaceAll(RegExp(r'[^0-9]'), '');
        if (clean.length >= 13 && clean.length <= 19) {
          candidates.add(clean);
        }
      }
    }

    // 2. Look line-by-line for continuous or spaced digit sequences
    for (final line in lines) {
      // Remove noise characters that might be inside a card number line
      final cleanedLine = line.replaceAll(RegExp(r'[^\d\s-]'), '');
      final digits = cleanedLine.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 13 && digits.length <= 19) {
        candidates.add(digits);
      }
    }

    // 3. Fallback: look for any 13-19 continuous digit string in full text
    final continuousRegex = RegExp(r'\b\d{13,19}\b');
    for (final match in continuousRegex.allMatches(fullText)) {
      candidates.add(match.group(0)!);
    }

    if (candidates.isEmpty) return null;

    // First preference: any candidate passing Luhn check
    for (final c in candidates) {
      if (isValidLuhn(c)) {
        return _formatCardNumber(c);
      }
    }

    // Second preference: first 16 or 15 digit number
    final standardLen = candidates.where((c) => c.length == 16 || c.length == 15).firstOrNull;
    if (standardLen != null) {
      return _formatCardNumber(standardLen);
    }

    return _formatCardNumber(candidates.first);
  }

  /// Formats raw card number with standard spacing (e.g. 4 4 4 4 or 4 6 5 for Amex).
  static String _formatCardNumber(String rawDigits) {
    if (rawDigits.length == 15) {
      // Amex: 4-6-5
      return '${rawDigits.substring(0, 4)} ${rawDigits.substring(4, 10)} ${rawDigits.substring(10)}';
    }
    final buffer = StringBuffer();
    for (int i = 0; i < rawDigits.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(rawDigits[i]);
    }
    return buffer.toString();
  }

  /// Luhn algorithm checksum validator
  static bool isValidLuhn(String cardNumber) {
    final clean = cardNumber.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.length < 13 || clean.length > 19) return false;

    int sum = 0;
    bool alternate = false;
    for (int i = clean.length - 1; i >= 0; i--) {
      int digit = int.parse(clean[i]);
      if (alternate) {
        digit *= 2;
        if (digit > 9) {
          digit -= 9;
        }
      }
      sum += digit;
      alternate = !alternate;
    }
    return sum % 10 == 0;
  }

  /// Extracts expiry date in MM/YY format.
  /// Correctly distinguishes between "VALID FROM" / issue dates and
  /// "VALID THRU" / "VALID THRW" / expiry dates, favoring explicit expiration
  /// markers or the later date chronologically.
  static String? _extractExpiryDate(List<String> lines, String fullText) {
    // 1. Matches MM/YY or MM/YYYY
    final datePattern = RegExp(
      r'(?:\b|\D)(0[1-9]|1[0-2])\s*[\/\-]\s*([2-9][0-9]|20[2-9][0-9])(?:\b|\D)',
    );

    // Target keywords for card expiration (including common OCR typos like THRW)
    final thruRegex = RegExp(
      r'(?:VALID\s*(?:THRU|THRW|THROUGH)|VAL\s*(?:THRU|THRW|THROUGH)|(?:GOOD\s*)?(?:THRU|THRW|THROUGH)|EXPIRES?|EXP\.?|EXPDATE|UNTIL|TO)',
      caseSensitive: false,
    );

    // Marker keywords for start / issue dates to avoid
    final fromRegex = RegExp(
      r'(?:VALID\s*FROM|VAL\s*FROM|FROM|MEMBER\s*SINCE|SINCE|START|ISSUED?)',
      caseSensitive: false,
    );

    final candidates = <_DateCandidate>[];

    for (final match in datePattern.allMatches(fullText)) {
      final monthStr = match.group(1)!;
      final yearStr = match.group(2)!;
      final month = int.tryParse(monthStr);
      if (month == null || month < 1 || month > 12) continue;

      var formattedYear = yearStr;
      if (formattedYear.length == 4) {
        formattedYear = formattedYear.substring(2);
      }
      final year = int.tryParse(formattedYear);
      if (year == null || year < 0 || year > 99) continue;

      // Check text preceding this date (up to 40 characters)
      final start = (match.start >= 40) ? match.start - 40 : 0;
      final precedingText = fullText.substring(start, match.start).toUpperCase();

      final isThru = thruRegex.hasMatch(precedingText);
      final isFrom = fromRegex.hasMatch(precedingText);

      candidates.add(_DateCandidate(
        month: month,
        year: year,
        isThru: isThru,
        isFrom: isFrom,
      ));
    }

    if (candidates.isEmpty) return null;

    // 1. Candidates explicitly marked as THRU/EXP and NOT FROM
    final thruCandidates =
        candidates.where((c) => c.isThru && !c.isFrom).toList();
    if (thruCandidates.isNotEmpty) {
      thruCandidates.sort(
        (a, b) => b.chronologicalValue.compareTo(a.chronologicalValue),
      );
      return thruCandidates.first.formatted;
    }

    // 2. Candidates not marked as FROM
    final nonFromCandidates = candidates.where((c) => !c.isFrom).toList();
    if (nonFromCandidates.isNotEmpty) {
      nonFromCandidates.sort(
        (a, b) => b.chronologicalValue.compareTo(a.chronologicalValue),
      );
      return nonFromCandidates.first.formatted;
    }

    // 3. Fallback: if all had markers or ambiguous, pick the chronologically latest date
    // (on payment cards, expiration is always later than issue/start date)
    candidates.sort(
      (a, b) => b.chronologicalValue.compareTo(a.chronologicalValue),
    );
    return candidates.first.formatted;
  }

  /// Extracts cardholder name from lines of text.
  static String? _extractCardholderName(List<String> lines) {
    for (final line in lines) {
      final trimmed = line.trim();
      // Skip lines with digits or standard symbols
      if (RegExp(r'[\d<>{}\[\]=+\\/_]').hasMatch(trimmed)) continue;

      // Check if uppercase letters and spaces
      if (!RegExp(r'^[A-Z\s\.\-]+$').hasMatch(trimmed)) continue;

      final words = trimmed
          .split(RegExp(r'[\s\.\-]+'))
          .where((w) => w.isNotEmpty)
          .toList();

      if (words.length < 2 || words.length > 4) continue;
      if (trimmed.length < 5 || trimmed.length > 30) continue;

      // Check if words match any blacklist entries
      bool hasBlacklistWord = false;
      for (final w in words) {
        if (_blacklistWords.contains(w.toUpperCase())) {
          hasBlacklistWord = true;
          break;
        }
      }
      if (hasBlacklistWord) continue;

      // Ensure every word is at least 1-2 letters
      if (words.every((w) => w.length >= 2 || (w.length == 1 && words.length > 2))) {
        return words.join(' ');
      }
    }
    return null;
  }

  /// Detects card type from number and text keywords.
  static String detectCardType(String? cardNumber, [String fullText = '']) =>
      _detectCardType(cardNumber, fullText);

  static String _detectCardType(String? cardNumber, String fullText) {
    final clean = (cardNumber ?? '').replaceAll(RegExp(r'\D'), '');
    if (clean.startsWith('4')) return 'Visa';
    if (RegExp(r'^(5[1-5]|2[2-7])').hasMatch(clean)) return 'MasterCard';
    if (RegExp(r'^(34|37)').hasMatch(clean)) return 'American Express';
    if (RegExp(r'^(6011|65|64[4-9]|622)').hasMatch(clean)) return 'Discover';
    if (RegExp(r'^(60|65|81|82|508)').hasMatch(clean)) return 'RuPay';
    if (RegExp(r'^(30[0-5]|36|38)').hasMatch(clean)) return 'Diners Club';
    if (RegExp(r'^35').hasMatch(clean)) return 'JCB';

    final upper = fullText.toUpperCase();
    if (upper.contains('VISA')) return 'Visa';
    if (upper.contains('MASTERCARD') || upper.contains('MASTER CARD')) return 'MasterCard';
    if (upper.contains('AMERICAN EXPRESS') || upper.contains('AMEX')) return 'American Express';
    if (upper.contains('DISCOVER')) return 'Discover';
    if (upper.contains('RUPAY')) return 'RuPay';

    return 'Payment Card';
  }
}

class _DateCandidate {
  final int month;
  final int year;
  final bool isThru;
  final bool isFrom;

  const _DateCandidate({
    required this.month,
    required this.year,
    required this.isThru,
    required this.isFrom,
  });

  int get chronologicalValue => year * 12 + month;

  String get formatted {
    final m = month.toString().padLeft(2, '0');
    final y = year.toString().padLeft(2, '0');
    return '$m/$y';
  }
}
