import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';

/// Unified Hecwa subtle hairline divider (`lib/core/widgets/divider/app_divider.dart`).
class AppDivider extends StatelessWidget {
  const AppDivider({
    super.key,
    this.height = 1,
    this.thickness = 1,
    this.indent = 0,
    this.endIndent = 0,
    this.color,
  });

  final double height;
  final double thickness;
  final double indent;
  final double endIndent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: height,
      thickness: thickness,
      indent: indent,
      endIndent: endIndent,
      color: color ?? context.hecwaColors.dividerSubtle,
    );
  }
}
