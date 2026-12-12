import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../../core/security/master_password_service.dart';
import '../../../core/security/crypto_service.dart';
import '../../../data/database/database.dart';
import '../domain/note_model.dart';

class NotesRepository {
  final AppDatabase? _db;
  final MasterPasswordService _passwordService;
  final CryptoService _crypto;

  NotesRepository(this._db, this._passwordService, this._crypto);

  Future<NoteModel> _decryptNote(SecureNote item) async {
    final key = _passwordService.activeKey;
    if (key == null) throw Exception('Vault is locked');

    final title = await _crypto.decryptData(item.encryptedTitle, key);
    final content = await _crypto.decryptData(item.encryptedContent, key);

    return NoteModel(
      id: item.id,
      title: title,
      content: content,
      createdAt: item.createdAt,
      updatedAt: item.updatedAt,
    );
  }

  Future<List<NoteModel>> getAllNotes() async {
    final db = _db;
    if (db == null) return [];

    final items = await (db.select(
      db.secureNotes,
    )..where((t) => t.isDeleted.equals(false))).get();
    final decryptedItems = <NoteModel>[];

    for (final item in items) {
      try {
        decryptedItems.add(await _decryptNote(item));
      } catch (e) {
        // Log failure to decrypt specific item, continue with rest
        debugPrint('Failed to decrypt note ${item.id}: $e');
      }
    }

    // Sort by updatedAt descending (newest first)
    decryptedItems.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    return decryptedItems;
  }

  Future<void> saveNote(NoteModel note) async {
    final db = _db;
    if (db == null) throw Exception('Vault is locked');
    final key = _passwordService.activeKey;
    if (key == null) throw Exception('Vault is locked');

    final encryptedTitle = await _crypto.encryptData(note.title, key);
    final encryptedContent = await _crypto.encryptData(note.content, key);

    final id = note.id.isEmpty ? const Uuid().v4() : note.id;
    final now = DateTime.now();

    final companion = SecureNotesCompanion(
      id: Value(id),
      encryptedTitle: Value(encryptedTitle),
      encryptedContent: Value(encryptedContent),
      createdAt: Value(note.id.isEmpty ? now : note.createdAt),
      updatedAt: Value(note.id.isEmpty ? now : note.updatedAt),
      isDeleted: const Value(false),
    );

    await db.into(db.secureNotes).insertOnConflictUpdate(companion);
  }

  Future<void> deleteNote(String id) async {
    final db = _db;
    if (db == null) throw Exception('Vault is locked');

    final companion = SecureNotesCompanion(
      isDeleted: const Value(true),
      updatedAt: Value(DateTime.now()),
    );
    await (db.update(
      db.secureNotes,
    )..where((t) => t.id.equals(id))).write(companion);
  }
}
