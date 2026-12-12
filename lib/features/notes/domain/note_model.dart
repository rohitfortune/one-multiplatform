import 'dart:convert';

class NoteSummary {
  final String previewText;
  final int imageCount;
  final int videoCount;
  final int pdfCount;
  final int sketchCount;
  final int checkedCount;
  final int uncheckedCount;

  const NoteSummary({
    required this.previewText,
    this.imageCount = 0,
    this.videoCount = 0,
    this.pdfCount = 0,
    this.sketchCount = 0,
    this.checkedCount = 0,
    this.uncheckedCount = 0,
  });

  int get totalChecklistItems => checkedCount + uncheckedCount;
  bool get hasChecklist => totalChecklistItems > 0;
  int get totalAttachments => imageCount + videoCount + pdfCount + sketchCount;
  bool get hasAttachments => totalAttachments > 0;
}

class NoteModel {
  final String id;
  final String title;
  final String content; // JSON string representing the quill delta
  final DateTime createdAt;
  final DateTime updatedAt;

  const NoteModel({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Extracts searchable plain text from the Quill Delta JSON content.
  String get plainTextContent {
    try {
      final decoded = jsonDecode(content);
      if (decoded is List) {
        final buffer = StringBuffer();
        for (final op in decoded) {
          if (op is Map && op['insert'] is String) {
            buffer.write(op['insert']);
          }
        }
        return buffer.toString();
      }
    } catch (_) {}
    return content;
  }

  /// Extracts structured preview text, checklist progress, and attachment counts
  /// from the Quill Delta JSON content.
  NoteSummary get summary {
    try {
      final decoded = jsonDecode(content);
      if (decoded is List) {
        final buffer = StringBuffer();
        int images = 0;
        int videos = 0;
        int pdfs = 0;
        int sketches = 0;
        int checked = 0;
        int unchecked = 0;

        for (final op in decoded) {
          if (op is! Map) continue;
          final insert = op['insert'];
          final attrs = op['attributes'];

          if (attrs is Map) {
            final listType = attrs['list'];
            if (listType == 'checked') {
              checked++;
            } else if (listType == 'unchecked') {
              unchecked++;
            }
          }

          if (insert is String) {
            buffer.write(insert);
          } else if (insert is Map) {
            if (insert.containsKey('image')) {
              images++;
            } else if (insert.containsKey('video')) {
              videos++;
            } else if (insert.containsKey('pdf')) {
              pdfs++;
            } else if (insert.containsKey('sketch')) {
              sketches++;
            } else if (insert.containsKey('custom')) {
              final customVal = insert['custom'];
              Map<dynamic, dynamic>? customMap;
              if (customVal is Map) {
                customMap = customVal;
              } else if (customVal is String) {
                try {
                  final parsed = jsonDecode(customVal);
                  if (parsed is Map) customMap = parsed;
                } catch (_) {}
              }
              if (customMap != null) {
                if (customMap.containsKey('pdf')) pdfs++;
                if (customMap.containsKey('sketch')) sketches++;
              }
            }
          }
        }

        final cleaned = buffer
            .toString()
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        return NoteSummary(
          previewText: cleaned,
          imageCount: images,
          videoCount: videos,
          pdfCount: pdfs,
          sketchCount: sketches,
          checkedCount: checked,
          uncheckedCount: unchecked,
        );
      }
    } catch (_) {}

    return NoteSummary(
      previewText: content.replaceAll(RegExp(r'\s+'), ' ').trim(),
    );
  }

  NoteModel copyWith({
    String? id,
    String? title,
    String? content,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return NoteModel(
      id: id ?? this.id,
      title: title ?? this.title,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NoteModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
