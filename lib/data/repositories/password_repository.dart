import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../core/security/master_password_service.dart';
import '../../core/security/crypto_service.dart';
import '../database/database.dart';

class PasswordModel {
  final String id;
  final String type; // Keeping this for backwards compatibility
  final String title;
  final String? username;
  final String? password;
  final String? url;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  PasswordModel({
    required this.id,
    required this.type,
    required this.title,
    this.username,
    this.password,
    this.url,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  PasswordModel copyWith({
    String? id,
    String? type,
    String? title,
    String? username,
    String? password,
    String? url,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PasswordModel(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      username: username ?? this.username,
      password: password ?? this.password,
      url: url ?? this.url,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PasswordModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}

class PasswordRepository {
  final AppDatabase? _db;
  final MasterPasswordService _passwordService;
  final CryptoService _crypto;

  PasswordRepository(this._db, this._passwordService, this._crypto);

  Future<PasswordModel> _decryptItem(Password item) async {
    final key = _passwordService.activeKey;
    if (key == null) throw Exception('Vault is locked');

    final title = await _crypto.decryptData(item.encryptedTitle, key);
    final username = item.encryptedUsername != null
        ? await _crypto.decryptData(item.encryptedUsername!, key)
        : null;
    final password = item.encryptedPassword != null
        ? await _crypto.decryptData(item.encryptedPassword!, key)
        : null;
    final url = item.encryptedUrl != null
        ? await _crypto.decryptData(item.encryptedUrl!, key)
        : null;
    final notes = item.encryptedNotes != null
        ? await _crypto.decryptData(item.encryptedNotes!, key)
        : null;

    return PasswordModel(
      id: item.id,
      type: item.type,
      title: title,
      username: username,
      password: password,
      url: url,
      notes: notes,
      createdAt: item.createdAt,
      updatedAt: item.updatedAt,
    );
  }

  Future<List<PasswordModel>> getAllItems() async {
    final db = _db;
    if (db == null) return [];

    final items = await (db.select(
      db.passwords,
    )..where((t) => t.isDeleted.equals(false))).get();
    final decryptedItems = <PasswordModel>[];

    for (final item in items) {
      try {
        decryptedItems.add(await _decryptItem(item));
      } catch (e) {
        // Log failure to decrypt specific item, continue with rest
        debugPrint('Failed to decrypt item ${item.id}: $e');
      }
    }

    // Sort by updatedAt descending (newest first)
    decryptedItems.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    return decryptedItems;
  }

  Future<void> saveItem(PasswordModel model) async {
    final db = _db;
    if (db == null) throw Exception('Vault is locked');
    final key = _passwordService.activeKey;
    if (key == null) throw Exception('Vault is locked');

    final encryptedTitle = await _crypto.encryptData(model.title, key);
    final encryptedUsername = model.username != null
        ? await _crypto.encryptData(model.username!, key)
        : null;
    final encryptedPassword = model.password != null
        ? await _crypto.encryptData(model.password!, key)
        : null;
    final encryptedUrl = model.url != null
        ? await _crypto.encryptData(model.url!, key)
        : null;
    final encryptedNotes = model.notes != null
        ? await _crypto.encryptData(model.notes!, key)
        : null;

    final id = model.id.isEmpty ? const Uuid().v4() : model.id;
    final now = DateTime.now();

    final companion = PasswordsCompanion(
      id: Value(id),
      type: Value(model.type),
      encryptedTitle: Value(encryptedTitle),
      encryptedUsername: Value(encryptedUsername),
      encryptedPassword: Value(encryptedPassword),
      encryptedUrl: Value(encryptedUrl),
      encryptedNotes: Value(encryptedNotes),
      createdAt: Value(model.id.isEmpty ? now : model.createdAt),
      updatedAt: Value(model.id.isEmpty ? now : model.updatedAt),
      isDeleted: const Value(false),
    );

    await db.into(db.passwords).insertOnConflictUpdate(companion);
  }

  Future<void> deleteItem(String id) async {
    final db = _db;
    if (db == null) throw Exception('Vault is locked');

    final companion = PasswordsCompanion(
      isDeleted: const Value(true),
      updatedAt: Value(DateTime.now()),
    );
    await (db.update(
      db.passwords,
    )..where((t) => t.id.equals(id))).write(companion);
  }
}
