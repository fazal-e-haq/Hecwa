import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/scan_analysis_models.dart';
import 'package:hecwa/core/localization/hecwa_l10n.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/features/records/presentation/report_narration.dart';
import 'package:hecwa/features/records/presentation/report_visual.dart';

const _normal = <String, dynamic>{
  'testName': 'Sample count',
  'patientValue': '12',
  'referenceRange': '10–15',
  'status': 'Normal',
};

ScanRecord _scan({
  Map<String, dynamic> extracted = const {},
  Map<String, dynamic> safety = const {'overallLevel': 'safe'},
  String localized = '',
  String english = '',
}) => ScanRecord(
  id: 'report',
  profileId: 'test-member',
  type: 'lab',
  imageUrl: '',
  extracted: extracted,
  summaryLocalized: localized,
  summaryEn: english,
  safety: safety,
  trace: const [],
  createdAt: 100,
  updatedAt: 100,
);

void main() {
  test('a missing or unreadable row cannot give a green review', () {
    expect(ReportReview.fromRecord(_scan()), ReportReview.needsReview);
    expect(
      ReportReview.fromRecord(
        _scan(
          extracted: {
            'labTests': [
              {..._normal, 'status': null},
            ],
          },
        ),
      ),
      ReportReview.needsReview,
    );
    expect(
      ReportReview.fromRecord(
        _scan(
          extracted: {
            'labTests': [
              {..._normal, 'referenceRange': 'Unknown'},
            ],
          },
        ),
      ),
      ReportReview.needsReview,
    );
    expect(
      ReportReview.fromRecord(
        _scan(
          extracted: {
            'labTests': [_normal],
            'unclearItems': [
              {'reason': 'Unreadable'},
            ],
          },
        ),
      ),
      ReportReview.needsReview,
    );
  });

  test(
    'explicit complete normal rows are green; a flagged row overrides them',
    () {
      expect(
        ReportReview.fromRecord(
          _scan(
            extracted: {
              'labTests': [_normal],
            },
          ),
        ),
        ReportReview.noFlags,
      );
      expect(
        ReportReview.fromRecord(
          _scan(
            extracted: {
              'labTests': [
                _normal,
                {..._normal, 'status': 'Borderline'},
              ],
            },
          ),
        ),
        ReportReview.needsReview,
      );
      expect(
        ReportReview.fromRecord(
          _scan(
            extracted: {
              'labTests': [
                _normal,
                {..._normal, 'status': 'High-Risk'},
              ],
            },
          ),
        ),
        ReportReview.flagged,
      );
    },
  );

  test('new scans use the saved language and old scans are not relabelled', () {
    final localized = DocumentAnalysisResult.fromScanRecord(
      _scan(
        extracted: {'summaryLanguage': 'ur'},
        localized: 'نمونہ',
        english: 'Example',
      ),
    );
    expect(
      ReportNarration.resolve(localized, HecwaLanguage.urdu)?.text,
      'نمونہ',
    );
    expect(
      ReportNarration.resolve(localized, HecwaLanguage.english)?.text,
      'Example',
    );
    expect(
      ReportNarration.resolve(localized, HecwaLanguage.pashto)?.language,
      HecwaLanguage.urdu,
    );

    final unknown = DocumentAnalysisResult.fromScanRecord(
      _scan(localized: 'نمونہ', english: 'Example'),
      language: 'ps',
    );
    expect(unknown.language, 'und');
    expect(
      ReportNarration.resolve(unknown, HecwaLanguage.pashto)?.language,
      HecwaLanguage.english,
    );
  });
}
