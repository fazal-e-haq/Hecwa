import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Responsive adaptive shell: Bottom NavigationBar on mobile phones (< 840px)
/// and extended NavigationRail with centered 1280px clinical workspace on Web/Tablets.
class HecwaShellScreen extends ConsumerWidget {
  const HecwaShellScreen({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  static const _routes = [
    '/home',
    '/scan',
    '/tracker',
    '/assistant',
    '/records',
    '/profile',
  ];

  int _selectedIndex() {
    for (var i = 0; i < _routes.length; i++) {
      if (location.startsWith(_routes[i])) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final tokens = context.hecwaColors;
    final colors = context.colors;
    final index = _selectedIndex();

    final destinations = [
      (Icons.home_outlined, Icons.home_rounded, l10n.t('nav_home')),
      (
        Icons.document_scanner_outlined,
        Icons.document_scanner_rounded,
        l10n.t('nav_scan'),
      ),
      (
        Icons.medication_outlined,
        Icons.medication_rounded,
        l10n.t('nav_tracker'),
      ),
      (
        Icons.auto_awesome_outlined,
        Icons.auto_awesome_rounded,
        l10n.t('nav_assistant'),
      ),
      (Icons.folder_shared_outlined, Icons.folder_shared_rounded, l10n.t('nav_records')),
      (Icons.person_outline_rounded, Icons.person_rounded, l10n.t('nav_profile')),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 840;

        if (isDesktop) {
          return Scaffold(
            backgroundColor: colors.surface,
            body: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    border: Border(
                      right: BorderSide(color: tokens.cardBorder, width: 1),
                    ),
                  ),
                  child: NavigationRail(
                    extended: constraints.maxWidth >= 1120,
                    selectedIndex: index,
                    onDestinationSelected: (i) => context.go(_routes[i]),
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 18,
                        horizontal: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const HecwaLogoMark(size: 40),
                          if (constraints.maxWidth >= 1120) ...[
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.t('app_name'),
                                  style: context.textStyles.titleLarge?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  l10n.t('tagline'),
                                  style: context.textStyles.labelSmall,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    destinations: destinations
                        .map(
                          (d) => NavigationRailDestination(
                            icon: Icon(d.$1),
                            selectedIcon: Icon(d.$2),
                            label: Text(d.$3),
                          ),
                        )
                        .toList(),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1280),
                      child: child,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // Mobile bottom navigation (5 crisp tabs; Sehat File accessible via Home tile & Rail)
        final mobileIndices = [0, 1, 2, 3, 5];
        final currentMobileIndex = mobileIndices.indexOf(index);

        return Scaffold(
          body: child,
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: tokens.cardBorder, width: 1),
              ),
            ),
            child: NavigationBar(
              selectedIndex: currentMobileIndex == -1 ? 0 : currentMobileIndex,
              onDestinationSelected: (i) =>
                  context.go(_routes[mobileIndices[i]]),
              destinations: mobileIndices.map((destIdx) {
                final d = destinations[destIdx];
                return NavigationDestination(
                  icon: Icon(d.$1),
                  selectedIcon: Icon(d.$2),
                  label: d.$3,
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }
}
