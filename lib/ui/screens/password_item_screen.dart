import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers.dart';
import '../../core/utils/passphrase_generator.dart';
import '../../data/repositories/password_repository.dart';
import '../widgets/password_generator_sheet.dart';

class PasswordItemScreen extends ConsumerStatefulWidget {
  final PasswordModel? item;

  const PasswordItemScreen({super.key, this.item});

  @override
  ConsumerState<PasswordItemScreen> createState() => _PasswordItemScreenState();
}

class _PasswordItemScreenState extends ConsumerState<PasswordItemScreen> {
  late TextEditingController _titleController;
  late TextEditingController _usernameController;
  late TextEditingController _passwordController;
  late TextEditingController _urlController;
  late TextEditingController _notesController;

  bool _obscurePassword = true;
  late final VoidCallback _passwordListener;
  late final VoidCallback _urlListener;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.item?.title ?? '');
    _usernameController = TextEditingController(
      text: widget.item?.username ?? '',
    );
    _passwordController = TextEditingController(
      text: widget.item?.password ?? '',
    );
    _passwordListener = () {
      if (mounted) setState(() {});
    };
    _passwordController.addListener(_passwordListener);
    _urlController = TextEditingController(text: widget.item?.url ?? '');
    _urlListener = () {
      if (mounted) setState(() {});
    };
    _urlController.addListener(_urlListener);
    _notesController = TextEditingController(text: widget.item?.notes ?? '');
  }

  @override
  void dispose() {
    _passwordController.removeListener(_passwordListener);
    _urlController.removeListener(_urlListener);
    _titleController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _urlController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _launchUrl(String rawUrl) async {
    if (rawUrl.trim().isEmpty) return;
    var urlString = rawUrl.trim();
    if (!urlString.startsWith('http://') && !urlString.startsWith('https://')) {
      urlString = 'https://$urlString';
    }
    final uri = Uri.tryParse(urlString);
    if (uri != null) {
      if (uri.scheme != 'http' && uri.scheme != 'https') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invalid URL: Only HTTP and HTTPS are permitted.'),
            ),
          );
        }
        return;
      }
      try {
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not open website URL')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Failed to open URL: $e')));
        }
      }
    }
  }

  Future<void> _save() async {
    final trimmedTitle = _titleController.text.trim();
    if (trimmedTitle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Title is required'),
        ),
      );
      return;
    }

    final model = PasswordModel(
      id: widget.item?.id ?? '',
      type: 'login',
      title: trimmedTitle,
      username: _usernameController.text.trim().isEmpty
          ? null
          : _usernameController.text.trim(),
      password: _passwordController.text.isEmpty
          ? null
          : _passwordController.text,
      url: _urlController.text.trim().isEmpty
          ? null
          : _urlController.text.trim(),
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text,
      createdAt: widget.item?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );

    try {
      await ref.read(passwordsProvider.notifier).saveItem(model);
      if (mounted) {
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed to save password: $e'),
          ),
        );
      }
    }
  }

  Future<void> _delete() async {
    if (widget.item == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Password'),
        content: Text(
          'Are you sure you want to delete "${widget.item!.title}"? This action cannot be undone.',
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
      try {
        await ref.read(passwordsProvider.notifier).deleteItem(widget.item!.id);
        if (mounted) {
          context.pop();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red,
              content: Text('Failed to delete password: $e'),
            ),
          );
        }
      }
    }
  }

  void _copyToClipboard(String text, String fieldName) {
    if (text.isNotEmpty) {
      ref.read(clipboardSecurityServiceProvider).copySensitiveSecret(text);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$fieldName copied (auto-clears in 45s)'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.item != null;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Edit Password' : 'New Password'),
        actions: [
          if (isEditing)
            IconButton(
              icon: Icon(
                Icons.delete_outline_rounded,
                color: theme.colorScheme.error,
              ),
              tooltip: 'Delete',
              onPressed: _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 10.0,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 20.0).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Inputs Card
                        Card(
                          elevation: 0,
                          margin: EdgeInsets.zero,
                          color: theme.colorScheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12.0,
                              vertical: 14.0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 2,
                                    bottom: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.password_rounded,
                                        size: 16,
                                        color: theme.colorScheme.primary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Credentials',
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              color: theme.colorScheme.primary,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                _buildTextField(
                                  controller: _titleController,
                                  label: 'Title',
                                  icon: Icons.title_rounded,
                                  textInputAction: TextInputAction.next,
                                ),
                                const SizedBox(height: 10),
                                _buildTextField(
                                  controller: _usernameController,
                                  label: 'Username / Email',
                                  icon: Icons.person_outline_rounded,
                                  textInputAction: TextInputAction.next,
                                  suffixIcon: ExcludeFocus(
                                    child: _buildCompactIconButton(
                                      icon: Icons.copy_rounded,
                                      tooltip: 'Copy Username',
                                      onPressed: () => _copyToClipboard(
                                        _usernameController.text,
                                        'Username',
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildTextField(
                                  controller: _passwordController,
                                  label: 'Password',
                                  icon: Icons.key_rounded,
                                  obscureText: _obscurePassword,
                                  suffixIcon: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ExcludeFocus(
                                        child: _buildCompactIconButton(
                                          tooltip: 'Generate Password',
                                          icon: Icons.auto_awesome_rounded,
                                          onPressed: () async {
                                            final gen =
                                                await PasswordGeneratorSheet.show(
                                                  context,
                                                );
                                            if (gen != null && mounted) {
                                              setState(() {
                                                _passwordController.text = gen;
                                                _obscurePassword = false;
                                              });
                                            }
                                          },
                                        ),
                                      ),
                                      ExcludeFocus(
                                        child: _buildCompactIconButton(
                                          tooltip: _obscurePassword
                                              ? 'Show Password'
                                              : 'Hide Password',
                                          icon: _obscurePassword
                                              ? Icons.visibility_rounded
                                              : Icons.visibility_off_rounded,
                                          onPressed: () {
                                            setState(() {
                                              _obscurePassword =
                                                  !_obscurePassword;
                                            });
                                          },
                                        ),
                                      ),
                                      ExcludeFocus(
                                        child: _buildCompactIconButton(
                                          tooltip: 'Copy Password',
                                          icon: Icons.copy_rounded,
                                          onPressed: () => _copyToClipboard(
                                            _passwordController.text,
                                            'Password',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                  ),
                                  textInputAction: TextInputAction.next,
                                ),
                                if (_passwordController.text.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Builder(
                                    builder: (context) {
                                      final strength =
                                          PassphraseGenerator.evaluateStrength(
                                            _passwordController.text,
                                          );
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            child: LinearProgressIndicator(
                                              value: (strength.score + 1) / 5.0,
                                              color: strength.color,
                                              backgroundColor: theme
                                                  .colorScheme
                                                  .surfaceContainerHighest,
                                              minHeight: 5,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                strength.label,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: strength.color,
                                                ),
                                              ),
                                              Text(
                                                '${_passwordController.text.length} characters',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                                const SizedBox(height: 10),
                                _buildTextField(
                                  controller: _urlController,
                                  label: 'Website URL',
                                  icon: Icons.link_rounded,
                                  textInputAction: TextInputAction.next,
                                  suffixIcon: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_urlController.text.trim().isNotEmpty)
                                        ExcludeFocus(
                                          child: _buildCompactIconButton(
                                            tooltip: 'Open Website',
                                            icon: Icons.open_in_new_rounded,
                                            onPressed: () =>
                                                _launchUrl(_urlController.text),
                                          ),
                                        ),
                                      ExcludeFocus(
                                        child: _buildCompactIconButton(
                                          tooltip: 'Copy URL',
                                          icon: Icons.copy_rounded,
                                          onPressed: () => _copyToClipboard(
                                            _urlController.text,
                                            'URL',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildTextField(
                                  controller: _notesController,
                                  hintText: 'Note',
                                  icon: Icons.notes_rounded,
                                  minLines: 5,
                                  maxLines: 10,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Save Button
                        FilledButton(
                          onPressed: _save,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Save Password',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCompactIconButton({
    required IconData icon,
    required VoidCallback onPressed,
    String? tooltip,
  }) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    String? label,
    String? hintText,
    required IconData icon,
    bool obscureText = false,
    Widget? suffixIcon,
    int? minLines,
    int maxLines = 1,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
  }) {
    final theme = Theme.of(context);
    return TextField(
      controller: controller,
      obscureText: obscureText,
      minLines: obscureText ? null : minLines,
      maxLines: obscureText ? 1 : maxLines,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      style: const TextStyle(fontSize: 15),
      onEditingComplete: textInputAction == TextInputAction.newline
          ? null
          : () {
              if (textInputAction == TextInputAction.next) {
                FocusScope.of(context).nextFocus();
              } else {
                FocusScope.of(context).unfocus();
              }
            },
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        alignLabelWithHint: maxLines > 1,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
        prefixIcon: Icon(icon, size: 20),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 32,
        ),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: theme.colorScheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: theme.colorScheme.primary, width: 2),
        ),
      ),
    );
  }
}
