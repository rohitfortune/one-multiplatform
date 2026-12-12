import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

class PaymentCardModel {
  final String id;
  final String title;
  final String cardholderName;
  final String cardNumber;
  final String expiryDate;
  final String cvv;
  final String? pin;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  PaymentCardModel({
    required this.id,
    required this.title,
    required this.cardholderName,
    required this.cardNumber,
    required this.expiryDate,
    required this.cvv,
    this.pin,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  PaymentCardModel copyWith({
    String? id,
    String? title,
    String? cardholderName,
    String? cardNumber,
    String? expiryDate,
    String? cvv,
    String? pin,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PaymentCardModel(
      id: id ?? this.id,
      title: title ?? this.title,
      cardholderName: cardholderName ?? this.cardholderName,
      cardNumber: cardNumber ?? this.cardNumber,
      expiryDate: expiryDate ?? this.expiryDate,
      cvv: cvv ?? this.cvv,
      pin: pin ?? this.pin,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Widget getCardIconWidget({Color? defaultColor, double? size}) {
    final cleanNumber = cardNumber.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanNumber.isEmpty) {
      return Icon(Icons.credit_card_rounded, color: defaultColor, size: size);
    }

    if (cleanNumber.startsWith('4')) {
      return FaIcon(
        FontAwesomeIcons.ccVisa,
        color: Colors.blue.shade700,
        size: size,
      );
    } else if (cleanNumber.startsWith(RegExp(r'^5[1-5]')) ||
        cleanNumber.startsWith(
          RegExp(r'^2(2[2-9][1-9]|2[3-9][0-9]|[3-6][0-9]{2}|7[0-1][0-9]|720)'),
        )) {
      return FaIcon(
        FontAwesomeIcons.ccMastercard,
        color: Colors.orange.shade700,
        size: size,
      );
    } else if (cleanNumber.startsWith(RegExp(r'^3[47]'))) {
      return FaIcon(
        FontAwesomeIcons.ccAmex,
        color: Colors.cyan.shade700,
        size: size,
      );
    } else if (cleanNumber.startsWith('6011') ||
        cleanNumber.startsWith('65') ||
        cleanNumber.startsWith(RegExp(r'^64[4-9]'))) {
      return FaIcon(
        FontAwesomeIcons.ccDiscover,
        color: Colors.deepOrange.shade600,
        size: size,
      );
    } else if (cleanNumber.startsWith(RegExp(r'^35(2[89]|[3-8][0-9])'))) {
      return FaIcon(
        FontAwesomeIcons.ccJcb,
        color: Colors.green.shade700,
        size: size,
      );
    } else if (cleanNumber.startsWith(RegExp(r'^30[0-5]')) ||
        cleanNumber.startsWith('36') ||
        cleanNumber.startsWith('38')) {
      return FaIcon(
        FontAwesomeIcons.ccDinersClub,
        color: Colors.indigo.shade500,
        size: size,
      );
    }

    return Icon(Icons.credit_card_rounded, color: defaultColor, size: size);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PaymentCardModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
