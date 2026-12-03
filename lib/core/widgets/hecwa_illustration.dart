import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_providers.dart';
import '../theme/hecwa_colors.dart';

enum HecwaArtwork {
  scan(
    'onboarding_scan.webp',
    'art_scan',
    LucideIcons.scanLine,
    sceneFileName: 'scene_scan.webp',
  ),
  safety(
    'onboarding_safety.webp',
    'art_safety',
    LucideIcons.shieldAlert,
    sceneFileName: 'scene_safety.webp',
  ),
  offline(
    'onboarding_offline.webp',
    'art_offline',
    LucideIcons.cpu,
    sceneFileName: 'scene_offline.webp',
  ),
  welcome('auth_welcome.webp', 'auth_welcome_art', LucideIcons.users),
  family('auth_family.webp', 'art_family', LucideIcons.users);

  const HecwaArtwork(
    this.fileName,
    this.labelKey,
    this.fallback, {
    this.sceneFileName,
  });
  final String fileName;
  final String? sceneFileName;
  final String labelKey;
  final IconData fallback;
}

/// Shared, locally bundled artwork. Decode to the visible size to keep GPU and
/// image-cache memory bounded on low-end phones; transforms can reuse the layer.
class HecwaIllustration extends ConsumerWidget {
  const HecwaIllustration({
    super.key,
    required this.artwork,
    this.height = 210,
    this.dimensional = false,
  });

  final HecwaArtwork artwork;
  final double height;
  final bool dimensional;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fileName = dimensional
        ? artwork.sceneFileName ?? artwork.fileName
        : artwork.fileName;
    final label = ref.watch(l10nProvider).t(artwork.labelKey);
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.isFinite
                ? constraints.maxWidth.clamp(1.0, height * 1.5)
                : height * 1.5;
            final pixels = (width * MediaQuery.devicePixelRatioOf(context))
                .round()
                .clamp(1, 960);
            return Center(
              child: Image.asset(
                'assets/illustrations/$fileName',
                height: height,
                width: width,
                fit: BoxFit.contain,
                cacheWidth: pixels,
                filterQuality: FilterQuality.medium,
                semanticLabel: label,
                errorBuilder: (context, error, stack) => Semantics(
                  label: label,
                  child: Icon(
                    artwork.fallback,
                    size: height * .4,
                    color: context.colors.primary,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
