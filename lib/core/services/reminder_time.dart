/// The schedule and dose-log ID use HH:mm. Only text shown to the user uses AM/PM.
final _storedTime = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$');

({int hour, int minute})? parseDoseTime(String value) {
  final match = _storedTime.firstMatch(value.trim());
  if (match == null) return null;
  return (hour: int.parse(match[1]!), minute: int.parse(match[2]!));
}

String reminderClock(int hour, int minute) {
  final displayHour = hour % 12 == 0 ? 12 : hour % 12;
  final minutes = minute.toString().padLeft(2, '0');
  final period = hour < 12 ? 'AM' : 'PM';
  return '$displayHour:$minutes $period';
}

String formatDoseTime(String value) {
  final time = parseDoseTime(value);
  return time == null ? 'Time unavailable' : reminderClock(time.hour, time.minute);
}
