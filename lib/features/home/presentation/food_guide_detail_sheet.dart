import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/models/diet_guide_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/food_photo_catalog.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';

/// Shared icon mapping for the four Recommended Food categories.
IconData foodCategoryIcon(FoodCategory category) => switch (category) {
  FoodCategory.cooked => LucideIcons.utensils,
  FoodCategory.fruits => LucideIcons.apple,
  FoodCategory.vegetables => LucideIcons.salad,
  FoodCategory.limit => LucideIcons.shieldAlert,
};

/// Localized category label.
String foodCategoryLabel(FoodCategory category, HecwaL10n l10n) =>
    switch (category) {
      FoodCategory.cooked => l10n.t('food_cooked'),
      FoodCategory.fruits => l10n.t('food_fruits'),
      FoodCategory.vegetables => l10n.t('food_vegetables'),
      FoodCategory.limit => l10n.t('food_limit'),
    };

/// Shared category (backgroundTint, foregroundAccent) palette.
(Color, Color) foodCategoryPalette(
  BuildContext context,
  FoodCategory category,
) {
  final tokens = context.hecwaColors;
  return switch (category) {
    FoodCategory.cooked => (tokens.cautionBackground, tokens.cautionForeground),
    FoodCategory.fruits => (tokens.primarySoftTint, context.colors.primary),
    FoodCategory.vegetables => (tokens.safeBackground, tokens.safeForeground),
    FoodCategory.limit => (tokens.dangerBackground, tokens.dangerForeground),
  };
}

/// Resolves an instant, recognizable food visual glyph tailored to Pakistani foods.
/// Used as an offline/loading fallback watermark when a network photo is unavailable.
String foodVisualGlyph(FoodRecommendationItem item) {
  final n = item.name.toLowerCase();
  if (n.contains('guava') || n.contains('amrood')) return '🍐';
  if (n.contains('apple') || n.contains('saib')) return '🍎';
  if (n.contains('pomegranate') || n.contains('anaar') || n.contains('berr')) {
    return '🫐';
  }
  if (n.contains('grapefruit') || n.contains('chakotra') || n.contains('citrus')) {
    return '🍊';
  }
  if (n.contains('banana') || n.contains('kela')) return '🍌';
  if (n.contains('fish')) return '🐟';
  if (n.contains('chicken')) return '🍗';
  if (n.contains('daal') || n.contains('lentil') || n.contains('khichdi')) {
    return '🍲';
  }
  if (n.contains('oats') || n.contains('daliya') || n.contains('barley')) {
    return '🥣';
  }
  if (n.contains('dahi') || n.contains('yogurt')) return '🥛';
  if (n.contains('palak') || n.contains('spinach') || n.contains('saag')) {
    return '🥬';
  }
  if (n.contains('salad') || n.contains('kachumber') || n.contains('cucumber')) {
    return '🥗';
  }
  if (n.contains('karela') || n.contains('bhindi') || n.contains('lauki')) {
    return '🥒';
  }
  if (n.contains('chai') || n.contains('mithai') || n.contains('sugar')) {
    return '🧁';
  }
  if (n.contains('achaar') || n.contains('salt') || n.contains('sodium')) {
    return '🧂';
  }
  if (n.contains('paratha') || n.contains('samosa') || n.contains('fried')) {
    return '🫓';
  }
  return switch (item.category) {
    FoodCategory.cooked => '🍲',
    FoodCategory.fruits => '🍎',
    FoodCategory.vegetables => '🥗',
    FoodCategory.limit => '⚠️',
  };
}

/// Full-bleed food photo widget backed by Option B (Cloud photo resolver +
/// curated Wikimedia Commons index + local caching) with a graceful styled
/// fallback when offline or unavailable.
class _FoodPhotoBackdrop extends StatefulWidget {
  const _FoodPhotoBackdrop({
    required this.item,
    required this.visual,
    this.cacheWidth = 640,
    this.centeredFallback = false,
  });

  final FoodRecommendationItem item;
  final FoodCardVisualTheme visual;
  final int cacheWidth;
  final bool centeredFallback;

  @override
  State<_FoodPhotoBackdrop> createState() => _FoodPhotoBackdropState();
}

class _FoodPhotoBackdropState extends State<_FoodPhotoBackdrop> {
  String? _resolvedUrl;

  @override
  void initState() {
    super.initState();
    _initPhoto();
  }

