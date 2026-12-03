import 'package:material_ui/material_ui.dart';

/// Unified Hecwa toggle switch (`lib/core/widgets/switch/app_switch.dart`).
///
/// Wraps [Switch] to keep consistent Light/Dark clinical emerald styling while
/// preserving full Material accessibility semantics.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Switch(value: value, onChanged: onChanged);
  }
}
