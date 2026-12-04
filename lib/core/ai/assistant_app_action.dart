/// The model may propose one of these in-app entry points. It never supplies
/// URLs, route strings, record IDs, times, doses, or write permissions.
enum AssistantAppActionKind {
  home,
  tracker,
  addTrackerItem,
  reports,
  importReport,
  family,
  memberDetails,
  settings,
  notifications,
  privacy,
}

class AssistantAppAction {
  const AssistantAppAction(this.kind, {this.itemName});

  final AssistantAppActionKind kind;
  final String? itemName;

  static AssistantAppAction? fromModel(
    Object? raw, {
    required String currentUserMessage,
  }) {
    if (raw is! Map || raw['kind'] is! String) return null;
    final kind = AssistantAppActionKind.values.asNameMap()[raw['kind']];
    if (kind == null) return null;

    // A model may extract a literal name, but never invent it or fill in a dose.
    String? itemName;
    final proposed = raw['itemName'];
    if (kind == AssistantAppActionKind.addTrackerItem && proposed is String) {
      final name = proposed.trim();
      if (name.isNotEmpty &&
          name.length <= 72 &&
          !RegExp(r'[\p{C}\n\r:/@]', unicode: true).hasMatch(name) &&
          !RegExp(
            r'^(?:it|this|that|this item|یہ|وہ)$',
            caseSensitive: false,
          ).hasMatch(name) &&
          currentUserMessage.toLowerCase().contains(name.toLowerCase())) {
        itemName = name;
      }
    }
    return AssistantAppAction(kind, itemName: itemName);
  }

  /// Returns a typed action only for complete navigation phrases. Do not
  /// intercept clinical questions, negation, emergency messages, or lookups.
  static AssistantAppAction? quickNavigation(String message) {
    final input = message.trim().toLowerCase();
    final match = RegExp(
      r'^(?:please\s+)?(?:open|go to|show me|take me to)\s+(?:my\s+|the\s+)?(.+?)[.!]?$',
    ).firstMatch(input);
    final target = match?.group(1) ?? input.replaceFirst(RegExp(r'[.!]$'), '');
    final kind = switch (target) {
      'home' || 'dashboard' || 'ہوم کھولو' => AssistantAppActionKind.home,
      'tracker' ||
      'medicine tracker' ||
      'tracker kholo' ||
      'ٹریکر کھولو' => AssistantAppActionKind.tracker,
      'reports' ||
      'my reports' ||
      'records' ||
      'sehat file' ||
      'saved reports' ||
      'رپورٹس دکھاؤ' => AssistantAppActionKind.reports,
      'scan' ||
      'scan report' ||
      'report camera' ||
      'scan a report' ||
      'scan my report' ||
      'upload a report' ||
      'رپورٹ اسکین کرو' => AssistantAppActionKind.importReport,
      'family' ||
      'family members' ||
      'profiles' ||
      'profile' ||
      'family profiles' ||
      'فیملی پروفائل کھولو' => AssistantAppActionKind.family,
      'my profile details' ||
      'profile details' => AssistantAppActionKind.memberDetails,
      'settings' || 'سیٹنگز کھولو' => AssistantAppActionKind.settings,
      'notifications' ||
      'notification history' => AssistantAppActionKind.notifications,
      'privacy' || 'privacy settings' => AssistantAppActionKind.privacy,
      _ => null,
    };
    return kind == null ? null : AssistantAppAction(kind);
  }
}
