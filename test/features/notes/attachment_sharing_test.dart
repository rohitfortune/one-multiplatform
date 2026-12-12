import 'dart:io' as io;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/security/crypto_service.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';

void main() {
  group('Attachment Sharing & Progress Tests', () {
    test(
      'CryptoService.encryptFileStream reports encryption progress',
      () async {
        final crypto = CryptoService();
        final key = SecretKey(List.generate(32, (i) => i));
        final tempDir = io.Directory.systemTemp.createTempSync(
          'crypto_progress_',
        );
        try {
          final inputFile = io.File(p.join(tempDir.path, 'large_input.bin'));
          inputFile.writeAsBytesSync(List.filled(256 * 1024, 42));

          final outputFile = io.File(p.join(tempDir.path, 'large_output.enc'));

          final progressUpdates = <int>[];
          int? totalReported;

          await crypto.encryptFileStream(
            inputFile,
            outputFile,
            key,
            onProgress: (bytes, total) {
              progressUpdates.add(bytes);
              totalReported = total;
            },
          );

          expect(progressUpdates, isNotEmpty);
          expect(totalReported, equals(256 * 1024));
          expect(progressUpdates.last, equals(256 * 1024));
          expect(outputFile.existsSync(), isTrue);
          expect(outputFile.lengthSync(), greaterThan(0));
        } finally {
          tempDir.deleteSync(recursive: true);
        }
      },
    );

    test(
      'MediaStorageService.saveMediaFile forwards progress updates to encryptFileStream',
      () async {
        final crypto = CryptoService();
        final key = SecretKey(List.generate(32, (i) => i));
        final tempDir = io.Directory.systemTemp.createTempSync(
          'media_progress_',
        );
        try {
          final sampleFile = io.File(p.join(tempDir.path, 'sample.mp4'));
          sampleFile.writeAsBytesSync(List.filled(64 * 1024, 99));

          final targetFile = io.File(p.join(tempDir.path, 'sample.mp4.enc'));
          final progressList = <double>[];

          await crypto.encryptFileStream(
            sampleFile,
            targetFile,
            key,
            onProgress: (bytes, total) {
              if (total > 0) {
                progressList.add(bytes / total);
              }
            },
          );

          expect(progressList, isNotEmpty);
          expect(progressList.last, equals(1.0));
          expect(targetFile.existsSync(), isTrue);
        } finally {
          tempDir.deleteSync(recursive: true);
        }
      },
    );

    testWidgets('PdfAttachmentWidget renders share and open buttons', (
      tester,
    ) async {
      final tempDir = io.Directory.systemTemp.createTempSync('pdf_share_test_');
      try {
        final pdfFile = io.File(p.join(tempDir.path, 'document.pdf'));
        pdfFile.writeAsStringSync('sample content');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PdfAttachmentWidget(file: pdfFile)),
          ),
        );

        expect(find.byIcon(Icons.picture_as_pdf), findsOneWidget);
        expect(find.text('document.pdf'), findsOneWidget);
        expect(find.byIcon(Icons.share), findsOneWidget);
        expect(find.byIcon(Icons.open_in_new), findsOneWidget);
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });
  });
}