  @override
  void didUpdateWidget(covariant _FoodPhotoBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.item.name != widget.item.name ||
        oldWidget.item.imageUrl != widget.item.imageUrl) {
      _initPhoto();
    }
  }

  void _initPhoto() {
    _resolvedUrl = FoodPhotoCatalog.instantUrlFor(widget.item);
    if (_resolvedUrl == null) {
      FoodPhotoCatalog.resolvePhotoUrl(widget.item).then((url) {
        if (mounted && url != null && url != _resolvedUrl) {
          setState(() => _resolvedUrl = url);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = _resolvedUrl;
    final fallback = _StylizedFoodFallback(
      item: widget.item,
      visual: widget.visual,
      centered: widget.centeredFallback,
      glyphSize: widget.centeredFallback ? 104 : 88,
    );

    if (url == null || url.isEmpty) return fallback;

    Widget img = Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: widget.cacheWidth,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return child;
        return Stack(
          fit: StackFit.expand,
          children: [
            fallback,
            AnimatedOpacity(
              opacity: frame == null ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOut,
              child: child,
            ),
          ],
        );
      },
      errorBuilder: (_, _, _) => fallback,
    );

    // Subtle tonal cue for Limit / Avoid foods so caution reads immediately.
    if (widget.item.isLimitAvoid) {
      img = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0.68, 0.25, 0.07, 0, 0,
          0.18, 0.56, 0.26, 0, 0,
          0.18, 0.28, 0.54, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: img,
      );
    }

    return img;
  }
}

class _StylizedFoodFallback extends StatelessWidget {
  const _StylizedFoodFallback({
    required this.item,
    required this.visual,
    this.glyphSize = 86,
    this.centered = false,
  });

