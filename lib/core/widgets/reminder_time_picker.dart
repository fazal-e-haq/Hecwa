import 'package:material_ui/material_ui.dart';

Future<TimeOfDay?> pickReminderTime({
  required BuildContext context,
  required TimeOfDay initialTime,
}) => showTimePicker(
  context: context,
  initialTime: initialTime,
  builder: (context, child) => Localizations.override(
    context: context,
    locale: const Locale('en', 'US'),
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
      child: child!,
    ),
  ),
);
