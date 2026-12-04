import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';

enum ReportStatus {
  clear('No flags found', LucideIcons.circleCheck, ClinicalTone.safe),
  review('Needs review', LucideIcons.circleAlert, ClinicalTone.caution),
  alert('Flagged result', LucideIcons.triangleAlert, ClinicalTone.danger);

  const ReportStatus(this.label, this.icon, this.tone);
  final String label;
  final IconData icon;
  final ClinicalTone tone;

  Color background(HecwaColors colors) => switch (this) {
    clear => colors.safeBackground,
    review => colors.cautionBackground,
    alert => colors.dangerBackground,
  };

  Color foreground(HecwaColors colors) => switch (this) {
    clear => colors.safeForeground,
    review => colors.cautionForeground,
    alert => colors.dangerForeground,
  };

  static ReportStatus lab(ExtractedLabTestItem row) {
    final flag = row.status.trim().toLowerCase().replaceAll(
      RegExp(r'[_\s]+'),
      '-',
    );
    if (const {
      'high-risk',
      'critical',
      'abnormal',
      'high',
      'low',
      'danger',
    }.contains(flag)) {
      return alert;
    }
    if (flag == 'normal' &&
        row.testName.trim().isNotEmpty &&
        row.patientValue.trim().isNotEmpty &&
        row.referenceRange.trim().isNotEmpty) {
      return clear;
    }
    return review;
  }

  // A single dangerous finding must never be averaged away by normal rows.
  static ReportStatus of(DocumentAnalysisResult report) {
    final safety = report.safety;
    final labs = report.labTests.map(lab).toSet();
    if (safety.overallLevel == 'danger' ||
        safety.issues.any((issue) => issue.severity == 'danger') ||
        labs.contains(alert)) {
      return alert;
    }
    if (safety.issues.isNotEmpty ||
        safety.overallLevel == 'caution' ||
        report.unclearItems.isNotEmpty ||
        labs.contains(review)) {
      return review;
    }
    if (report.medicines.isNotEmpty) {
      if (safety.overallLevel != 'safe' ||
          report.medicines.any(
            (m) =>
                !m.confidence.isFinite ||
                m.confidence < 0.78 ||
                m.confidence > 1 ||
                m.brand.trim().isEmpty ||
                m.strength.trim().isEmpty ||
                (report.documentType == 'prescription' &&
                    (m.doseCode.trim().isEmpty ||
                        m.foodTiming.trim().isEmpty ||
                        m.durationDays <= 0)),
          )) {
        return review;
      }
      return clear;
    }
    return labs.isEmpty ? review : clear;
  }
}

String reportSummary(DocumentAnalysisResult report) =>
    report.summaryLocalized.trim().isEmpty
    ? report.summaryEn.trim()
    : report.summaryLocalized.trim();

class ReportListenChip extends ConsumerWidget {
  const ReportListenChip({super.key, required this.report});
  final DocumentAnalysisResult report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = reportSummary(report);
    if (summary.isEmpty) return const SizedBox.shrink();
    final id = 'scan_summary_${report.scanId}';
    final status = ref.watch(
      voiceServiceProvider.select(
        (v) => v.activeId == id ? v.status : VoiceStatus.idle,
      ),
    );
    final active =
        status == VoiceStatus.playing || status == VoiceStatus.loading;
    return ActionChip(
      tooltip: active ? 'Stop' : 'Listen',
      backgroundColor: context.hecwaColors.surfaceElevated,
      avatar: status == VoiceStatus.loading
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(active ? LucideIcons.square : LucideIcons.volume2, size: 16),
      label: Text(active ? 'Stop' : 'Listen'),
      onPressed: () async {
        await ref
            .read(voiceServiceProvider.notifier)
            .toggleSpeak(
              id: id,
              text: summary,
              languageCode: report.summaryLocalized.trim().isEmpty
                  ? 'en'
                  : report.language,
              preferOffline:
                  ref.read(connectivityOnlineProvider).valueOrNull == false,
            );
        if (!context.mounted) return;
        final state = ref.read(voiceServiceProvider);
        if (state.activeId == id && state.status == VoiceStatus.error) {
          AppSnackBar.warning(
            context,
            state.errorMessage ?? 'Voice unavailable.',
          );
        }
      },
    );
  }
}
