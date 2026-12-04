import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/localization/hecwa_l10n.dart';

/// Selects an existing, accurately labelled summary. TTS is not translation;
/// sending Urdu text to an English voice (or vice versa) is misleading.
class ReportNarration {
  const ReportNarration(this.text, this.language);

  final String text;
  final HecwaLanguage language;

  static ReportNarration? resolve(
    DocumentAnalysisResult result,
    HecwaLanguage selected,
  ) {
    final expected = HecwaLanguage.values
        .where((language) => language.code == result.language)
        .firstOrNull;
    final local = result.summaryLocalized.trim();
    final english = result.summaryEn.trim();
    if (english.isNotEmpty && english == local) {
      return ReportNarration(english, HecwaLanguage.english);
    }
    if (expected == selected && local.isNotEmpty) {
      return ReportNarration(local, selected);
    }
    if (selected == HecwaLanguage.english && english.isNotEmpty) {
      return ReportNarration(english, selected);
    }
    if (expected != null && local.isNotEmpty) {
      return ReportNarration(local, expected);
    }
    if (english.isNotEmpty) {
      return ReportNarration(english, HecwaLanguage.english);
    }
    return null;
  }
}
