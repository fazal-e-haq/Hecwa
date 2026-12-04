import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/hecwa_models.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';

/// Shift by local calendar days instead of 24-hour durations so clock changes
/// do not duplicate or skip a calendar date.
DateTime trackerDateAt(DateTime day, int offset) => day.isUtc
    ? DateTime.utc(day.year, day.month, day.day + offset)
    : DateTime(day.year, day.month, day.day + offset);

bool trackerItemScheduledOn(MedicationRecord item, DateTime date) {
  int dateKey(DateTime value) =>
      value.year * 10000 + value.month * 100 + value.day;
  final key = dateKey(date);
  if (key < dateKey(DateTime.fromMillisecondsSinceEpoch(item.startDate))) {
    return false;
  }
  final end = item.endDate;
  return end == null ||
      key <= dateKey(DateTime.fromMillisecondsSinceEpoch(end));
}

/// A centered, bounded calendar wheel. The rail repaints on drag; the schedule
/// outside the wheel changes only once the selected page settles.
class TrackerDateWheel extends StatefulWidget {
  const TrackerDateWheel({
    super.key,
    required this.today,
    required this.selectedOffset,
    required this.onOffsetChanged,
  });

  final DateTime today;
  final int selectedOffset;
  final ValueChanged<int> onOffsetChanged;

  static const historyDays = 30;
  static const upcomingDays = 14;

  @override
  State<TrackerDateWheel> createState() => _TrackerDateWheelState();
}

class _TrackerDateWheelState extends State<TrackerDateWheel> {
  static const _todayPage = TrackerDateWheel.historyDays;
  static const _lastPage = _todayPage + TrackerDateWheel.upcomingDays;
  late final PageController _controller = PageController(
    initialPage: _pageFor(widget.selectedOffset),
    viewportFraction: 0.22,
  );

  int _pageFor(int offset) => (_todayPage + offset).clamp(0, _lastPage);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _selectPage(int page) {
    if (!_controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(page);
    } else {
      _controller.animateToPage(
        page,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _onScrollEnd(ScrollEndNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.horizontal) {
      return false;
    }
    // Scroll notifications are emitted after layout. Move state on the next
    // frame rather than rebuilding the outer tracker during rail layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_controller.hasClients ||
          _controller.position.isScrollingNotifier.value) {
        return;
      }
      final page = _controller.page?.round();
      if (page == null) return;
      final offset = page - _todayPage;
      if (offset == widget.selectedOffset) return;
      HapticFeedback.selectionClick();
      widget.onOffsetChanged(offset);
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final tall = textScale > 1.12;
    final selectedDate = trackerDateAt(widget.today, widget.selectedOffset);
    final wheelHeight = tall ? 112.0 : 96.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppText(
                DateFormat('MMMM yyyy').format(selectedDate),
                variant: AppTextVariant.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                color: tokens.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(
              height: 48,
              child: widget.selectedOffset != 0
                  ? TextButton.icon(
                      onPressed: () => _selectPage(_todayPage),
                      icon: const Icon(LucideIcons.rotateCcw, size: 14),
                      label: const Text('Today'),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
        RepaintBoundary(
          child: SizedBox(
            height: wheelHeight,
            child: NotificationListener<ScrollEndNotification>(
              onNotification: _onScrollEnd,
              child: PageView.builder(
                key: const ValueKey('tracker-calendar'),
                controller: _controller,
                itemCount: _lastPage + 1,
                // PageView wraps this with its snap-to-page physics. Clamping
                // keeps the first/last date bounded on both mobile platforms.
                physics: const ClampingScrollPhysics(),
                allowImplicitScrolling: true,
                itemBuilder: (context, page) {
                  final offset = page - _todayPage;
                  final day = trackerDateAt(widget.today, offset);
                  final isSelected = offset == widget.selectedOffset;
                  final isToday = offset == 0;
                  void select() => _selectPage(page);
                  return Semantics(
                    label: DateFormat('EEEE, d MMMM yyyy').format(day),
                    selected: isSelected,
                    button: true,
                    onTap: select,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: select,
                      child: Center(
                        child: AnimatedBuilder(
                          animation: _controller,
                          child: _DateTile(
                            day: day,
                            height: wheelHeight - 14,
                            isSelected: isSelected,
                            isToday: isToday,
                          ),
                          builder: (context, child) {
                            if (reduceMotion) return child!;
                            final current =
                                _controller.hasClients &&
                                    _controller.position.haveDimensions
                                ? _controller.page
                                : null;
                            final delta =
                                ((current ??
                                            _pageFor(widget.selectedOffset)
                                                .toDouble()) -
                                        page)
                                    .clamp(-2.0, 2.0)
                                    .toDouble();
                            final distance = delta.abs();
                            final scale = 1 - distance * 0.075;
                            return Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, 0.0016)
                                ..rotateY(delta * 0.23)
                                ..scaleByDouble(scale, scale, 1, 1),
                              child: Transform.translate(
                                offset: Offset(0, distance * 4),
                                child: child,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.day,
    required this.height,
    required this.isSelected,
    required this.isToday,
  });

  final DateTime day;
  final double height;
  final bool isSelected;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;
    final foreground = isSelected ? colors.onPrimary : tokens.textPrimary;
    return Container(
      constraints: const BoxConstraints(maxWidth: 88),
      width: double.infinity,
      height: height,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isToday && !isSelected ? colors.primary : tokens.subtleBorder,
        ),
        color: isSelected ? null : tokens.surfaceElevated,
        gradient: isSelected
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.primary, tokens.primaryGradientEnd],
              )
            : null,
        boxShadow: isSelected
            ? [
                BoxShadow(
                  color: colors.primary.withValues(alpha: 0.23),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppText(
                DateFormat('EEE').format(day),
                variant: AppTextVariant.labelSmall,
                color: isSelected ? foreground : tokens.textSecondary,
                fontWeight: FontWeight.w600,
              ),
              const SizedBox(height: 4),
              AppText(
                '${day.day}',
                variant: AppTextVariant.titleMedium,
                color: foreground,
                fontWeight: FontWeight.w800,
              ),
              const SizedBox(height: 4),
              Container(
                width: 12,
                height: 3,
                decoration: BoxDecoration(
                  color: isToday
                      ? (isSelected ? foreground : colors.primary)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
