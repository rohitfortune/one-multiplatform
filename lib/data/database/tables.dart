import 'package:drift/drift.dart';

@DataClassName('Password')
class Passwords extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()(); // e.g. 'login', 'card', 'secure_note'

  // Encrypted fields stored as Base64 strings (containing nonce + ciphertext + mac)
  TextColumn get encryptedTitle => text()();
  TextColumn get encryptedUsername => text().nullable()();
  TextColumn get encryptedPassword => text().nullable()();
  TextColumn get encryptedUrl => text().nullable()();
  TextColumn get encryptedNotes => text().nullable()();

  // Plaintext metadata for sync/merge
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SecureNote')
class SecureNotes extends Table {
  TextColumn get id => text()();

  TextColumn get encryptedTitle => text()();
  TextColumn get encryptedContent => text()();

  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('OfflineFile')
class OfflineFiles extends Table {
  TextColumn get id => text()(); // Cloud file ID
  TextColumn get systemType => text()(); // 'gdrive' or 'onedrive'
  TextColumn get localPath => text()(); // Absolute path to the downloaded file
  TextColumn get name => text()(); // Original file name
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PaymentCard')
class PaymentCards extends Table {
  TextColumn get id => text()();

  TextColumn get encryptedTitle => text()();
  TextColumn get encryptedCardholderName => text()();
  TextColumn get encryptedCardNumber => text()();
  TextColumn get encryptedExpiryDate => text()();
  TextColumn get encryptedCvv => text()();
  TextColumn get encryptedPin => text().nullable()();
  TextColumn get encryptedNotes => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}
