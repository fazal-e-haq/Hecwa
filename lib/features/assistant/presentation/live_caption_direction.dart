import 'dart:ui' show TextDirection;

import 'package:intl/intl.dart' show Bidi;

final _captionLetter = RegExp(r'\p{L}', unicode: true);

/// The user's selected UI language may differ from what was just spoken.
/// Inspect the actual transcript and never reshape its medicine names or units.
TextDirection liveCaptionDirection(
  String transcript, {
  required TextDirection fallback,
}) {
  if (!_captionLetter.hasMatch(transcript)) {
    return fallback;
  }
  return Bidi.detectRtlDirectionality(transcript)
      ? TextDirection.rtl
      : TextDirection.ltr;
}
