import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '/components/stickers/sticker_answers.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'hashtag_page.dart';

/// The same rules as on the server: a name is what the sign-up allows, and an
/// e-mail address is not a name.
final _links = RegExp(
  r'(?<![\p{L}\p{N}_@.])@([A-Za-z0-9_]{3,30})(?![A-Za-z0-9_])'
  r'|#([\p{L}\p{N}_]{1,60})',
  unicode: true,
);

/// [text] with every @name and #word as a link.
List<InlineSpan> linkedSpans(
  BuildContext context,
  String text, {
  List<GestureRecognizer>? recognizers,
}) {
  final spans = <InlineSpan>[];
  var from = 0;
  for (final match in _links.allMatches(text)) {
    if (match.start > from) {
      spans.add(TextSpan(text: text.substring(from, match.start)));
    }
    final name = match[1], word = match[2];
    final tap = TapGestureRecognizer()
      ..onTap = () => name != null
          ? openStickerProfile(context, name)
          : openHashtag(context, word!);
    recognizers?.add(tap);
    spans.add(TextSpan(
      text: match[0],
      style: TextStyle(
        color: FlutterFlowTheme.of(context).primary,
        fontWeight: FontWeight.w500,
      ),
      mouseCursor: SystemMouseCursors.click,
      recognizer: tap,
    ));
    from = match.end;
  }
  if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
  return spans;
}

/// A text of a person, with links.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text,
      {super.key, required this.style, this.maxLines, this.overflow});

  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  final _recognizers = <GestureRecognizer>[];
  List<InlineSpan>? _spans;

  void _clear() {
    for (final one in _recognizers) {
      one.dispose();
    }
    _recognizers.clear();
    _spans = null;
  }

  @override
  void didUpdateWidget(covariant LinkedText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(
          children: _spans ??=
              linkedSpans(context, widget.text, recognizers: _recognizers),
        ),
        style: widget.style,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      );
}
