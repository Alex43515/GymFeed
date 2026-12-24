import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '/backend/supabase/repositories/content_safety_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/components/content_safety/report_content_sheet.dart';
import '/custom_code/widgets/create_ui.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/pages/core_pages/profile_other/profile_other_widget.dart';
import 'sticker_layer.dart';

/// Opens someone's profile. Tests replace it.
Future<void> Function(BuildContext context, String username)
openStickerProfile = _openProfile;

Future<void> _openProfile(BuildContext context, String username) async {
  await context.pushNamed(
    ProfileOtherWidget.routeName,
    queryParameters: {
      'username': serializeParam(username, ParamType.String),
    }.withoutNulls,
  );
}

/// The profile of a mention, also when that person has a new name since.
Future<void> openMention(BuildContext context, MediaSticker sticker) async {
  String? name;
  try {
    name = await StickerRepository.instance.server
        .username('${sticker.data['user_id']}')
        .timeout(const Duration(seconds: 4));
  } catch (error) {
    debugPrint('Mention failed: $error');
  }
  if (name == null || name.isEmpty) name = '${sticker.data['title']}';
  if (context.mounted) await openStickerProfile(context, name);
}

Future<T?> _sheet<T>(BuildContext context, Widget sheet) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => sheet,
    );

/// A place, and the way to it.
Future<void> showPlace(BuildContext context, MediaSticker sticker) {
  final area = '${sticker.data['area'] ?? ''}';
  final lat = sticker.data['lat'], lng = sticker.data['lng'];
  return _sheet(
    context,
    StickerSheet(
      title: stickerTitle(sticker),
      translate: false,
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (area.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Text(
                  area,
                  textAlign: TextAlign.center,
                  style: stickerText(context, 13.5, muted: true),
                ),
              ),
            if (lat is num && lng is num)
              KeyedSubtree(
                key: const Key('place-map'),
                child: createPrimaryButton(
                  context,
                  label: context.uiText('Open in maps'),
                  onTap: () => launchUrl(
                    Uri.https('www.google.com', '/maps/search/', {
                      'api': '1',
                      'query': '$lat,$lng',
                    }),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Asks for an answer and sends it.
Future<void> writeAnswer(BuildContext context, MediaSticker sticker) => _sheet(
  context,
  StickerSheet(
    title: stickerTitle(sticker),
    translate: false,
    child: _AnswerForm(sticker: sticker),
  ),
);

class _AnswerForm extends StatefulWidget {
  const _AnswerForm({required this.sticker});

  final MediaSticker sticker;

  @override
  State<_AnswerForm> createState() => _AnswerFormState();
}

class _AnswerFormState extends State<_AnswerForm> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _problem = null;
    });
    try {
      await StickerRepository.instance.answer(
        widget.sticker.id,
        _text.text.trim(),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      debugPrint('Answer failed: $error');
      if (!mounted) return;
      setState(() {
        _sending = false;
        _problem = '$error'.contains('five answers')
            ? 'You already sent five answers here.'
            : 'Your answer was not sent. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_sending && _text.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('answer-text'),
          controller: _text,
          autofocus: true,
          enabled: !_sending,
          maxLength: 200,
          minLines: 1,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          cursorColor: FlutterFlowTheme.of(context).primary,
          style: stickerText(context, 14.5),
          onChanged: (_) => setState(() {}),
          decoration: createInputDecoration(
            context,
            hintText: context.uiText('Write an answer'),
          ).copyWith(counterText: ''),
        ),
        const SizedBox(height: 10),
        Text(
          context.uiText(
            _problem ??
                'Only the person who asked sees your answer and your name.',
          ),
          textAlign: TextAlign.center,
          style: stickerText(context, 12.5, muted: true).copyWith(
            color: _problem == null
                ? kCreateHint
                : FlutterFlowTheme.of(context).error,
          ),
        ),
        const SizedBox(height: 16),
        Opacity(
          opacity: ready ? 1 : 0.4,
          child: KeyedSubtree(
            key: const Key('answer-send'),
            child: createPrimaryButton(
              context,
              label: context.uiText('Send'),
              onTap: ready ? _send : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Everything people wrote, for the person who asked.
Future<void> showAnswers(BuildContext context, MediaSticker sticker) => _sheet(
  context,
  StickerSheet(
    title: stickerTitle(sticker),
    translate: false,
    child: _Answers(sticker: sticker),
  ),
);

class _Answers extends StatefulWidget {
  const _Answers({required this.sticker});

  final MediaSticker sticker;

  @override
  State<_Answers> createState() => _AnswersState();
}

class _AnswersState extends State<_Answers> {
  List<QuestionAnswer>? _answers;
  bool _failed = false;

  /// The one that is about to be deleted.
  String? _asking;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final answers = await StickerRepository.instance.answersOf(
        widget.sticker.id,
      );
      if (mounted) setState(() => _answers = answers);
    } catch (error) {
      debugPrint('Answers failed: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _report(QuestionAnswer answer) async {
    final blocked = await _sheet<bool>(
      context,
      ReportContentSheet(
        contentId: answer.id,
        authorId: answer.userId,
        authorUsername: answer.username,
        evidence: answer.text,
        contentType: ReportedContentType.answer,
      ),
    );
    // The answers of someone who is blocked are not shown any more.
    if (blocked == true && mounted) await _load();
  }

  Future<void> _delete(QuestionAnswer answer) async {
    setState(() {
      _asking = null;
      _answers = [
        for (final other in _answers!)
          if (other.id != answer.id) other,
      ];
    });
    try {
      await StickerRepository.instance.deleteAnswer(
        widget.sticker.id,
        answer.id,
      );
    } catch (error) {
      debugPrint('Deleting an answer failed: $error');
      // It is still there: show what the server has.
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final answers = _answers;
    if (answers == null && !_failed) {
      return SizedBox(
        height: 160,
        child: Center(
          child: CircularProgressIndicator(
            color: FlutterFlowTheme.of(context).primary,
            strokeWidth: 2.5,
          ),
        ),
      );
    }
    if (answers == null || answers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
        child: Column(
          children: [
            Text(
              context.uiText(
                answers == null
                    ? 'This could not be loaded. Try again.'
                    : 'Answers from people will be here.',
              ),
              textAlign: TextAlign.center,
              style: stickerText(context, 14, muted: true),
            ),
            if (answers == null) ...[
              const SizedBox(height: 16),
              createChip(
                context,
                label: context.uiText('Try again'),
                selected: false,
                onTap: () {
                  setState(() => _failed = false);
                  unawaited(_load());
                },
              ),
            ],
          ],
        ),
      );
    }
    return createCard(
      context,
      child: Column(
        children: [
          for (final (i, answer) in answers.indexed) ...[
            if (i > 0) createInnerDivider(),
            _row(answer),
          ],
        ],
      ),
    );
  }

  Widget _row(QuestionAnswer answer) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
    child: Row(
      children: [
        Expanded(
          child: GestureDetector(
            key: Key('answer-${answer.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => openStickerProfile(context, answer.username),
            child: Row(
              children: [
                PersonPicture(photoUrl: answer.photoUrl, name: answer.username),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '@${answer.username}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: stickerText(context, 12.5, muted: true),
                      ),
                      Text(answer.text, style: stickerText(context, 14.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_asking == answer.id)
          TextButton(
            key: Key('answer-delete-yes-${answer.id}'),
            onPressed: () => _delete(answer),
            child: Text(
              context.uiText('Delete'),
              style: stickerText(
                context,
                13.5,
                weight: FontWeight.w600,
              ).copyWith(color: FlutterFlowTheme.of(context).error),
            ),
          )
        else ...[
          IconButton(
            key: Key('answer-report-${answer.id}'),
            tooltip: context.uiText('Report'),
            visualDensity: VisualDensity.compact,
            onPressed: () => _report(answer),
            icon: const Icon(Icons.flag_outlined, color: kCreateHint, size: 20),
          ),
          IconButton(
            key: Key('answer-delete-${answer.id}'),
            visualDensity: VisualDensity.compact,
            tooltip: context.uiText('Delete'),
            onPressed: () => setState(() => _asking = answer.id),
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: kCreateHint,
              size: 20,
            ),
          ),
        ],
      ],
    ),
  );
}

/// A small round picture, or the first letter.
class PersonPicture extends StatelessWidget {
  const PersonPicture({super.key, required this.photoUrl, required this.name});

  final String photoUrl;
  final String name;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    clipBehavior: Clip.antiAlias,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      color: kCreateSurfaceAlt,
      shape: BoxShape.circle,
    ),
    child: photoUrl.isEmpty
        ? _letter(context)
        : Image.network(
            photoUrl,
            width: 38,
            height: 38,
            fit: BoxFit.cover,
            errorBuilder: (context, _, __) => _letter(context),
          ),
  );

  Widget _letter(BuildContext context) => Text(
    name.isEmpty ? '?' : name.characters.first.toUpperCase(),
    style: stickerText(context, 15, weight: FontWeight.w600),
  );
}
