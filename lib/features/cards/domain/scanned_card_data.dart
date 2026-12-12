class ScannedCardData {
  final String? cardNumber;
  final String? expiryDate;
  final String? cardholderName;
  final String? cardType;

  const ScannedCardData({
    this.cardNumber,
    this.expiryDate,
    this.cardholderName,
    this.cardType,
  });

  bool get isEmpty =>
      (cardNumber == null || cardNumber!.trim().isEmpty) &&
      (expiryDate == null || expiryDate!.trim().isEmpty) &&
      (cardholderName == null || cardholderName!.trim().isEmpty);

  bool get isNotEmpty => !isEmpty;

  ScannedCardData copyWith({
    String? cardNumber,
    String? expiryDate,
    String? cardholderName,
    String? cardType,
  }) {
    return ScannedCardData(
      cardNumber: cardNumber ?? this.cardNumber,
      expiryDate: expiryDate ?? this.expiryDate,
      cardholderName: cardholderName ?? this.cardholderName,
      cardType: cardType ?? this.cardType,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScannedCardData &&
          runtimeType == other.runtimeType &&
          cardNumber == other.cardNumber &&
          expiryDate == other.expiryDate &&
          cardholderName == other.cardholderName &&
          cardType == other.cardType;

  @override
  int get hashCode => Object.hash(
        cardNumber,
        expiryDate,
        cardholderName,
        cardType,
      );

  @override
  String toString() {
    return 'ScannedCardData(cardNumber: $cardNumber, expiryDate: $expiryDate, cardholderName: $cardholderName, cardType: $cardType)';
  }
}
