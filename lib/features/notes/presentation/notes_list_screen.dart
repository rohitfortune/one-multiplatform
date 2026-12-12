import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../notes_provider.dart';
import '../domain/note_model.dart';
import '../../../core/providers.dart';

enum _NoteSort { updatedDesc, createdDesc, titleAsc }

enum _NoteFilter { all, checklists, media, sketches }

class NotesListScreen extends ConsumerStatefulWidget {
  const NotesListScreen({super.key});

  @override
  ConsumerState<NotesListScreen> createState() => _NotesListScreenState();
}

class _NotesListScreenState extends ConsumerState<NotesListScreen> {
  bool _isSearching = false;
  bool _isGridView = true;
  _NoteSort _sort = _NoteSort.updatedDesc;
  _NoteFilter _filter = _NoteFilter.all;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openNote(BuildContext context, [NoteModel? note]) {
    context.push('/note-editor', extra: note);
  }

  void _copyNoteText(BuildContext context, NoteModel note) {
    final plain = note.plainTextContent.trim();
    if (plain.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Note has no text to copy'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    ref.read(clipboardSecurityServiceProvider).copySensitiveSecret(plain);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Note text copied (auto-clears in 45s)'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _deleteNote(BuildContext context, NoteModel note) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Note'),
        content: Text('Are you sure you want to delete "${note.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.errorContainer,
              foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
            ),
            onPressed: () {
              ref.read(notesProvider.notifier).deleteNote(note.id);
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  List<NoteModel> _applyFilterAndSort(List<NoteModel> notes) {
    final filtered = notes.where((note) {
      if (_filter == _NoteFilter.all) return true;
      final summary = note.summary;
      switch (_filter) {
        case _NoteFilter.all:
          return true;
        case _NoteFilter.checklists:
          return summary.hasChecklist;
        case _NoteFilter.media:
          return summary.imageCount > 0 ||
              summary.videoCount > 0 ||
              summary.pdfCount > 0;
        case _NoteFilter.sketches:
          return summary.sketchCount > 0;
      }
    }).toList();

    filtered.sort((a, b) {
      switch (_sort) {
        case _NoteSort.updatedDesc:
          return b.updatedAt.compareTo(a.updatedAt);
        case _NoteSort.createdDesc:
          return b.createdAt.compareTo(a.createdAt);
        case _NoteSort.titleAsc:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      }
    });

    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final allNotesAsync = ref.watch(notesProvider).notes;
    final notesAsync = ref.watch(filteredNotesProvider);
    final theme = Theme.of(context);
    final totalCount = allNotesAsync.valueOrNull?.length ?? 0;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            automaticallyImplyLeading: false,
            leading: _isSearching
                ? null
                : IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: 'Search notes',
                    onPressed: () {
                      setState(() => _isSearching = true);
                    },
                  ),
            title: _isSearching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search secure notes...',
                      border: InputBorder.none,
                    ),
                    onChanged: (val) {
                      ref.read(notesProvider.notifier).setSearchQuery(val);
                    },
                  )
                : const Text('Secure Notes'),
            floating: true,
            pinned: true,
            actions: [
              if (_isSearching)
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Close search',
                  onPressed: () {
                    setState(() {
                      _isSearching = false;
                      _searchController.clear();
                    });
                    ref.read(notesProvider.notifier).setSearchQuery('');
                  },
                )
              else ...[
                IconButton(
                  icon: Icon(
                    _isGridView
                        ? Icons.view_agenda_outlined
                        : Icons.grid_view_rounded,
                  ),
                  tooltip: _isGridView ? 'List view' : 'Grid view',
                  onPressed: () {
                    setState(() => _isGridView = !_isGridView);
                  },
                ),
                PopupMenuButton<_NoteSort>(
                  icon: const Icon(Icons.sort_rounded),
                  tooltip: 'Sort notes',
                  initialValue: _sort,
                  onSelected: (value) => setState(() => _sort = value),
                  itemBuilder: (context) => [
                    _buildSortItem(
                      _NoteSort.updatedDesc,
                      'Recently modified',
                      Icons.update_rounded,
                    ),
                    _buildSortItem(
                      _NoteSort.createdDesc,
                      'Date created',
                      Icons.calendar_today_rounded,
                    ),
                    _buildSortItem(
                      _NoteSort.titleAsc,
                      'Title (A–Z)',
                      Icons.sort_by_alpha_rounded,
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (totalCount > 0)
            SliverToBoxAdapter(
              child: _FilterBar(
                totalCount: totalCount,
                selectedFilter: _filter,
                onFilterChanged: (f) => setState(() => _filter = f),
              ),
            ),
          notesAsync.when(
            data: (notes) {
              final displayedNotes = _applyFilterAndSort(notes);
              if (displayedNotes.isEmpty) {
                final isFilteredOrSearching =
                    _searchController.text.isNotEmpty ||
                    _filter != _NoteFilter.all;
                return SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyNotesState(
                    isSearchingOrFiltering: isFilteredOrSearching,
                    onCreateNote: () => _openNote(context),
                    onClearFilters: () {
                      setState(() {
                        _filter = _NoteFilter.all;
                        _isSearching = false;
                        _searchController.clear();
                      });
                      ref.read(notesProvider.notifier).setSearchQuery('');
                    },
                  ),
                );
              }

              if (_isGridView) {
                final width = MediaQuery.sizeOf(context).width;
                final crossAxisCount = width >= 960
                    ? 4
                    : width >= 600
                        ? 3
                        : 2;
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    160 + MediaQuery.paddingOf(context).bottom,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      mainAxisExtent: 196,
                    ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final note = displayedNotes[index];
                      return _NoteCard(
                        note: note,
                        isGrid: true,
                        onTap: () => _openNote(context, note),
                        onLongPress: () => _deleteNote(context, note),
                        onCopy: () => _copyNoteText(context, note),
                        onDelete: () => _deleteNote(context, note),
                      );
                    }, childCount: displayedNotes.length),
                  ),
                );
              }

              return SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  160 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final note = displayedNotes[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _NoteCard(
                        note: note,
                        isGrid: false,
                        onTap: () => _openNote(context, note),
                        onLongPress: () => _deleteNote(context, note),
                        onCopy: () => _copyNoteText(context, note),
                        onDelete: () => _deleteNote(context, note),
                      ),
                    );
                  }, childCount: displayedNotes.length),
                ),
              );
            },
            loading: () => const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, st) {
              ref.read(crashReportingProvider).logError(err, st);
              return SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 48,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 12),
                      const Text('Failed to load data'),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'notes_fab',
        onPressed: () => _openNote(context),
        child: const Icon(Icons.add_rounded, size: 28, weight: 700),
      ),
    );
  }

  PopupMenuItem<_NoteSort> _buildSortItem(
    _NoteSort value,
    String label,
    IconData icon,
  ) {
    final isSelected = _sort == value;
    final colorScheme = Theme.of(context).colorScheme;
    return PopupMenuItem<_NoteSort>(
      value: value,
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                color: isSelected ? colorScheme.primary : null,
              ),
            ),
          ),
          if (isSelected)
            Icon(Icons.check_rounded, size: 18, color: colorScheme.primary),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  final int totalCount;
  final _NoteFilter selectedFilter;
  final ValueChanged<_NoteFilter> onFilterChanged;

  const _FilterBar({
    required this.totalCount,
    required this.selectedFilter,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          _buildChip(
            context,
            filter: _NoteFilter.all,
            label: 'All ($totalCount)',
            icon: Icons.notes_rounded,
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            filter: _NoteFilter.checklists,
            label: 'Checklists',
            icon: Icons.check_box_outlined,
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            filter: _NoteFilter.media,
            label: 'Media & PDF',
            icon: Icons.attach_file_rounded,
          ),
          const SizedBox(width: 8),
          _buildChip(
            context,
            filter: _NoteFilter.sketches,
            label: 'Sketches',
            icon: Icons.brush_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildChip(
    BuildContext context, {
    required _NoteFilter filter,
    required String label,
    required IconData icon,
  }) {
    final isSelected = selectedFilter == filter;
    final theme = Theme.of(context);
    return FilterChip(
      selected: isSelected,
      showCheckmark: false,
      avatar: Icon(
        icon,
        size: 16,
        color: isSelected
            ? theme.colorScheme.onSecondaryContainer
            : theme.colorScheme.onSurfaceVariant,
      ),
      label: Text(label),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
      ),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onFilterChanged(filter),
    );
  }
}

class _NoteCard extends StatelessWidget {
  final NoteModel note;
  final bool isGrid;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onCopy;
  final VoidCallback onDelete;

  const _NoteCard({
    required this.note,
    required this.isGrid,
    required this.onTap,
    required this.onLongPress,
    required this.onCopy,
    required this.onDelete,
  });

  String _formatRelativeTime(DateTime dateTime) {
    final now = DateTime.now();
    final diff = now.difference(dateTime);
    if (diff.inSeconds < 60 && !diff.isNegative) {
      return 'Just now';
    }
    if (diff.inMinutes < 60 && !diff.isNegative) {
      return '${diff.inMinutes}m ago';
    }
    if (diff.inHours < 24 && !diff.isNegative && dateTime.day == now.day) {
      return '${diff.inHours}h ago';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (dateTime.year == yesterday.year &&
        dateTime.month == yesterday.month &&
        dateTime.day == yesterday.day) {
      return 'Yesterday';
    }
    if (dateTime.year == now.year) {
      return DateFormat.MMMd().format(dateTime);
    }
    return DateFormat.yMMMd().format(dateTime);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final summary = note.summary;

    final hasText = summary.previewText.isNotEmpty;
    final previewText = hasText
        ? summary.previewText
        : (summary.hasAttachments ? 'Attachment only' : 'Empty note');

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: isGrid ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        note.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                        maxLines: isGrid ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    tooltip: 'Note options',
                    onSelected: (value) {
                      switch (value) {
                        case 'open':
                          onTap();
                          break;
                        case 'copy':
                          onCopy();
                          break;
                        case 'delete':
                          onDelete();
                          break;
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'open',
                        child: Row(
                          children: [
                            Icon(Icons.open_in_new_rounded, size: 18),
                            SizedBox(width: 12),
                            Text('Open'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'copy',
                        child: Row(
                          children: [
                            Icon(Icons.copy_rounded, size: 18),
                            SizedBox(width: 12),
                            Text('Copy text'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: colorScheme.error,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Delete',
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (isGrid)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      previewText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: hasText
                            ? colorScheme.onSurfaceVariant
                            : colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.65,
                              ),
                        fontStyle: hasText ? FontStyle.normal : FontStyle.italic,
                        height: 1.35,
                      ),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    previewText,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: hasText
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.65,
                            ),
                      fontStyle: hasText ? FontStyle.normal : FontStyle.italic,
                      height: 1.35,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.8,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _formatRelativeTime(note.updatedAt),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    if (summary.hasChecklist) ...[
                      _MetadataPill(
                        icon: summary.checkedCount ==
                                summary.totalChecklistItems
                            ? Icons.check_circle_outline_rounded
                            : Icons.check_box_outlined,
                        label:
                            '${summary.checkedCount}/${summary.totalChecklistItems}',
                        highlighted: summary.checkedCount ==
                            summary.totalChecklistItems,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (summary.imageCount > 0) ...[
                      _MetadataPill(
                        icon: Icons.image_outlined,
                        label: summary.imageCount > 1
                            ? '${summary.imageCount}'
                            : null,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (summary.videoCount > 0) ...[
                      _MetadataPill(
                        icon: Icons.videocam_outlined,
                        label: summary.videoCount > 1
                            ? '${summary.videoCount}'
                            : null,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (summary.pdfCount > 0) ...[
                      _MetadataPill(
                        icon: Icons.picture_as_pdf_outlined,
                        label:
                            summary.pdfCount > 1 ? '${summary.pdfCount}' : null,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (summary.sketchCount > 0)
                      _MetadataPill(
                        icon: Icons.brush_outlined,
                        label: summary.sketchCount > 1
                            ? '${summary.sketchCount}'
                            : null,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetadataPill extends StatelessWidget {
  final IconData icon;
  final String? label;
  final bool highlighted;

  const _MetadataPill({
    required this.icon,
    this.label,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bgColor = highlighted
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.7);
    final fgColor = highlighted
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurfaceVariant;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: label != null ? 7 : 5,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fgColor),
          if (label != null) ...[
            const SizedBox(width: 3),
            Text(
              label!,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: fgColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyNotesState extends StatelessWidget {
  final bool isSearchingOrFiltering;
  final VoidCallback onCreateNote;
  final VoidCallback onClearFilters;

  const _EmptyNotesState({
    required this.isSearchingOrFiltering,
    required this.onCreateNote,
    required this.onClearFilters,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                isSearchingOrFiltering
                    ? Icons.search_off_rounded
                    : Icons.edit_note_rounded,
                size: 44,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              isSearchingOrFiltering ? 'No results found' : 'No notes yet',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isSearchingOrFiltering
                  ? 'Try a different search term or clear your active filter.'
                  : 'Store encrypted notes, checklists, sketches, and attachments.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            if (isSearchingOrFiltering)
              FilledButton.tonalIcon(
                onPressed: onClearFilters,
                icon: const Icon(Icons.filter_alt_off_rounded),
                label: const Text('Clear filters'),
              )
            else
              FilledButton.tonalIcon(
                onPressed: onCreateNote,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Create Note'),
              ),
          ],
        ),
      ),
    );
  }
}
