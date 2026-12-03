import 'package:material_ui/material_ui.dart';

import 'app_text.dart';

/// The line after the explicit break carries the theme's accent.
class AccentHeading extends StatelessWidget {
  const AccentHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final lines = title.split('\n');
    return Semantics(
      header: true,
      child: AppText.rich(
        TextSpan(
          text: lines.first,
          children: [
            if (lines.length > 1)
              TextSpan(
                text: '\n${lines.skip(1).join('\n')}',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
          ],
        ),
        variant: AppTextVariant.displaySmall,
        fontWeight: FontWeight.w600,
        height: 1.08,
        letterSpacing: -1.4,
      ),
    );
  }
}
