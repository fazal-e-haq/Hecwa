import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/widgets/app_widgets.dart';

final _pendingProvider = FutureProvider.autoDispose((ref) async {
  final profile = ref.watch(activeProfileProvider);
  final service = ref.watch(notificationServiceProvider);
  return profile == null
      ? <({String title, String body})>[]
      : await service.pendingReminders(profile.id);
});

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheduled = ref.watch(_pendingProvider);
    final logs = ref.watch(activeProfileDoseLogsProvider);
    final meds = ref.watch(activeProfileMedicationsProvider).valueOrNull ?? [];
    final names = {for (final med in meds) med.id: med.brand};
    final localizations = MaterialLocalizations.of(context);
    return HecwaResponsiveLayout(
      title: 'Notifications',
      showBackButton: true,
      showNavigation: false,
      showAiFab: false,
      onBack: () => context.canPop() ? context.pop() : context.go('/home'),
      scrollable: true,
      padding: const EdgeInsets.all(16),
      onRefresh: () async {
        ref.invalidate(activeProfileDoseLogsProvider);
        ref.invalidate(_pendingProvider);
        await ref.read(_pendingProvider.future);
      },
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppText('Scheduled reminders', variant: AppTextVariant.titleLarge),
              const SizedBox(height: 8),
              scheduled.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => AppButton.text(
                  onPressed: () => ref.invalidate(_pendingProvider),
                  label: 'Retry loading reminders',
                ),
                data: (items) => items.isEmpty
                    ? const AppText(
                        'No device reminders scheduled for this profile.',
                      )
                    : AppCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < items.length; i++) ...[
                              if (i > 0) const AppDivider(),
                              AppListTile(
                                leadingIcon: LucideIcons.bell,
                                title: items[i].title,
                                subtitle: items[i].body,
                                dense: true,
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 24),
              const AppText(
                'Recent dose activity',
                variant: AppTextVariant.titleLarge,
              ),
              const SizedBox(height: 8),
              logs.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => AppButton.text(
                  onPressed: () =>
                      ref.invalidate(activeProfileDoseLogsProvider),
                  label: 'Retry loading activity',
                ),
                data: (items) {
                  final recent =
                      items.where((log) => log.status != 'pending').toList()
                        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                  if (recent.isEmpty) {
                    return const AppText(
                      'Your dose updates will appear here.',
                    );
                  }
                  final shown = recent.take(30).toList();
                  return AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < shown.length; i++) ...[
                          if (i > 0) const AppDivider(),
                          AppListTile(
                            leadingIcon: shown[i].status == 'taken'
                                ? LucideIcons.circleCheck
                                : LucideIcons.clock,
                            title:
                                '${names[shown[i].medId] ?? 'Dose'} · ${shown[i].status}',
                            subtitle:
                                '${localizations.formatShortDate(DateTime.fromMillisecondsSinceEpoch(shown[i].updatedAt))} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(shown[i].updatedAt)))}',
                            dense: true,
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
