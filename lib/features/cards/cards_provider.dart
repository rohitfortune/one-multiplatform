import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import 'data/cards_repository.dart';
import 'domain/card_model.dart';

final cardsRepositoryProvider = Provider<CardsRepository>((ref) {
  final db = ref.watch(databaseProvider);
  final passwordService = ref.watch(masterPasswordServiceProvider);
  final cryptoService = ref.watch(cryptoServiceProvider);
  return CardsRepository(db, passwordService, cryptoService);
});

class CardsState {
  final AsyncValue<List<PaymentCardModel>> cards;
  final String searchQuery;

  CardsState({required this.cards, this.searchQuery = ''});

  CardsState copyWith({
    AsyncValue<List<PaymentCardModel>>? cards,
    String? searchQuery,
  }) {
    return CardsState(
      cards: cards ?? this.cards,
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

class CardsNotifier extends StateNotifier<CardsState> {
  final CardsRepository _repository;
  final Ref _ref;

  CardsNotifier(this._repository, this._ref)
    : super(CardsState(cards: const AsyncValue.loading())) {
    loadCards();
  }

  Future<void> loadCards() async {
    state = state.copyWith(cards: const AsyncValue.loading());
    try {
      final cards = await _repository.getAllCards();
      if (!mounted) return;
      state = state.copyWith(cards: AsyncValue.data(cards));
    } catch (e, st) {
      if (!mounted) return;
      state = state.copyWith(cards: AsyncValue.error(e, st));
    }
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query.trim());
  }

  String get searchQuery => state.searchQuery;

  void clearOnLock() {
    state = CardsState(cards: const AsyncValue.data([]), searchQuery: '');
  }

  Future<void> saveCard(PaymentCardModel card) async {
    await _repository.saveCard(card);
    await loadCards();
    _ref.read(syncNotifierProvider.notifier).syncNow();
  }

  Future<void> deleteCard(String id) async {
    await _repository.deleteCard(id);
    await loadCards();
    _ref.read(syncNotifierProvider.notifier).syncNow();
  }
}

final cardsProvider =
    StateNotifierProvider<CardsNotifier, CardsState>((ref) {
      final repo = ref.watch(cardsRepositoryProvider);
      return CardsNotifier(repo, ref);
    });

final filteredCardsProvider = Provider<AsyncValue<List<PaymentCardModel>>>((
  ref,
) {
  final state = ref.watch(cardsProvider);

  return state.cards.whenData((cards) {
    final query = state.searchQuery.trim().toLowerCase();
    if (query.isEmpty) return cards;
    return cards.where((card) {
      return card.title.toLowerCase().contains(query) ||
          card.cardholderName.toLowerCase().contains(query) ||
          card.cardNumber.contains(query) ||
          (card.notes?.toLowerCase().contains(query) ?? false);
    }).toList();
  });
});
