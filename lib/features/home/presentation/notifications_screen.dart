import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/reminder_time.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import 'notification_digest.dart';

final _pendingProvider = FutureProvider.autoDispose((ref) async {
  final profile = ref.watch(activeProfileProvider);
  final service = ref.watch(notificationServiceProvider);
  ref.watch(activeProfileMedicationsProvider);
  return profile == null
      ? <({String title, String body})>[]
      : await service.pendingReminders(profile.id);
});

final reminderPermissionProvider = FutureProvider.autoDispose<bool?>((ref) {
  return ref.watch(notificationServiceProvider).notificationsEnabled();
});

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key, this.initialClock});

  final DateTime? initialClock;

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late DateTime _now = widget.initialClock ?? DateTime.now();
  Timer? _clock;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!mounted) return;
        _advanceClock();
        ref.invalidate(reminderPermissionProvider);
        ref.invalidate(_pendingProvider);
      },
    );
    if (widget.initialClock == null) {
      _clock = Timer.periodic(
        const Duration(minutes: 1),
        (_) => _advanceClock(),
      );
    }
  }

  void _advanceClock() {
    if (mounted && widget.initialClock == null) {
      setState(() => _now = DateTime.now());
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    _advanceClock();
    ref.invalidate(activeProfileMedicationsProvider);
    ref.invalidate(activeProfileDoseLogsProvider);
    ref.invalidate(reminderPermissionProvider);
    ref.invalidate(_pendingProvider);
    try {
      await ref.read(_pendingProvider.future);
    } catch (_) {
      // The reminder section presents its own retry state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeProfile = ref.watch(activeProfileProvider);
    final meds = ref.watch(activeProfileMedicationsProvider);
    final logs = ref.watch(activeProfileDoseLogsProvider);
    final scheduled = ref.watch(_pendingProvider);
    final service = ref.watch(notificationServiceProvider);
    final permission = ref.watch(reminderPermissionProvider);
    final isBlocked = permission.asData?.value == false;
    final l10n = MaterialLocalizations.of(context);
    final digest = activeProfile == null
        ? null
        : NotificationDigest(
            profileId: activeProfile.id,
            medications: meds.asData?.value ?? const [],
            logs: logs.asData?.value ?? const [],
            now: _now,
          );
    final loading = meds.isLoading || logs.isLoading;
    final unavailable = meds.hasError || logs.hasError;

    return HecwaResponsiveLayout(
      title: 'Notifications',
      subtitle: activeProfile?.name,
      showBackButton: true,
      showNavigation: false,
      showAiFab: false,
      onBack: () => context.canPop() ? context.pop() : context.go('/home'),
      scrollable: true,
      padding: const EdgeInsets.all(16),
      onRefresh: _refresh,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Section(
                title: 'Today’s doses',
                detail: l10n.formatFullDate(_now),
              ),
              if (activeProfile == null)
                const AppText('Select a family profile to see their reminders.')
              else if (loading)
                const LinearProgressIndicator()
              else if (unavailable)
                AppListTile(
                  title: 'Couldn’t load today’s doses',
                  subtitle: 'Tap to refresh medications and activity.',
                  leadingIcon: LucideIcons.refreshCw,
                  onTap: _refresh,
                )
              else if (digest!.today.isEmpty)
                AppListTile(
                  title: 'Nothing scheduled today',
                  subtitle: 'Open Tracker to check this member’s schedule.',
                  leadingIcon: LucideIcons.calendarCheck,
                  showChevron: true,
                  onTap: () => context.push('/tracker'),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: AppText(
                    [
                      for (final status in TodayDoseStatus.values)
                        if (digest.count(status) > 0)
                          '${digest.count(status)} ${status.label.toLowerCase()}',
                    ].join(' · '),
                    variant: AppTextVariant.bodyMedium,
                  ),
                ),
                _Rows(
                  children: [
                    for (final dose in digest.today.take(12))
                      _DoseTile(dose: dose),
                    if (digest.today.length > 12)
                      AppListTile(
                        title: 'See all ${digest.today.length} doses',
                        subtitle: 'Open the full schedule in Tracker.',
                        showChevron: true,
                        onTap: () => context.push('/tracker'),
                      ),
                  ],
                ),
              ],
              if (activeProfile != null &&
                  (isBlocked ||
                      (!loading &&
                          !unavailable &&
                          digest!.lowStock.isNotEmpty))) ...[
                const SizedBox(height: 24),
                const _Section(title: 'Needs attention'),
                _Rows(
                  children: [
                    if (isBlocked)
                      AppListTile(
                        leadingIcon: LucideIcons.bellOff,
                        title: 'Dose alerts are turned off',
                        subtitle: 'Allow Hecwa notifications to receive dose reminders on this phone.',
                        showChevron: true,
                        onTap: () async {
                          try {
                            if (await service.openNotificationSettings()) {
                              return;
                            }
                          } catch (_) {
                            // Explain how to continue if this device cannot open the settings page.
                          }
                          if (context.mounted) {
                            AppSnackBar.warning(
                              context,
                              'Open Android Settings → Apps → Hecwa → Notifications.',
                            );
                          }
                        },
                      ),
                    if (!loading && !unavailable)
                      for (final med in digest!.lowStock.take(4))
                        AppListTile(
                          leadingIcon: LucideIcons.package,
                          title:
                              'Check supply: ${NotificationDigest.medicationLabel(med)}',
                          subtitle:
                              '${med.stock} recorded ${med.stock == 1 ? 'unit' : 'units'} left. Check your supply in Tracker.',
                          showChevron: true,
                          onTap: () => context.push('/tracker'),
                        ),
                  ],
                ),
              ],
              if (!loading &&
                  !unavailable &&
                  (digest?.recent.isNotEmpty ?? false)) ...[
                const SizedBox(height: 24),
                const _Section(title: 'Recent activity'),
                _Rows(
                  children: [
                    for (final row in digest!.recent.take(5))
                      AppListTile(
                        leadingIcon: row.status == 'taken'
                            ? LucideIcons.circleCheck
                            : LucideIcons.circleMinus,
                        title:
                            '${digest.names[row.medId] ?? 'Tracker item'} · ${row.status == 'taken' ? 'Taken' : 'Skipped'}',
                        subtitle:
                            'Logged ${l10n.formatShortDate(DateTime.fromMillisecondsSinceEpoch(row.updatedAt))} at ${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(row.updatedAt)))}',
                        dense: true,
                      ),
                  ],
                ),
              ],
              if (activeProfile != null && service.isSupportedPlatform) ...[
                const SizedBox(height: 20),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const AppText(
                    'Device reminders',
                    variant: AppTextVariant.titleSmall,
                  ),
                  children: [
                    scheduled.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (_, _) => AppButton.text(
                        onPressed: () => ref.invalidate(_pendingProvider),
                        label: 'Retry loading device reminders',
                      ),
                      data: (items) => items.isEmpty
                          ? const Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: AppText(
                                'No alerts are queued on this device for this member.',
                              ),
                            )
                          : _Rows(
                              children: [
                                for (final item in items)
                                  AppListTile(
                                    leadingIcon: LucideIcons.bell,
                                    title: item.title,
                                    subtitle: item.body,
                                    dense: true,
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DoseTile extends StatelessWidget {
  const _DoseTile({required this.dose});
  final TodayDose dose;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final med = dose.slot.medication;
    final food = NotificationDigest.foodTiming(med.withFood);
    final isOpen =
        dose.status == TodayDoseStatus.notLogged ||
        dose.status == TodayDoseStatus.upcoming;
    return AppListTile(
      leadingIcon: switch (dose.status) {
        TodayDoseStatus.notLogged => LucideIcons.clock,
        TodayDoseStatus.upcoming => LucideIcons.calendarCheck,
        TodayDoseStatus.taken => LucideIcons.circleCheck,
        TodayDoseStatus.skipped => LucideIcons.circleMinus,
      },
      leadingTint: switch (dose.status) {
        TodayDoseStatus.notLogged => tokens.cautionBackground,
        TodayDoseStatus.taken => tokens.safeBackground,
        _ => null,
      },
      iconColor: switch (dose.status) {
        TodayDoseStatus.notLogged => tokens.cautionForeground,
        TodayDoseStatus.taken => tokens.safeForeground,
        _ => null,
      },
      title: NotificationDigest.medicationLabel(med),
      subtitle: [
        formatDoseTime(dose.slot.time),
        dose.status.label,
        if (isOpen && food != null) food,
      ].join(' · '),
      dense: true,
      showChevron: isOpen,
      onTap: isOpen ? () => context.push('/tracker') : null,
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, this.detail});
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppText(title, variant: AppTextVariant.titleLarge),
        if (detail != null) AppText(detail!, variant: AppTextVariant.bodySmall),
      ],
    ),
  );
}

class _Rows extends StatelessWidget {
  const _Rows({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const AppDivider(),
        children[i],
      ],
    ],
  );
}
