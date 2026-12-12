import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import '../../../../core/providers.dart';

class PdfEmbedBuilder extends EmbedBuilder {
  @override
  String get key => 'pdf';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final pdfUrl = embedContext.node.value.data.toString();
    return _CachedPdfEmbedWidget(pdfUrl: pdfUrl);
  }
}

class _CachedPdfEmbedWidget extends ConsumerStatefulWidget {
  final String pdfUrl;
  const _CachedPdfEmbedWidget({required this.pdfUrl});

  @override
  ConsumerState<_CachedPdfEmbedWidget> createState() =>
      _CachedPdfEmbedWidgetState();
}

class _CachedPdfEmbedWidgetState extends ConsumerState<_CachedPdfEmbedWidget> {
  Future<File>? _fileFuture;

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void didUpdateWidget(covariant _CachedPdfEmbedWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pdfUrl != widget.pdfUrl) {
      _loadFile();
    }
  }

  void _loadFile() {
    final mediaService = ref.read(mediaStorageServiceProvider);
    final key = ref.read(masterPasswordServiceProvider).activeKey;
    _fileFuture = () async {
      final rawFile = await mediaService.resolveMediaFile(widget.pdfUrl);
      return await mediaService.getDecryptedFile(rawFile, key: key);
    }();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File>(
      future: _fileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData &&
            snapshot.data!.existsSync()) {
          return PdfAttachmentWidget(file: snapshot.data!);
        }
        if (snapshot.hasError) {
          return const ListTile(
            leading: Icon(Icons.picture_as_pdf, color: Colors.grey),
            title: Text("Failed to load PDF"),
          );
        }
        return const SizedBox(
          height: 60,
          child: Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Text(
                  "Decrypting PDF...",
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PdfAttachmentWidget extends StatelessWidget {
  final File file;

  const PdfAttachmentWidget({super.key, required this.file});

  void _sharePdf(BuildContext context) async {
    try {
      if (!await file.exists()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'PDF file is not available. Please re-open the note.',
              ),
            ),
          );
        }
        return;
      }
      if (!context.mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final origin = (box != null && box.hasSize && !box.size.isEmpty)
          ? box.localToGlobal(Offset.zero) & box.size
          : (MediaQuery.maybeOf(context) != null
              ? Rect.fromLTWH(
                  MediaQuery.of(context).size.width / 2,
                  MediaQuery.of(context).size.height / 2,
                  1,
                  1,
                )
              : const Rect.fromLTWH(0, 0, 100, 100));
      await Share.shareXFiles(
        [XFile(file.path)],
        text: p.basename(file.path),
        sharePositionOrigin: origin,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to share PDF: $e')));
      }
    }
  }

  void _openPdf(BuildContext context) async {
    try {
      if (!await file.exists()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'PDF file is not available. Please re-open the note.',
              ),
            ),
          );
        }
        return;
      }
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open PDF: ${result.message}')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to open PDF: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fileName = p.basename(file.path);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: ListTile(
        leading: const Icon(Icons.picture_as_pdf, color: Colors.red, size: 40),
        title: Text(fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: const Text('PDF Document'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.share),
              tooltip: 'Share PDF',
              onPressed: () => _sharePdf(context),
            ),
            IconButton(
              icon: const Icon(Icons.open_in_new),
              tooltip: 'Open PDF',
              onPressed: () => _openPdf(context),
            ),
          ],
        ),
        onTap: () => _openPdf(context),
      ),
    );
  }
}
