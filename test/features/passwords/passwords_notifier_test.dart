import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:one/core/providers.dart';
import 'package:one/data/repositories/password_repository.dart';

class MockPasswordRepository extends Mock implements PasswordRepository {}

class MockRef extends Mock implements Ref {}

class MockSyncNotifier extends Mock implements SyncNotifier {}

void main() {
  late MockPasswordRepository mockRepository;
  late MockRef mockRef;
  late MockSyncNotifier mockSyncNotifier;
  late PasswordsNotifier notifier;

  final dummyItem = PasswordModel(
    id: 'test-id',
    type: 'login',
    title: 'Test Password',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  setUp(() {
    mockRepository = MockPasswordRepository();
    mockRef = MockRef();
    mockSyncNotifier = MockSyncNotifier();

    // Setup mock Ref to return our mock SyncNotifier when syncNotifierProvider.notifier is read
    when(
      () => mockRef.read(syncNotifierProvider.notifier),
    ).thenReturn(mockSyncNotifier);

    // By default, assume the repository returns an empty list for loadItems() called in constructor
    when(() => mockRepository.getAllItems()).thenAnswer((_) async => []);

    notifier = PasswordsNotifier(mockRepository, mockRef);
  });

  group('PasswordsNotifier', () {
    test('initial state loads items successfully', () async {
      // The constructor calls loadItems(). We wait for microtasks to flush.
      await Future.delayed(Duration.zero);

      expect(notifier.state, isA<AsyncData<List<PasswordModel>>>());
      expect(notifier.state.value, isEmpty);
      verify(() => mockRepository.getAllItems()).called(1);
    });

    test('loadItems handles errors correctly', () async {
      when(
        () => mockRepository.getAllItems(),
      ).thenThrow(Exception('Failed to load'));

      await notifier.loadItems();

      expect(notifier.state, isA<AsyncError<List<PasswordModel>>>());
    });

    test(
      'saveItem saves to repository, reloads, and triggers syncNow',
      () async {
        // Setup successful save
        when(() => mockRepository.saveItem(dummyItem)).thenAnswer((_) async {});
        when(
          () => mockRepository.getAllItems(),
        ).thenAnswer((_) async => [dummyItem]);
        when(() => mockSyncNotifier.syncNow()).thenAnswer((_) async {});

        await notifier.saveItem(dummyItem);

        // Verify save occurred
        verify(() => mockRepository.saveItem(dummyItem)).called(1);

        // Verify reload occurred (1 from constructor + 1 from saveItem)
        verify(() => mockRepository.getAllItems()).called(2);

        // Verify sync was triggered exactly once
        verify(() => mockSyncNotifier.syncNow()).called(1);

        // Verify state was updated
        expect(notifier.state.value, [dummyItem]);
      },
    );

    test(
      'deleteItem deletes from repository, reloads, and triggers syncNow',
      () async {
        when(
          () => mockRepository.deleteItem('test-id'),
        ).thenAnswer((_) async {});
        when(() => mockRepository.getAllItems()).thenAnswer((_) async => []);
        when(() => mockSyncNotifier.syncNow()).thenAnswer((_) async {});

        await notifier.deleteItem('test-id');

        verify(() => mockRepository.deleteItem('test-id')).called(1);
        verify(() => mockRepository.getAllItems()).called(2);
        verify(() => mockSyncNotifier.syncNow()).called(1);
      },
    );

    test(
      'setSearchQuery updates searchQuery and triggers state update',
      () async {
        await Future.delayed(Duration.zero); // Wait for initial load

        notifier.setSearchQuery('Test');

        // The query should be lowercased
        expect(notifier.searchQuery, 'test');
      },
    );
  });
}
