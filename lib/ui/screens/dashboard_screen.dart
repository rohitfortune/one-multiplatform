import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:quick_actions/quick_actions.dart';
import '../../core/providers.dart';
import '../../features/file_manager/presentation/file_manager_screen.dart';
import '../../features/cards/presentation/cards_list_screen.dart';
import '../../features/notes/presentation/notes_list_screen.dart';
import 'password_list_screen.dart';
import 'settings_screen.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  final int initialIndex;

  const DashboardScreen({super.key, this.initialIndex = 0});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  late int _currentIndex;
  int _previousIndex = 0;
  List<SharedMediaFile> _pendingSharedFiles = const [];
  StreamSubscription? _intentDataStreamSubscription;
  bool _intentProcessed = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;

    // Eagerly initialize cloud providers once the vault is unlocked and user reaches dashboard
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(gDriveAuthStateProvider);
    });

    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      // For sharing images coming from outside the app while the app is in the memory
      _intentDataStreamSubscription = ReceiveSharingIntent.instance
          .getMediaStream()
          .listen(
            (List<SharedMediaFile> value) {
              if (value.isNotEmpty) {
                _handleSharedFiles(value);
              }
            },
            onError: (err) {
              debugPrint("getIntentDataStream error: $err");
            },
          );

      // For sharing images coming from outside the app while the app is closed
      ReceiveSharingIntent.instance.getInitialMedia().then((
        List<SharedMediaFile> value,
      ) {
        if (value.isNotEmpty && !_intentProcessed) {
          _intentProcessed = true;
          _handleSharedFiles(value);
        }
      });

      // Quick Actions
      const QuickActions quickActions = QuickActions();
      quickActions.initialize((String shortcutType) {
        if (!mounted) return;
        switch (shortcutType) {
          case 'action_create_password':
            setState(() => _currentIndex = 1);
            context.push('/password-item/new');
            break;
          case 'action_create_card':
            setState(() => _currentIndex = 2);
            context.push('/card-editor');
            break;
          case 'action_create_note':
            setState(() => _currentIndex = 3);
            context.push('/note-editor');
            break;
        }
      });

      quickActions.setShortcutItems(<ShortcutItem>[
        const ShortcutItem(
          type: 'action_create_password',
          localizedTitle: 'Create Password',
          icon: 'ic_quick_add',
        ),
        const ShortcutItem(
          type: 'action_create_card',
          localizedTitle: 'Create Card',
          icon: 'ic_quick_add',
        ),
        const ShortcutItem(
          type: 'action_create_note',
          localizedTitle: 'Create Note',
          icon: 'ic_quick_add',
        ),
      ]);
    }
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialIndex != widget.initialIndex) {
      setState(() {
        _currentIndex = widget.initialIndex;
      });
    }
  }

  @override
  void dispose() {
    _intentDataStreamSubscription?.cancel();
    super.dispose();
  }

  void _handleSharedFiles(List<SharedMediaFile> files) {
    if (!mounted) return;
    setState(() {
      _currentIndex = 0; // File Manager
      _pendingSharedFiles = files;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final screens = <Widget>[
      if (!kIsWeb)
        FileManagerScreen(
          isPickerMode: _pendingSharedFiles.isNotEmpty,
          sharedFiles: _pendingSharedFiles,
          onSharedFilesConsumed: () {
            if (mounted) {
              setState(() => _pendingSharedFiles = const []);
            }
          },
        )
      else
        const Center(child: Text('File manager is not supported on web')),
      const PasswordListScreen(),
      const CardsListScreen(),
      const NotesListScreen(),
      const SettingsScreen(),
    ];

    final rootTab = kIsWeb ? 1 : 0;
    const navItems = [
      BottomBarItem(
        icon: Icons.folder_shared_outlined,
        activeIcon: Icons.folder_shared_rounded,
        label: 'Files',
        accentColor: Color(0xFF00BFA5),
      ),
      BottomBarItem(
        icon: Icons.lock_outline_rounded,
        activeIcon: Icons.lock_rounded,
        label: 'Passwords',
        accentColor: Color(0xFF3B82F6),
      ),
      BottomBarItem(
        icon: Icons.credit_card_outlined,
        activeIcon: Icons.credit_card_rounded,
        label: 'Cards',
        accentColor: Color(0xFFFF7043),
      ),
      BottomBarItem(
        icon: Icons.sticky_note_2_outlined,
        activeIcon: Icons.sticky_note_2_rounded,
        label: 'Notes',
        accentColor: Color(0xFFF59E0B),
      ),
      BottomBarItem(
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings_rounded,
        label: 'Settings',
        accentColor: Color(0xFF8B5CF6),
      ),
    ];

    final isDark = theme.brightness == Brightness.dark;
    final baseColor = isDark ? Colors.black : colorScheme.surface;
    final activeAccent = _currentIndex >= 0 && _currentIndex < navItems.length
        ? navItems[_currentIndex].accentColor
        : colorScheme.primary;
    final fabBackgroundColor = Color.lerp(
      baseColor,
      activeAccent,
      isDark ? 0.22 : 0.12,
    )!
        .withValues(alpha: isDark ? 0.72 : 0.78);

    return PopScope(
      canPop: _currentIndex == rootTab,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_currentIndex != rootTab) {
          setState(() {
            _currentIndex = _currentIndex == 4 ? _previousIndex : rootTab;
          });
        }
      },
      child: Scaffold(
        extendBody: true,
        backgroundColor: colorScheme.surface,
        body: Builder(
          builder: (context) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                viewPadding: mq.viewPadding.copyWith(
                  bottom: mq.padding.bottom > mq.viewPadding.bottom
                      ? mq.padding.bottom
                      : mq.viewPadding.bottom,
                ),
              ),
              child: Theme(
                data: theme.copyWith(
                  floatingActionButtonTheme:
                      theme.floatingActionButtonTheme.copyWith(
                    shape: const CircleBorder(),
                    backgroundColor: fabBackgroundColor,
                    foregroundColor: activeAccent,
                    elevation: 0,
                    focusElevation: 0,
                    hoverElevation: 0,
                    highlightElevation: 0,
                  ),
                ),
                child: IndexedStack(
                  index: _currentIndex,
                  children: screens,
                ),
              ),
            );
          },
        ),
        bottomNavigationBar: ModernBottomBar(
          currentIndex: _currentIndex,
          transparency: ref.watch(dashboardTransparencyProvider),
          onTap: (index) {
            if (_currentIndex != index) {
              setState(() {
                if (index == 4) {
                  _previousIndex = _currentIndex;
                }
                _currentIndex = index;
              });
            }
          },
          onSettingsTap: () {
            if (_currentIndex != 4) {
              setState(() {
                _previousIndex = _currentIndex;
                _currentIndex = 4;
              });
            }
          },
          items: navItems,
        ),
      ),
    );
  }
}

