import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:one/features/file_manager/services/local_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalStorageService full coverage', () {
    late Directory tempRoot;
    late LocalStorageService service;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('local_storage_test_');
      service = LocalStorageService(customRootDirectory: tempRoot.path);
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('getRootDirectory, getDirectoryContents, recent, and getStorageSpace', () async {
      // Default root via path_provider
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempRoot.path,
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
      });
      final defaultService = LocalStorageService();
      expect(await defaultService.getRootDirectory(), tempRoot.path);

      // Populate root with Documents/ and a file
      final docsDir = Directory(p.join(tempRoot.path, 'Documents'))..createSync();
      await File(p.join(docsDir.path, 'doc.txt')).writeAsString('doc');
      await File(p.join(docsDir.path, '.hidden')).writeAsString('hide');
      await File(p.join(tempRoot.path, 'alpha.txt')).writeAsString('a');

      final rootItems = await service.getDirectoryContents(tempRoot.path);
      expect(rootItems.first.id, 'recent');
      expect(rootItems.any((e) => e.name == 'Documents' && e.isDirectory), isTrue);
      expect(rootItems.any((e) => e.name == 'alpha.txt' && !e.isDirectory), isTrue);

      final recentItems = await service.getDirectoryContents('recent');
      expect(recentItems.any((e) => e.name == 'doc.txt'), isTrue);
      expect(recentItems.any((e) => e.name == '.hidden'), isFalse);

      await expectLater(
        () => service.getDirectoryContents(p.join(tempRoot.path, 'missing')),
        throwsException,
      );

      final space = await service.getStorageSpace();
      expect(space.keys, containsAll(['total', 'used', 'available']));
    });

    test('createFolder, renameItem, moveItems, copyItems, shareItems', () async {
      final folder = await service.createFolder(tempRoot.path, 'MyFolder');
      expect(Directory(folder).existsSync(), isTrue);
      await expectLater(
        () => service.createFolder(tempRoot.path, '..'),
        throwsArgumentError,
      );

      final file = File(p.join(folder, 'test.txt'));
      await file.writeAsString('hello');

      // Case-only rename + normal rename
      await service.renameItem(file.path, 'Test.txt');
      await service.renameItem(p.join(folder, 'Test.txt'), 'renamed.txt');
      expect(File(p.join(folder, 'renamed.txt')).existsSync(), isTrue);
      await expectLater(
        () => service.renameItem(p.join(folder, 'renamed.txt'), '.'),
        throwsArgumentError,
      );

      // Copy file and folder
      final destDir = await service.createFolder(tempRoot.path, 'Dest');
      await service.copyItems([p.join(folder, 'renamed.txt'), folder], destDir);
      expect(File(p.join(destDir, 'renamed.txt')).existsSync(), isTrue);
      expect(File(p.join(destDir, 'MyFolder', 'renamed.txt')).existsSync(), isTrue);

      // Circular copy throws
      await expectLater(
        () => service.copyItems([folder], folder),
        throwsArgumentError,
      );

      // Move file and folder
      final moveDest = await service.createFolder(tempRoot.path, 'MoveDest');
      await service.moveItems([p.join(destDir, 'renamed.txt'), folder], moveDest);
      expect(File(p.join(moveDest, 'renamed.txt')).existsSync(), isTrue);
      expect(Directory(p.join(moveDest, 'MyFolder')).existsSync(), isTrue);

      // Circular move throws
      await expectLater(
        () => service.moveItems([moveDest], p.join(moveDest, 'MyFolder')),
        throwsArgumentError,
      );

      expect(await service.shareItems(['/a/b']), ['/a/b']);
    });

    test('trashItems, getTrashedItems, restoreItem, permanentlyDelete, emptyTrash', () async {
      final f1 = File(p.join(tempRoot.path, 'one.txt'))..writeAsStringSync('1');
      final f2 = File(p.join(tempRoot.path, 'two.txt'))..writeAsStringSync('2');
      final d1 = Directory(p.join(tempRoot.path, 'dir'))..createSync();

      await service.trashItems([f1.path, f2.path, d1.path]);
      final trashed = await service.getTrashedItems();
      expect(trashed.length, 3);

      // Recreate one.txt so restoreItem hits collision branch
      await File(f1.path).writeAsString('new');
      final f1Trash = trashed.firstWhere((t) => t.fileItem.name == 'one.txt');
      await service.restoreItem(f1Trash.fileItem.path!);
      final restoredFiles = tempRoot
          .listSync()
          .where((e) => p.basename(e.path).startsWith('one_restored_'));
      expect(restoredFiles.length, 1);

      // Permanently delete f2
      final f2Trash = trashed.firstWhere((t) => t.fileItem.name == 'two.txt');
      await service.permanentlyDelete(f2Trash.fileItem.path!);
      expect((await service.getTrashedItems()).length, 1);

      // Empty trash
      await service.emptyTrash();
      expect(await service.getTrashedItems(), isEmpty);
    });

    test('compressItems and extractArchive (including Zip Slip guard)', () async {
      final srcDir = Directory(p.join(tempRoot.path, 'zip_src'))..createSync();
      final f1 = File(p.join(srcDir.path, 'a.txt'))..writeAsStringSync('aaa');
      final sub = Directory(p.join(srcDir.path, 'sub'))..createSync();
      await File(p.join(sub.path, 'b.txt')).writeAsString('bbb');

      final zipPath = p.join(tempRoot.path, 'out.zip');
      await service.compressItems([f1.path, sub.path], zipPath);
      expect(File(zipPath).existsSync(), isTrue);

      final extractDir = p.join(tempRoot.path, 'extracted');
      await service.extractArchive(zipPath, extractDir);
      expect(File(p.join(extractDir, 'a.txt')).readAsStringSync(), 'aaa');
      expect(File(p.join(extractDir, 'sub', 'b.txt')).readAsStringSync(), 'bbb');

      // Zip Slip attack test
      final evilArchive = Archive()
        ..addFile(ArchiveFile('../evil.txt', 4, [1, 2, 3, 4]));
      final evilZipBytes = ZipEncoder().encode(evilArchive)!;
      final evilZipPath = p.join(tempRoot.path, 'evil.zip');
      await File(evilZipPath).writeAsBytes(evilZipBytes);

      await expectLater(
        () => service.extractArchive(evilZipPath, extractDir),
        throwsA(isA<FileSystemException>()),
      );
    });
  });
}
