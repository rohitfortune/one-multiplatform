import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../domain/note_model.dart';
import '../notes_provider.dart';
import 'drawing_screen.dart';
import '../../../core/providers.dart';
import 'widgets/video_embed_builder.dart';
import 'widgets/pdf_embed_builder.dart';

class NoteEditorScreen extends ConsumerStatefulWidget {
  final NoteModel? note; // Null if creating a new note

  const NoteEditorScreen({super.key, this.note});

  @override
  ConsumerState<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends ConsumerState<NoteEditorScreen> {
  late QuillController _controller;
  final TextEditingController _titleController = TextEditingController();
  final FocusNode _editorFocusNode = FocusNode();

  int _toolbarTab = 0;
  bool _isDeleting = false;
  bool _isSaving = false;
  bool _hasSaved = false;
  bool _isUploading = false;
  double? _uploadProgress;
  bool _isUploadCancelled = false;
  late String _noteId;
  late DateTime _createdAt;

  int get _safeInsertionIndex {
    final rawOffset = _controller.selection.baseOffset;
    final docLength = _controller.document.length;
    return rawOffset < 0 ? (docLength > 0 ? docLength - 1 : 0) : rawOffset;
  }

  int get _safeInsertionLength {
    final rawOffset = _controller.selection.baseOffset;
    return rawOffset < 0
        ? 0
        : math.max(0, _controller.selection.extentOffset - rawOffset);
  }

  @override
  void initState() {
    super.initState();
    _noteId = widget.note?.id ?? const Uuid().v4();
    _createdAt = widget.note?.createdAt ?? DateTime.now();

    if (widget.note != null) {
      _titleController.text = widget.note!.title;
      try {
        final doc = Document.fromJson(jsonDecode(widget.note!.content));
        _controller = QuillController(
          document: doc,
          selection: const TextSelection.collapsed(offset: 0),
        );
      } catch (e) {
        // Fallback for corrupted/empty data
        _controller = QuillController.basic();
      }
    } else {
      _controller = QuillController.basic();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _titleController.dispose();
    _editorFocusNode.dispose();
    super.dispose();
  }

  Future<void> _autoSave() async {
    if (_isDeleting || _isSaving) return;
    _isSaving = true;
    try {
      final title = _titleController.text.trim();
      final plainText = _controller.document.toPlainText().trim();
      if (title.isEmpty &&
          plainText.isEmpty &&
          widget.note == null &&
          !_hasSaved) {
        return;
      }
      final effectiveTitle = title.isEmpty ? 'Untitled Note' : title;
      final content = jsonEncode(_controller.document.toDelta().toJson());

      final note = NoteModel(
        id: _noteId,
        title: effectiveTitle,
        content: content,
        createdAt: _createdAt,
        updatedAt: DateTime.now(),
      );

      _hasSaved = true;
      if (!mounted) return;
      await ref.read(notesProvider.notifier).saveNote(note);
    } catch (e) {
      debugPrint('Failed to auto-save note: $e');
    } finally {
      _isSaving = false;
    }
  }

  Future<void> _deleteNote() async {
    if (widget.note == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Note'),
        content: Text(
          'Are you sure you want to delete "${widget.note!.title}"? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      _isDeleting = true;
      await ref.read(notesProvider.notifier).deleteNote(widget.note!.id);
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }

  Future<String?> _saveMediaWithProgress({
    required File file,
  }) async {
    final mediaStorageService = ref.read(mediaStorageServiceProvider);
    final key = ref.read(masterPasswordServiceProvider).activeKey;

    if (!mounted) return null;

    _isUploadCancelled = false;
    setState(() {
      _isUploading = true;
      _uploadProgress = 0.0;
    });

    try {
      final savedPath = await mediaStorageService.saveMediaFile(
        file,
        key: key,
        onProgress: (bytes, total) {
          if (!_isUploading || _isUploadCancelled) return;
          if (total > 0 && mounted) {
            setState(() {
              _uploadProgress = (bytes / total).clamp(0.0, 1.0);
            });
          }
        },
      );

      if (_isUploadCancelled || !mounted) {
        try {
          final target = File(savedPath);
          if (await target.exists()) {
            await target.delete();
          }
        } catch (_) {}
        return null;
      }

      return savedPath;
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadProgress = null;
        });
      }
    }
  }

  Future<void> _insertImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        final savedPath = await _saveMediaWithProgress(file: file);
        if (savedPath == null) return;

        final index = _safeInsertionIndex;
        final length = _safeInsertionLength;
        _controller.replaceText(
          index,
          length,
          BlockEmbed.image(savedPath),
          null,
        );

        // Automatically add a newline after the image to prevent the cursor from getting trapped
        _controller.replaceText(index + 1, 0, '\n', null);
        _controller.updateSelection(
          TextSelection.collapsed(offset: index + 2),
          ChangeSource.local,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to attach image: $e')));
      }
    }
  }

  Future<void> _insertVideo() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.video);
      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        final savedPath = await _saveMediaWithProgress(file: file);
        if (savedPath == null) return;

        final index = _safeInsertionIndex;
        final length = _safeInsertionLength;
        _controller.replaceText(
          index,
          length,
          BlockEmbed.video(savedPath),
          null,
        );

        // Automatically add a newline after the video to prevent the cursor from getting trapped
        _controller.replaceText(index + 1, 0, '\n', null);
        _controller.updateSelection(
          TextSelection.collapsed(offset: index + 2),
          ChangeSource.local,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to attach video: $e')));
      }
    }
  }

  Future<void> _insertPdf() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        final savedPath = await _saveMediaWithProgress(file: file);
        if (savedPath == null) return;

        final index = _safeInsertionIndex;
        final length = _safeInsertionLength;
        _controller.replaceText(
          index,
          length,
          BlockEmbed.custom(CustomBlockEmbed('pdf', savedPath)),
          null,
        );

        _controller.replaceText(index + 1, 0, '\n', null);
        _controller.updateSelection(
          TextSelection.collapsed(offset: index + 2),
          ChangeSource.local,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to attach PDF: $e')));
      }
    }
  }

  Future<void> _insertSketch() async {
    try {
      final result = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (context) => const DrawingScreen()),
      );

      if (result != null) {
        final index = _safeInsertionIndex;
        final length = _safeInsertionLength;
        _controller.replaceText(
          index,
          length,
          CustomBlockEmbed('sketch', result),
          null,
        );

        // Automatically add a newline after the canvas to prevent the cursor from getting trapped
        _controller.replaceText(index + 1, 0, '\n', null);
        _controller.updateSelection(
          TextSelection.collapsed(offset: index + 2),
          ChangeSource.local,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to insert sketch: $e')));
      }
    }
  }

  Widget _buildTab(int index, String label, IconData icon, ThemeData theme) {
    final isSelected = _toolbarTab == index;
    return InkWell(
      onTap: () => setState(() => _toolbarTab = index),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isSelected
                  ? theme.colorScheme.primary
                  : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_isUploading) {
          final confirmLeave = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(
                'Attachment in Progress',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              content: const Text(
                'A file is currently being attached. Leaving now will cancel the attachment. Do you want to cancel and exit?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Wait'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Cancel & Exit'),
                ),
              ],
            ),
          );
          if (confirmLeave != true || !context.mounted) return;
          _isUploadCancelled = true;
        }
        if (!_isDeleting) {
          await _autoSave();
        }
        if (context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              hintText: 'Note Title',
              border: InputBorder.none,
            ),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.draw_outlined),
              tooltip: 'Sketch',
              onPressed: _insertSketch,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              tooltip: 'More options',
              onSelected: (value) {
                if (value == 'video') {
                  _insertVideo();
                } else if (value == 'pdf') {
                  _insertPdf();
                } else if (value == 'image') {
                  _insertImage();
                } else if (value == 'delete') {
                  _deleteNote();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'image',
                  child: Row(
                    children: [
                      Icon(Icons.image_outlined),
                      SizedBox(width: 12),
                      Text('Insert Image'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'video',
                  child: Row(
                    children: [
                      Icon(Icons.movie_outlined),
                      SizedBox(width: 12),
                      Text('Insert Video'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'pdf',
                  child: Row(
                    children: [
                      Icon(Icons.picture_as_pdf_outlined),
                      SizedBox(width: 12),
                      Text('Insert PDF'),
                    ],
                  ),
                ),
                if (widget.note != null) ...[
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Delete Note',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Container(
              color: theme.colorScheme.surfaceContainerHighest,
              child: Row(
                children: [
                  Expanded(
                    child: _buildTab(0, 'Text', Icons.text_format, theme),
                  ),
                  Expanded(
                    child: _buildTab(
                      1,
                      'Paragraph',
                      Icons.format_align_left,
                      theme,
                    ),
                  ),
                  Expanded(
                    child: _buildTab(
                      2,
                      'Insert',
                      Icons.add_circle_outline,
                      theme,
                    ),
                  ),
                ],
              ),
            ),
            if (_toolbarTab == 0)
              QuillSimpleToolbar(
                controller: _controller,
                config: const QuillSimpleToolbarConfig(
                  multiRowsDisplay: false,
                  // Text tools
                  showBoldButton: true,
                  showItalicButton: true,
                  showUnderLineButton: true,
                  showStrikeThrough: true,
                  showFontFamily: true,
                  showFontSize: true,
                  showColorButton: true,
                  showBackgroundColorButton: true,
                  showClearFormat: true,
                  // Disable others
                  showAlignmentButtons: false,
                  showDirection: false,
                  showIndent: false,
                  showListNumbers: false,
                  showListBullets: false,
                  showListCheck: false,
                  showCodeBlock: false,
                  showQuote: false,
                  showLink: false,
                  showHeaderStyle: false,
                  showSubscript: false,
                  showSuperscript: false,
                  showSearchButton: false,
                  showInlineCode: false,
                ),
              ),
            if (_toolbarTab == 1)
              QuillSimpleToolbar(
                controller: _controller,
                config: const QuillSimpleToolbarConfig(
                  multiRowsDisplay: false,
                  // Paragraph tools
                  showAlignmentButtons: true,
                  showDirection: true,
                  showIndent: true,
                  showListNumbers: true,
                  showListBullets: true,
                  showListCheck: true,
                  // Disable others
                  showBoldButton: false,
                  showItalicButton: false,
                  showUnderLineButton: false,
                  showStrikeThrough: false,
                  showFontFamily: false,
                  showFontSize: false,
                  showColorButton: false,
                  showBackgroundColorButton: false,
                  showClearFormat: false,
                  showCodeBlock: false,
                  showQuote: false,
                  showLink: false,
                  showHeaderStyle: false,
                  showSubscript: false,
                  showSuperscript: false,
                  showSearchButton: false,
                  showInlineCode: false,
                ),
              ),
            if (_toolbarTab == 2)
              QuillSimpleToolbar(
                controller: _controller,
                config: const QuillSimpleToolbarConfig(
                  multiRowsDisplay: false,
                  // Insert tools
                  showCodeBlock: true,
                  showQuote: true,
                  showLink: true,
                  showHeaderStyle: true,
                  showSubscript: true,
                  showSuperscript: true,
                  showSearchButton: true,
                  showInlineCode: true,
                  // Disable others
                  showBoldButton: false,
                  showItalicButton: false,
                  showUnderLineButton: false,
                  showStrikeThrough: false,
                  showFontFamily: false,
                  showFontSize: false,
                  showColorButton: false,
                  showBackgroundColorButton: false,
                  showClearFormat: false,
                  showAlignmentButtons: false,
                  showDirection: false,
                  showIndent: false,
                  showListNumbers: false,
                  showListBullets: false,
                  showListCheck: false,
                ),
              ),
            if (_isUploading)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 6.0,
                ),
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'attaching. please wait',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: (_uploadProgress != null && _uploadProgress! > 0)
                            ? _uploadProgress
                            : null,
                        minHeight: 3.0,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 8.0,
                ),
                child: QuillEditor.basic(
                  controller: _controller,
                  config: QuillEditorConfig(
                    contentInsertionConfiguration: ContentInsertionConfiguration(
                      allowedMimeTypes: const <String>[
                        'image/png',
                        'image/jpeg',
                        'image/jpg',
                        'image/gif',
                        'image/webp',
                        'image/bmp',
                        'image/heic',
                        'image/heif',
                        'image/tiff',
                        'video/mp4',
                        'video/quicktime',
                      ],
                      onContentInserted: (KeyboardInsertedContent content) async {
                        if (content.data != null) {
                          final mimeType = content.mimeType;
                          if (mimeType.startsWith('video/')) {
                            // Save it locally
                            final tempFile = File(
                              '${Directory.systemTemp.path}/pasted_video_${DateTime.now().millisecondsSinceEpoch}',
                            );
                            try {
                              await tempFile.writeAsBytes(content.data!);
                              final savedPath = await _saveMediaWithProgress(
                                file: tempFile,
                              );
                              if (savedPath != null) {
                                final index = _controller.selection.baseOffset;
                                final length =
                                    _controller.selection.extentOffset - index;
                                _controller.replaceText(
                                  index,
                                  length,
                                  BlockEmbed.video(savedPath),
                                  null,
                                );
                              }
                            } finally {
                              try {
                                if (tempFile.existsSync()) {
                                  tempFile.deleteSync();
                                }
                              } catch (_) {}
                            }
                          } else {
                            // Save image securely via MediaStorageService
                            final tempFile = File(
                              '${Directory.systemTemp.path}/pasted_img_${DateTime.now().millisecondsSinceEpoch}',
                            );
                            try {
                              await tempFile.writeAsBytes(content.data!);
                              final savedPath = await _saveMediaWithProgress(
                                file: tempFile,
                              );
                              if (savedPath != null) {
                                final index = _controller.selection.baseOffset;
                                final length =
                                    _controller.selection.extentOffset - index;
                                _controller.replaceText(
                                  index,
                                  length,
                                  BlockEmbed.image(savedPath),
                                  null,
                                );
                              }
                            } finally {
                              try {
                                if (tempFile.existsSync()) {
                                  tempFile.deleteSync();
                                }
                              } catch (_) {}
                            }
                          }
                        }
                      },
                    ),
                    embedBuilders: [
                      ImageEmbedBuilder(controller: _controller),
                      VideoEmbedBuilder(),
                      PdfEmbedBuilder(),
                      SketchEmbedBuilder(controller: _controller),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ImageEmbedBuilder extends EmbedBuilder {
  final QuillController controller;

  ImageEmbedBuilder({required this.controller});

  @override
  String get key => 'image';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    String imageUrl = embedContext.node.value.data?.toString() ?? '';
    double? width;
    int rotation = 0;
    bool flipX = false;
    bool flipY = false;

    if (imageUrl.contains('?')) {
      final parts = imageUrl.split('?');
      imageUrl = parts[0];
      final queryParams = Uri.splitQueryString(parts[1]);
      if (queryParams.containsKey('width')) {
        width = double.tryParse(queryParams['width']!);
      }
      if (queryParams.containsKey('rotation')) {
        rotation = int.tryParse(queryParams['rotation']!) ?? 0;
      }
      if (queryParams.containsKey('flipX')) {
        flipX = queryParams['flipX'] == 'true';
      }
      if (queryParams.containsKey('flipY')) {
        flipY = queryParams['flipY'] == 'true';
      }
    }

    final imageWidget = DecryptedImageWidget(
      rawUrl: imageUrl,
      fit: BoxFit.contain,
    );

    return ResizableImage(
      imageWidget: imageWidget,
      baseImageUrl: imageUrl,
      initialWidth: width,
      initialRotation: rotation,
      initialFlipX: flipX,
      initialFlipY: flipY,
      controller: controller,
      embedContext: embedContext,
    );
  }
}

class DecryptedImageWidget extends ConsumerStatefulWidget {
  final String rawUrl;
  final BoxFit fit;

  const DecryptedImageWidget({
    super.key,
    required this.rawUrl,
    this.fit = BoxFit.contain,
  });

  @override
  ConsumerState<DecryptedImageWidget> createState() =>
      _DecryptedImageWidgetState();
}

class _DecryptedImageWidgetState extends ConsumerState<DecryptedImageWidget> {
  Future<File>? _fileFuture;

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void didUpdateWidget(covariant DecryptedImageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawUrl != widget.rawUrl) {
      _loadFile();
    }
  }

  void _loadFile() {
    if (!widget.rawUrl.startsWith('data:image')) {
      final mediaService = ref.read(mediaStorageServiceProvider);
      final key = ref.read(masterPasswordServiceProvider).activeKey;
      _fileFuture = () async {
        final rawFile = await mediaService.resolveMediaFile(widget.rawUrl);
        return await mediaService.getDecryptedFile(rawFile, key: key);
      }();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rawUrl.startsWith('data:image')) {
      try {
        final base64String = widget.rawUrl.split(',').last;
        final bytes = base64Decode(base64String);
        return Image.memory(bytes, gaplessPlayback: true, fit: widget.fit);
      } catch (_) {
        return const Icon(Icons.broken_image, size: 48, color: Colors.grey);
      }
    }

    return FutureBuilder<File>(
      future: _fileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData &&
            snapshot.data!.existsSync()) {
          return Image.file(
            snapshot.data!,
            gaplessPlayback: true,
            fit: widget.fit,
          );
        }
        if (snapshot.hasError) {
          return const Icon(Icons.broken_image, size: 48, color: Colors.grey);
        }
        return const SizedBox(
          height: 100,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(height: 8),
                Text(
                  "Decrypting image...",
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

class ResizableImage extends ConsumerStatefulWidget {
  final Widget imageWidget;
  final String baseImageUrl;
  final double? initialWidth;
  final int initialRotation;
  final bool initialFlipX;
  final bool initialFlipY;
  final QuillController controller;
  final EmbedContext embedContext;

  const ResizableImage({
    super.key,
    required this.imageWidget,
    required this.baseImageUrl,
    this.initialWidth,
    this.initialRotation = 0,
    this.initialFlipX = false,
    this.initialFlipY = false,
    required this.controller,
    required this.embedContext,
  });

  @override
  ConsumerState<ResizableImage> createState() => _ResizableImageState();
}

class _ResizableImageState extends ConsumerState<ResizableImage> {
  late double _width;
  late int _rotation;
  late bool _flipX;
  late bool _flipY;
  bool _showControls = false;

  @override
  void initState() {
    super.initState();
    _width = widget.initialWidth ?? 300.0;
    _rotation = widget.initialRotation;
    _flipX = widget.initialFlipX;
    _flipY = widget.initialFlipY;
  }

  @override
  void didUpdateWidget(ResizableImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialWidth != widget.initialWidth) {
      _width = widget.initialWidth ?? 300.0;
    }
    if (oldWidget.initialRotation != widget.initialRotation) {
      _rotation = widget.initialRotation;
    }
    if (oldWidget.initialFlipX != widget.initialFlipX) {
      _flipX = widget.initialFlipX;
    }
    if (oldWidget.initialFlipY != widget.initialFlipY) {
      _flipY = widget.initialFlipY;
    }
  }

  void _saveTransformations() {
    final offset = widget.embedContext.node.documentOffset;
    final length = widget.embedContext.node.length;
    final newData =
        '${widget.baseImageUrl}?width=${_width.toInt()}&rotation=$_rotation&flipX=$_flipX&flipY=$_flipY';

    widget.controller.replaceText(
      offset,
      length,
      BlockEmbed.image(newData),
      null,
    );
  }

  Future<void> _shareImage(BuildContext context) async {
    try {
      File fileToShare;
      if (widget.baseImageUrl.startsWith('data:image')) {
        final base64String = widget.baseImageUrl.split(',').last;
        final bytes = base64Decode(base64String);
        String ext = 'png';
        final match = RegExp(
          r'data:image\/([a-zA-Z0-9]+);',
        ).firstMatch(widget.baseImageUrl);
        if (match != null && match.group(1) != null) {
          ext = match.group(1)!;
        }
        final tempFile = File(
          '${Directory.systemTemp.path}/note_image_${DateTime.now().millisecondsSinceEpoch}.$ext',
        );
        await tempFile.writeAsBytes(bytes);
        fileToShare = tempFile;
      } else {
        final mediaService = ref.read(mediaStorageServiceProvider);
        final key = ref.read(masterPasswordServiceProvider).activeKey;
        final rawFile = await mediaService.resolveMediaFile(
          widget.baseImageUrl,
        );
        if (!await rawFile.exists()) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Image file is not available. Please re-open the note.',
                ),
              ),
            );
          }
          return;
        }
        fileToShare = await mediaService.getDecryptedFile(rawFile, key: key);
      }

      if (!await fileToShare.exists()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Image file is not available. Please re-open the note.',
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
        [XFile(fileToShare.path)],
        text: p.basename(fileToShare.path),
        sharePositionOrigin: origin,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to share image: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget transformedImage = widget.imageWidget;

    if (_flipX || _flipY) {
      transformedImage = Transform.scale(
        scaleX: _flipX ? -1 : 1,
        scaleY: _flipY ? -1 : 1,
        child: transformedImage,
      );
    }

    if (_rotation != 0) {
      transformedImage = RotatedBox(
        quarterTurns: _rotation ~/ 90,
        child: transformedImage,
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: MouseRegion(
        onEnter: (_) => setState(() => _showControls = true),
        onExit: (_) => setState(() => _showControls = false),
        child: SizedBox(
          width: _width,
          child: Stack(
            children: [
              GestureDetector(
                onTap: () => setState(() => _showControls = !_showControls),
                onLongPress: () => _shareImage(context),
                child: transformedImage,
              ),
              if (_showControls)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.share,
                            color: Colors.white,
                            size: 20,
                          ),
                          onPressed: () => _shareImage(context),
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: 'Share Image',
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.rotate_90_degrees_cw,
                            color: Colors.white,
                            size: 20,
                          ),
                          onPressed: () {
                            setState(() {
                              _rotation = (_rotation + 90) % 360;
                            });
                            _saveTransformations();
                          },
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: 'Rotate',
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.flip,
                            color: Colors.white,
                            size: 20,
                          ),
                          onPressed: () {
                            setState(() {
                              _flipX = !_flipX;
                            });
                            _saveTransformations();
                          },
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: 'Flip Horizontal',
                        ),
                        IconButton(
                          icon: Transform.rotate(
                            angle: 3.14159 / 2,
                            child: const Icon(
                              Icons.flip,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          onPressed: () {
                            setState(() {
                              _flipY = !_flipY;
                            });
                            _saveTransformations();
                          },
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: 'Flip Vertical',
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) {
                    setState(() {
                      _width = (_width + details.delta.dx).clamp(50.0, 1000.0);
                    });
                  },
                  onPanEnd: (details) {
                    _saveTransformations();
                  },
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Theme.of(context).primaryColor.withAlpha(200),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(8),
                      ),
                    ),
                    child: const Icon(
                      Icons.drag_indicator,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const int _maxSketchCacheSize = 50;
final _sketchBytesCache = <String, Uint8List>{};

/// Clears decoded drawing bitmaps from in-memory cache upon vault lock or wipe.
void clearSketchCache() {
  _sketchBytesCache.clear();
}

Uint8List _getCachedOrDecodeSketchBytes(
  String dataString,
  String previewBase64,
) {
  var bytes = _sketchBytesCache[dataString];
  if (bytes != null) {
    // Refresh LRU ordering
    _sketchBytesCache.remove(dataString);
    _sketchBytesCache[dataString] = bytes;
    return bytes;
  }
  bytes = base64Decode(previewBase64);
  if (_sketchBytesCache.length >= _maxSketchCacheSize) {
    _sketchBytesCache.remove(_sketchBytesCache.keys.first);
  }
  _sketchBytesCache[dataString] = bytes;
  return bytes;
}

class SketchEmbedBuilder extends EmbedBuilder {
  final QuillController controller;

  SketchEmbedBuilder({required this.controller});

  @override
  String get key => 'sketch';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    try {
      final dataString = embedContext.node.value.data as String;
      final dynamic decoded = jsonDecode(dataString);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException("Invalid sketch JSON structure");
      }
      final previewStr = decoded['preview'] as String?;
      if (previewStr == null) {
        throw const FormatException("Missing preview in sketch embed");
      }
      final String previewBase64 = previewStr.split(',').last;
      final Uint8List bytes = _getCachedOrDecodeSketchBytes(
        dataString,
        previewBase64,
      );

      return GestureDetector(
        onTap: () async {
          try {
            final strokesList = ((decoded['strokes'] as List?) ?? [])
                .whereType<Map>()
                .map((s) => Stroke.fromJson(Map<String, dynamic>.from(s)))
                .toList();
            final result = await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DrawingScreen(initialStrokes: strokesList),
              ),
            );
            if (result != null) {
              final offset = embedContext.node.documentOffset;
              final length = embedContext.node.length;
              controller.replaceText(
                offset,
                length,
                CustomBlockEmbed('sketch', result),
                null,
              );
            }
          } catch (e) {
            debugPrint("Failed to open sketch editor: $e");
          }
        },
        onLongPress: () async {
          try {
            final tempFile = File(
              '${Directory.systemTemp.path}/shared_sketch_${DateTime.now().millisecondsSinceEpoch}.png',
            );
            await tempFile.writeAsBytes(bytes);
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
              [XFile(tempFile.path)],
              text: 'Sketch',
              sharePositionOrigin: origin,
            );
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Failed to share sketch: $e')),
              );
            }
          }
        },
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
              borderRadius: BorderRadius.circular(8),
            ),
            margin: const EdgeInsets.only(
              top: 8,
              bottom: 8,
              right: 32,
            ), // Right margin for cursor placement
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Builder(
                builder: (context) {
                  final imgWidget = Image.memory(bytes, gaplessPlayback: true);

                  // Use intrinsic size but limit max width to available space
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth:
                          MediaQuery.of(context).size.width -
                          64, // account for margins
                      maxHeight: 600, // reasonable max height
                    ),
                    child: imgWidget,
                  );
                },
              ),
            ),
          ),
        ),
      );
    } catch (_) {
      return const ListTile(
        leading: Icon(Icons.brush, color: Colors.grey),
        title: Text("Corrupted or invalid sketch"),
      );
    }
  }
}
