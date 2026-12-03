import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/app_widgets.dart';

/// Public website URLs for Hecwa legal documents hosted on Firebase Hosting.
class HecwaLegalLinks {
  HecwaLegalLinks._();

  static const String websiteBaseUrl = 'https://hecwa-ai.web.app';
  static const String termsOfServiceUrl = '$websiteBaseUrl/terms-of-service';
  static const String privacyPolicyUrl = '$websiteBaseUrl/privacy-policy';

  /// Optional test hook allowing widget tests to intercept legal link opens
  /// without calling platform browser channels.
  @visibleForTesting
  static Future<bool> Function(Uri uri)? launchOverride;

  /// Opens a hosted Hecwa legal document URL in the browser.
  static Future<bool> open(
    BuildContext context,
    String url, {
    String? errorMessage,
  }) async {
    final uri = Uri.parse(url);
    var launched = false;
    try {
      if (launchOverride != null) {
        launched = await launchOverride!(uri);
      } else {
        launched = await launchUrl(
          uri,
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
          webOnlyWindowName: '_blank',
        );
      }
    } catch (_) {
      launched = false;
    }

    if (!launched && context.mounted) {
      AppSnackBar.error(
        context,
        errorMessage ?? 'Could not open link right now. Please try again.',
      );
    }
    return launched;
  }
}
