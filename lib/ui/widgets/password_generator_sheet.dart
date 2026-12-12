import 'package:flutter/material.dart';
import '../../core/utils/passphrase_generator.dart';

enum GeneratorMode { password, passphrase }

class PasswordGeneratorSheet extends StatefulWidget {
  final ValueChanged<String> onPasswordSelected;

  const PasswordGeneratorSheet({
    super.key,
    required this.onPasswordSelected,
  });

  static Future<String?> show(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: PasswordGeneratorSheet(
          onPasswordSelected: (pwd) => Navigator.pop(ctx, pwd),
        ),
      ),
    );
  }

  @override
  State<PasswordGeneratorSheet> createState() => _PasswordGeneratorSheetState();
}

class _PasswordGeneratorSheetState extends State<PasswordGeneratorSheet> {
  GeneratorMode _mode = GeneratorMode.password;
  int _passwordLength = 20;
  int _wordCount = 6;
  String _separator = '-';
  bool _includeUpper = true;
  bool _includeLower = true;
  bool _includeNumbers = true;
  bool _includeSymbols = true;

  late String _generated;

  @override
  void initState() {
    super.initState();
    _regenerate();
  }

  int get _activeCategoriesCount =>
      (_includeUpper ? 1 : 0) +
      (_includeLower ? 1 : 0) +
      (_includeNumbers ? 1 : 0) +
      (_includeSymbols ? 1 : 0);

  void _regenerate() {
    setState(() {
      if (_mode == GeneratorMode.password) {
        _generated = PassphraseGenerator.generatePassword(
          length: _passwordLength,
          includeUppercase: _includeUpper,
          includeLowercase: _includeLower,
          includeNumbers: _includeNumbers,
          includeSymbols: _includeSymbols,
        );
      } else {
        _generated = PassphraseGenerator.generatePassphrase(
          wordCount: _wordCount,
          separator: _separator,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strength = PassphraseGenerator.evaluateStrength(_generated);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Password Generator',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Mode Selector
            SegmentedButton<GeneratorMode>(
              segments: const [
                ButtonSegment(
                  value: GeneratorMode.password,
                  label: Text('Random Password'),
                  icon: Icon(Icons.password_rounded),
                ),
                ButtonSegment(
                  value: GeneratorMode.passphrase,
                  label: Text('Diceware Passphrase'),
                  icon: Icon(Icons.menu_book_rounded),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (newSelection) {
                setState(() {
                  _mode = newSelection.first;
                  _regenerate();
                });
              },
            ),
            const SizedBox(height: 20),

            // Generated Password Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: strength.color.withValues(alpha: 0.5),
                  width: 1.5,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          _generated,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded),
                        tooltip: 'Regenerate',
                        onPressed: _regenerate,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: strength.color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          strength.label,
                          style: TextStyle(
                            color: strength.color,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Sliders & Controls
            if (_mode == GeneratorMode.password) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Length: $_passwordLength',
                      style: theme.textTheme.bodyMedium),
                  Expanded(
                    child: Slider(
                      value: _passwordLength.toDouble(),
                      min: 8,
                      max: 48,
                      divisions: 40,
                      label: '$_passwordLength',
                      onChanged: (val) {
                        setState(() {
                          _passwordLength = val.round();
                          _regenerate();
                        });
                      },
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilterChip(
                    label: const Text('A-Z'),
                    selected: _includeUpper,
                    onSelected: (val) {
                      if (!val && _activeCategoriesCount <= 1) return;
                      setState(() {
                        _includeUpper = val;
                        _regenerate();
                      });
                    },
                  ),
                  FilterChip(
                    label: const Text('a-z'),
                    selected: _includeLower,
                    onSelected: (val) {
                      if (!val && _activeCategoriesCount <= 1) return;
                      setState(() {
                        _includeLower = val;
                        _regenerate();
                      });
                    },
                  ),
                  FilterChip(
                    label: const Text('0-9'),
                    selected: _includeNumbers,
                    onSelected: (val) {
                      if (!val && _activeCategoriesCount <= 1) return;
                      setState(() {
                        _includeNumbers = val;
                        _regenerate();
                      });
                    },
                  ),
                  FilterChip(
                    label: const Text('!@#\$%'),
                    selected: _includeSymbols,
                    onSelected: (val) {
                      if (!val && _activeCategoriesCount <= 1) return;
                      setState(() {
                        _includeSymbols = val;
                        _regenerate();
                      });
                    },
                  ),
                ],
              ),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Words: $_wordCount', style: theme.textTheme.bodyMedium),
                  Expanded(
                    child: Slider(
                      value: _wordCount.toDouble(),
                      min: 4,
                      max: 8,
                      divisions: 4,
                      label: '$_wordCount',
                      onChanged: (val) {
                        setState(() {
                          _wordCount = val.round();
                          _regenerate();
                        });
                      },
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text('Separator: '),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _separator,
                    items: const [
                      DropdownMenuItem(value: '-', child: Text('Hyphen (-)')),
                      DropdownMenuItem(value: ' ', child: Text('Space ( )')),
                      DropdownMenuItem(
                          value: '_', child: Text('Underscore (_)')),
                      DropdownMenuItem(value: '.', child: Text('Period (.)')),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setState(() {
                          _separator = val;
                          _regenerate();
                        });
                      }
                    },
                  ),
                ],
              ),
            ],

            const SizedBox(height: 24),

            // Use Password Button
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded),
              label: const Text('Use This Password'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () {
                widget.onPasswordSelected(_generated);
              },
            ),
          ],
        ),
      ),
    );
  }
}