class BottomBarItem {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final Color accentColor;

  const BottomBarItem({
    required this.icon,
    this.activeIcon,
    required this.label,
    required this.accentColor,
  });
}

typedef Bottom3DBarItem = BottomBarItem;
typedef FixedBottom3DBar = ModernBottomBar;

class ModernBottomBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final VoidCallback? onSettingsTap;
  final List<BottomBarItem> items;
  final double transparency;

  const ModernBottomBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.onSettingsTap,
    required this.items,
    this.transparency = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final t = transparency.clamp(0.0, 1.0);

    // Resolve items: if 4 items passed and onSettingsTap provided, include Settings item
    final allItems = List<BottomBarItem>.from(items);
    if (allItems.length == 4 && onSettingsTap != null) {
      allItems.add(
        const BottomBarItem(
          icon: Icons.settings_outlined,
          activeIcon: Icons.settings_rounded,
          label: 'Settings',
          accentColor: Color(0xFF8B5CF6),
        ),
      );
    }

    final activeColor = currentIndex >= 0 && currentIndex < allItems.length
        ? allItems[currentIndex].accentColor
        : theme.colorScheme.primary;
    final baseColor = isDark ? Colors.black : theme.colorScheme.surface;
    final tintedMid = Color.lerp(baseColor, activeColor, isDark ? 0.14 : 0.08)!;
    final tintedBottom =
        Color.lerp(baseColor, activeColor, isDark ? 0.22 : 0.12)!;
    // Top padding fades according to the slider (0% = opaque, 100% = clear),
    // deepening behind the icons and text so labels remain crisp and readable.
    final topAlpha = (1.0 - t).clamp(0.0, 1.0);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.30, 0.62, 1.0],
          colors: [
            baseColor.withValues(alpha: topAlpha),
            tintedMid.withValues(alpha: 0.78),
            tintedBottom.withValues(alpha: 0.92),
            tintedBottom.withValues(alpha: 0.96),
          ],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Center(
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: SizedBox(
                height: 46,
                child: Row(
                  children: List.generate(allItems.length, (index) {
                    final item = allItems[index];
                    final isSelected = currentIndex == index;

                    return Expanded(
                      child: _ModernBarItemWidget(
                        item: item,
                        isSelected: isSelected,
                        onTap: () {
                          if (index == 4 && onSettingsTap != null) {
                            onSettingsTap!();
                          }
                          onTap(index);
                        },
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModernBarItemWidget extends StatefulWidget {
  final BottomBarItem item;
  final bool isSelected;
  final VoidCallback onTap;

  const _ModernBarItemWidget({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_ModernBarItemWidget> createState() => _ModernBarItemWidgetState();
}

class _ModernBarItemWidgetState extends State<_ModernBarItemWidget> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSelected = widget.isSelected;
    final activeColor = widget.item.accentColor;
    final inactiveColor = colorScheme.onSurfaceVariant;

    return Semantics(
      label: widget.item.label,
      selected: isSelected,
      button: true,
      child: Tooltip(
        message: widget.item.label,
        waitDuration: const Duration(seconds: 1),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) {
            setState(() => _isPressed = false);
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          onTapCancel: () => setState(() => _isPressed = false),
          child: AnimatedScale(
            scale: _isPressed ? 0.90 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isSelected
                      ? (widget.item.activeIcon ?? widget.item.icon)
                      : widget.item.icon,
                  size: 24,
                  color: isSelected ? activeColor : inactiveColor,
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.item.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected ? activeColor : inactiveColor,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
