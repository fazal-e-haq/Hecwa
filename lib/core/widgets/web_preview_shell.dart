import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// A web-only viewport for reviewing the real mobile and tablet app layouts.
class WebPreviewShell extends StatefulWidget {
  const WebPreviewShell({super.key, required this.child});

  final Widget child;

  @override
  State<WebPreviewShell> createState() => _WebPreviewShellState();
}

class _WebPreviewShellState extends State<WebPreviewShell> {
  static const _driveFolderUrl =
      'https://drive.google.com/drive/folders/1lOS7fD4Y2GR8Z9lepi9zSqXn1vDE-T67';
  static const _apkUrl = String.fromEnvironment(
    'HECWA_APK_URL',
    defaultValue: _driveFolderUrl,
  );
  static const _demoVideoUrl = String.fromEnvironment(
    'HECWA_DEMO_VIDEO_URL',
    defaultValue: _driveFolderUrl,
  );
  bool _tablet = false;

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This link could not be opened.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final targetWidth = _tablet ? 800.0 : 412.0;
    final media = MediaQuery.of(context);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xFFF2F7F5),
        child: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: Color(0xFFDCE8E3))),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  runSpacing: 10,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Center(
                            child: SvgPicture.asset(
                              'assets/icons/ai_doctor.svg',
                              width: 23,
                              height: 23,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Hecwa',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF134E4A),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('App preview', style: theme.textTheme.bodySmall),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _apkUrl.isEmpty
                              ? null
                              : () => _open(_apkUrl),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Download APK'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _demoVideoUrl.isEmpty
                              ? null
                              : () => _open(_demoVideoUrl),
                          icon: const Icon(Icons.play_circle_outline, size: 18),
                          label: const Text('Demo video'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Column(
                children: [
                  Text(
                    'Hecwa is designed for phones and tablets. This website is a preview of how the app looks on those devices.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF42645F),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Mobile view'),
                        avatar: const Icon(Icons.smartphone, size: 17),
                        selected: !_tablet,
                        onSelected: (_) => setState(() => _tablet = false),
                      ),
                      ChoiceChip(
                        label: const Text('Tablet view'),
                        avatar: const Icon(Icons.tablet_mac, size: 17),
                        selected: _tablet,
                        onSelected: (_) => setState(() => _tablet = true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final appSize = Size(
                    bounds.maxWidth < targetWidth
                        ? bounds.maxWidth
                        : targetWidth,
                    bounds.maxHeight,
                  );
                  return Center(
                    child: SizedBox(
                      width: appSize.width,
                      height: appSize.height,
                      child: MediaQuery(
                        data: media.copyWith(
                          size: appSize,
                          padding: EdgeInsets.zero,
                          viewPadding: EdgeInsets.zero,
                        ),
                        child: widget.child,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
