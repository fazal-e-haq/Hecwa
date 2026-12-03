import 'package:material_ui/material_ui.dart';
import '../bottomBar/bottom_bar.dart';
import '../liquid_nav_bar.dart';

export '../liquid_nav_bar.dart' show HecwaBottomBarItem;

/// Floating stadium-pill tablet sidebar sharing the exact liquid emerald dome
/// design, animation choreography, and theme/RTL responsiveness of [HecwaBottomBar].
class HecwaSideBar extends StatelessWidget {
  const HecwaSideBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.trailing,
  });

  final List<HecwaBottomBarItem> items;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;

  /// Optional floating action widget (e.g. [HecwaAiFab]) anchored below the pill.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return SafeArea(
      left: !isRtl,
      right: isRtl,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 16, 4, 16),
        child: Center(
          widthFactor: 1.0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: HecwaLiquidNavBar(
                  items: items,
                  selectedIndex: selectedIndex,
                  onSelected: onSelected,
                  axis: Axis.vertical,
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(height: 16),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
