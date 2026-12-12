import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import 'data/notes_repository.dart';
import 'domain/note_model.dart';

final notesRepositoryProvider = Provider<NotesRepository>((ref) {
  final db = ref.watch(databaseProvider);
  final passwordService = ref.watch(masterPasswordServiceProvider);
  final cryptoService = ref.watch(cryptoServiceProvider);
  return NotesRepository(db, passwordService, cryptoService);
});

class NotesState {
  final AsyncValue<List<NoteModel>> notes;
  final String searchQuery;

  NotesState({required this.notes, this.searchQuery = ''});

  NotesState copyWith({
    AsyncValue<List<NoteModel>>? notes,
    String? searchQuery,
  }) {
    return NotesState(
      notes: notes ?? this.notes,
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

class NotesNotifier extends StateNotifier<NotesState> {
  final Ref _ref;

  NotesNotifier(this._ref)
    : super(NotesState(notes: const AsyncValue.loading())) {
    loadNotes();
  }

  Future<void> loadNotes() async {
    state = state.copyWith(notes: const AsyncValue.loading());
    try {
      final repo = _ref.read(notesRepositoryProvider);
      final notes = await repo.getAllNotes();
      if (!mounted) return;
      state = state.copyWith(notes: AsyncValue.data(notes));
    } catch (e, st) {
      if (!mounted) return;
      state = state.copyWith(notes: AsyncValue.error(e, st));
    }
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query.trim());
  }

  void clearOnLock() {
    state = NotesState(notes: const AsyncValue.data([]), searchQuery: '');
  }

  Future<void> saveNote(NoteModel note) async {
    final repo = _ref.read(notesRepositoryProvider);
    await repo.saveNote(note);
    await loadNotes();
    _ref.read(syncNotifierProvider.notifier).syncNow();
  }

  Future<void> deleteNote(String id) async {
    final repo = _ref.read(notesRepositoryProvider);
    await repo.deleteNote(id);
    await loadNotes();
    _ref.read(syncNotifierProvider.notifier).syncNow();
  }
}

final notesProvider = StateNotifierProvider<NotesNotifier, NotesState>((ref) {
  // Watch repo so the UI refreshes when the database connection restarts
  ref.watch(notesRepositoryProvider);
  return NotesNotifier(ref);
});

final filteredNotesProvider = Provider<AsyncValue<List<NoteModel>>>((ref) {
  final state = ref.watch(notesProvider);
  return state.notes.whenData((notes) {
    final query = state.searchQuery.trim().toLowerCase();
    if (query.isEmpty) return notes;
    return notes.where((n) {
      if (n.title.toLowerCase().contains(query)) return true;
      return n.plainTextContent.toLowerCase().contains(query);
    }).toList();
  });
});