  final FoodRecommendationItem item;
  final FoodCardVisualTheme visual;
  final double glyphSize;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    if (centered) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: visual.gradient,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: AppText(
            foodVisualGlyph(item),
            fontSize: glyphSize,
            height: 1.0,
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(gradient: visual.gradient),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PositionedDirectional(
            end: -20,
            top: -12,
            child: Container(
              width: 196,
              height: 196,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.14),
              ),
              alignment: Alignment.center,
              child: AppText(
                foodVisualGlyph(item),
                fontSize: glyphSize,
                height: 1.0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean horizontal scrollable list of Recommended Food cards (no numbering or
/// dot indicators). Tapping any card expands its color into the full detail page.
class FoodRecommendationStackDeck extends StatelessWidget {
  const FoodRecommendationStackDeck({
    super.key,
    required this.items,
    required this.l10n,
    required this.profile,
    this.basedOnSummary,
    this.disclaimer,
  });

  final List<FoodRecommendationItem> items;
  final HecwaL10n l10n;
  final FamilyProfile? profile;
  final String? basedOnSummary;
  final String? disclaimer;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final cardHeight = textScale > 1.12 ? 284.0 : 256.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        final cardWidth = (availWidth * 0.80).clamp(240.0, 332.0);

        return SizedBox(
          height: cardHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            clipBehavior: Clip.none,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final item = items[index];
              return SizedBox(
                width: cardWidth,
                height: cardHeight,
                child: FoodRecommendationCard(
                  item: item,
                  l10n: l10n,
                  isFront: true,
                  onTapWithRect: (sourceRect) => openFoodGuideDetailPage(
                    context,
                    item: item,
                    profile: profile,
                    l10n: l10n,
                    sourceRect: sourceRect,
                    basedOnSummary: basedOnSummary,
                    disclaimer: disclaimer,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Full-card visual Recommended Food card shared by Home & Scan Result.
/// Displays the real food photo edge-to-edge across the entire card blended with
/// the food's rich signature color gradient, crisp white typography, portion, and
/// a "Know More" pill. Tapping expands this card's exact color into the full screen.
class FoodRecommendationCard extends StatefulWidget {
  const FoodRecommendationCard({
    super.key,
    required this.item,
    required this.l10n,
    this.onTap,
    this.onTapWithRect,
    this.isFront = true,
  });

  final FoodRecommendationItem item;
  final HecwaL10n l10n;
  final VoidCallback? onTap;
  final ValueChanged<Rect?>? onTapWithRect;
  final bool isFront;

  @override
  State<FoodRecommendationCard> createState() => _FoodRecommendationCardState();
}

class _FoodRecommendationCardState extends State<FoodRecommendationCard> {
  final GlobalKey _cardKey = GlobalKey();

  void _handleTap() {
    if (!widget.isFront) return;
    if (widget.onTapWithRect != null) {
      Rect? rect;
      final renderObj = _cardKey.currentContext?.findRenderObject();
      if (renderObj is RenderBox && renderObj.hasSize) {
        final origin = renderObj.localToGlobal(Offset.zero);
        rect = origin & renderObj.size;
      }
      widget.onTapWithRect!(rect);
    } else {
      widget.onTap?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final l10n = widget.l10n;
    final visual = FoodPhotoCatalog.themeFor(item);

    return BouncyTap(
      scale: 0.98,
      enabled: widget.isFront,
      onTap: widget.isFront ? _handleTap : null,
      child: RepaintBoundary(
        key: _cardKey,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: visual.gradient,
            boxShadow: [
              BoxShadow(
                color: visual.baseColor.withValues(alpha: 0.28),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Full-card edge-to-edge BIG food photograph
              _FoodPhotoBackdrop(
                item: item,
                visual: visual,
                cacheWidth: 720,
              ),

              // 2. Light bottom-only scrim so the big food photo stays vivid & unobstructed
              //    across the upper 65%+ of the card while bottom text stays sharp.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.48, 0.78, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.14),
                      Colors.transparent,
                      visual.baseColor.withValues(alpha: 0.72),
                      visual.baseColor.withValues(alpha: 0.94),
                    ],
                  ),
                ),
              ),

              // 3. Minimal Foreground (Category badge top-start + clean Food Name & subtle arrow)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Row: Small clean Category Pill
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.26),
                              width: 0.9,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                foodCategoryIcon(item.category),
                                size: 12,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              AppText(
                                foodCategoryLabel(item.category, l10n),
                                variant: AppTextVariant.labelSmall,
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const Spacer(),

                    // Clean Food Name + arrow only (keeps ~75% of the card pure big food photo)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: AppText(
                            item.name,
                            variant: AppTextVariant.titleMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            height: 1.16,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            LucideIcons.arrowRight,
                            size: 16,
                            color: visual.baseColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the dedicated full-screen Food Detail Page with an expanding card-color
/// transition (forward = expands from [sourceRect] in the card's exact color to
/// fill the screen; back = smoothly de-expands back into the card).
Future<void> openFoodGuideDetailPage(
  BuildContext context, {
  required FoodRecommendationItem item,
  required FamilyProfile? profile,
  required HecwaL10n l10n,
  Rect? sourceRect,
  String? basedOnSummary,
  String? disclaimer,
}) {
  final visual = FoodPhotoCatalog.themeFor(item);
  return Navigator.of(context, rootNavigator: true).push<void>(
    _ExpandingFoodCardRoute(
      sourceRect: sourceRect,
      visual: visual,
      child: FoodGuideDetailScreen(
        item: item,
        profile: profile,
        l10n: l10n,
        visual: visual,
        basedOnSummary: basedOnSummary,
        disclaimer: disclaimer,
      ),
    ),
  );
}

/// Backward-compatible entry point kept for any existing callers/tests.
/// Delegates directly to the expanding full-screen [openFoodGuideDetailPage].
Future<void> showFoodGuideDetailSheet(
  BuildContext context, {
  required FoodRecommendationItem item,
  required FamilyProfile? profile,
  required HecwaL10n l10n,
  Rect? sourceRect,
  String? basedOnSummary,
  String? disclaimer,
}) {
  return openFoodGuideDetailPage(
    context,
    item: item,
    profile: profile,
    l10n: l10n,
    sourceRect: sourceRect,
    basedOnSummary: basedOnSummary,
    disclaimer: disclaimer,
  );
}

/// Container-transform style route that expands the tapped card's color & rounded
/// silhouette into the full screen on open, and de-expands it cleanly on back.
class _ExpandingFoodCardRoute extends PageRoute<void> {
  _ExpandingFoodCardRoute({
    required this.sourceRect,
    required this.visual,
    required this.child,
  });

  final Rect? sourceRect;
  final FoodCardVisualTheme visual;
  final Widget child;

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 350);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return child;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: animation, child: child);
    }

    final screenSize = MediaQuery.sizeOf(context);
    final fullRect = Offset.zero & screenSize;
    final originRect = sourceRect ??
        Rect.fromCenter(
          center: fullRect.center,
          width: (screenSize.width * 0.82).clamp(240.0, 396.0),
          height: 244.0,
        );

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeInOutCubicEmphasized,
      reverseCurve: Curves.easeInOutCubic,
    );

    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (context, builtChild) {
        final t = curved.value.clamp(0.0, 1.0);
        final rect = Rect.lerp(originRect, fullRect, t)!;
        final radius = ui.lerpDouble(24.0, 0.0, t)!;
        final contentOpacity = const Interval(
          0.16,
          0.86,
          curve: Curves.easeOut,
        ).transform(t);
        final scrimAlpha = (0.28 * t).clamp(0.0, 0.28);

        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: scrimAlpha),
              ),
            ),
            Positioned.fromRect(
              rect: rect,
              child: RepaintBoundary(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: visual.gradient),
                    child: OverflowBox(
                      minWidth: screenSize.width,
                      maxWidth: screenSize.width,
                      minHeight: screenSize.height,
                      maxHeight: screenSize.height,
                      alignment: Alignment.topCenter,
                      child: Opacity(
                        opacity: contentOpacity,
                        child: builtChild,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Dedicated full-screen Food Health Guide page opened by expanding the card.
/// The entire screen adopts the tapped card's signature color & gradient, with
/// concise, numbered step-by-step guidance rather than long paragraphs.
class FoodGuideDetailScreen extends ConsumerWidget {
  const FoodGuideDetailScreen({
    super.key,
    required this.item,
    required this.profile,
    required this.l10n,
    required this.visual,
    this.basedOnSummary,
    this.disclaimer,
  });

  final FoodRecommendationItem item;
  final FamilyProfile? profile;
  final HecwaL10n l10n;
  final FoodCardVisualTheme visual;
  final String? basedOnSummary;
  final String? disclaimer;

  static String _concise(String raw, {int maxChars = 96}) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return '';
    // Prefer the first crisp sentence if it already communicates the key action.
    final sentenceEnd = RegExp(r'[.!?؟।]\s+').firstMatch(cleaned);
    final candidate =
        (sentenceEnd != null && sentenceEnd.start >= 22 && sentenceEnd.start <= maxChars)
        ? cleaned.substring(0, sentenceEnd.start + 1).trim()
        : cleaned;
    if (candidate.length <= maxChars) return candidate;
    final cut = candidate.lastIndexOf(' ', maxChars - 1);
    return '${candidate.substring(0, cut > 28 ? cut : maxChars - 1).trim()}…';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voiceState = ref.watch(voiceServiceProvider);
    final voiceId = 'food_${item.id}';
    final isSpeaking =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.playing;
    final isLoadingSpeech =
        voiceState.activeId == voiceId &&
        voiceState.status == VoiceStatus.loading;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final topInset = MediaQuery.paddingOf(context).top;
    final heroPhotoSize = screenWidth >= 840
        ? 304.0
        : (screenWidth * 0.68).clamp(228.0, 276.0);
    final heroStageHeight = heroPhotoSize + 136.0;

    // Short, essential step-by-step items ONLY:
    // Keep Best Time to Eat, Medicine & Safety Note, and Tips & Watch-Outs.
    // Omit How Much (Portion), AI Note for user, and How to Serve & Prepare.
    final steps = <({IconData icon, String title, String detail})>[
      if (item.bestTime.trim().isNotEmpty)
        (
          icon: LucideIcons.clock,
          title: l10n.t('food_best_time'),
          detail: _concise(item.bestTime, maxChars: 84),
        ),
      if (item.medicineNote.trim().isNotEmpty)
        (
          icon: LucideIcons.pill,
          title: l10n.t('food_medicine_note'),
          detail: _concise(item.medicineNote, maxChars: 96),
        ),
      if (item.cautions.isNotEmpty)
        (
          icon: LucideIcons.info,
          title: l10n.t('food_tips'),
          detail: item.cautions
              .take(2)
              .map((tip) => _concise(tip, maxChars: 72))
              .join(' • '),
        ),
    ];

    return Scaffold(
      backgroundColor: visual.baseColor,
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: visual.gradient),
        child: CustomScrollView(
          slivers: [
            // 1. Editorial Hero Stage: BIG food image placed slightly down & to the right
            SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: SizedBox(
                    height: heroStageHeight + topInset,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Big circular food image positioned a little down and to the right
                        PositionedDirectional(
                          top: topInset + 64,
                          end: -22,
                          child: Container(
                            width: heroPhotoSize,
                            height: heroPhotoSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.28),
                                width: 3.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 34,
                                  offset: const Offset(-6, 16),
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: _FoodPhotoBackdrop(
                                item: item,
                                visual: visual,
                                cacheWidth: 960,
                                centeredFallback: true,
                              ),
                            ),
                          ),
                        ),

                        // Top Bar + Bottom-Start Title overlaid cleanly (zero heavy cards)
                        SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Top bar: Back (triggers smooth de-expand) + Listen
                                Row(
                                  children: [
                                    Tooltip(
                                      message: 'Back',
                                      child: BouncyTap(
                                        scale: 0.92,
                                        onTap: () => Navigator.of(context).pop(),
                                        child: Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: 0.22,
                                            ),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white.withValues(
                                                alpha: 0.28,
                                              ),
                                            ),
                                          ),
                                          child: const Icon(
                                            LucideIcons.arrowLeft,
                                            size: 20,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    Tooltip(
                                      message: isSpeaking
                                          ? 'Stop'
                                          : 'Quick summary audio',
                                      child: BouncyTap(
                                        scale: 0.94,
                                        onTap: isLoadingSpeech
                                            ? null
                                            : () => ref
                                                  .read(
                                                    voiceServiceProvider
                                                        .notifier,
                                                  )
                                                  .toggleSpeak(
                                                    id: voiceId,
                                                    text: item
                                                        .toShortSpokenSummary(),
                                                    languageCode:
                                                        l10n.language.code,
                                                  ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (isLoadingSpeech)
                                                SizedBox(
                                                  width: 14,
                                                  height: 14,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: visual.baseColor,
                                                      ),
                                                )
                                              else
                                                Icon(
                                                  isSpeaking
                                                      ? LucideIcons.square
                                                      : LucideIcons.volume2,
                                                  size: 15,
                                                  color: visual.baseColor,
                                                ),
                                              const SizedBox(width: 6),
                                              AppText(
                                                isSpeaking ? 'Stop' : 'Listen',
                                                variant:
                                                    AppTextVariant.labelSmall,
                                                color: visual.baseColor,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                const Spacer(),

                                // Category pill + Food title directly on canvas
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.22),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: AppText(
                                    foodCategoryLabel(item.category, l10n),
                                    variant: AppTextVariant.labelSmall,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: (screenWidth - 40).clamp(
                                      220.0,
                                      520.0,
                                    ),
                                  ),
                                  child: AppText(
                                    item.name,
                                    variant: AppTextVariant.headlineMedium,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    height: 1.14,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 2. Clean Cardless Step-by-Step Info directly on the Expanded Color Canvas
            SliverToBoxAdapter(
              child: SafeArea(
                top: false,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Clean cardless typography rows with subtle hairline dividers
                          for (var i = 0; i < steps.length; i++) ...[
                            _FoodStepRow(
                              stepNumber: i + 1,
                              icon: steps[i].icon,
                              title: steps[i].title,
                              detail: steps[i].detail,
                              accentColor: visual.baseColor,
                            ),
                            if (i < steps.length - 1)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                child: Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                              ),
                          ],

                          const SizedBox(height: 24),

                          // Daily nutrition / doctor guidance disclaimer
                          AppText(
                            (disclaimer != null && disclaimer!.isNotEmpty)
                                ? disclaimer!
                                : l10n.t('diet_guide_sub'),
                            variant: AppTextVariant.labelSmall,
                            color: Colors.white.withValues(alpha: 0.78),
                            textAlign: TextAlign.start,
                            height: 1.45,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pure cardless step row directly on the expanded color canvas (no box/card chrome).
class _FoodStepRow extends StatelessWidget {
  const _FoodStepRow({
    required this.stepNumber,
    required this.icon,
    required this.title,
    required this.detail,
    required this.accentColor,
  });

  final int stepNumber;
  final IconData icon;
  final String title;
  final String detail;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          margin: const EdgeInsets.only(top: 1),
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          child: AppText(
            '$stepNumber',
            variant: AppTextVariant.labelMedium,
            color: accentColor,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: Colors.white.withValues(alpha: 0.84),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: AppText(
                      title,
                      variant: AppTextVariant.labelLarge,
                      color: Colors.white.withValues(alpha: 0.88),
                      fontWeight: FontWeight.w700,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              AppText(
                detail,
                variant: AppTextVariant.bodyMedium,
                color: Colors.white,
                fontWeight: FontWeight.w500,
                height: 1.42,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
