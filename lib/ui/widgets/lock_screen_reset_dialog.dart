import 'package:flutter/material.dart';

/// Shared confirmation dialog for resetting the vault from lock screens.
///
/// Requires typing "RESET" before the destructive reset button becomes enabled.
class LockScreenResetDialog extends StatefulWidget {
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const LockScreenResetDialog({
    super.key,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  State<LockScreenResetDialog> createState() => _LockScreenResetDialogState();
}

class _LockScreenResetDialogState extends State<LockScreenResetDialog> {
  final TextEditingController _confirmController = TextEditingController();

  @override
  void dispose() {
    _confirmController.dispose();
    super.dispose();
  }

  bool get _canReset =>
      _confirmController.text.trim().toUpperCase() == 'RESET';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.red.shade600),
          const SizedBox(width: 8),
          const Expanded(child: Text('Reset Vault?')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'This permanently wipes your Master Passphrase, Secret Key, and all local vault data from this device.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            Text(
              'Type RESET to confirm:',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _confirmController,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                hintText: 'RESET',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: widget.onCancel,
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.red.shade600,
            foregroundColor: Colors.white,
          ),
          onPressed: _canReset ? widget.onConfirm : null,
          child: const Text('Reset Vault'),
        ),
      ],
    );
  }
}
