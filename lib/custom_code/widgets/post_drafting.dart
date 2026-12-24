import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '/app_state.dart';
import '/backend/media/post_draft.dart';
import '/backend/media/post_outbox.dart';
import '/backend/supabase/supabase_records.dart';
import '/components/stickers/sticker_layer.dart' show StickerSheet;
import '/custom_code/widgets/create_ui.dart';
import '/custom_code/widgets/media_request_headers.dart';
import '/custom_code/widgets/post_media_controller.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/flutter_flow_theme.dart';

/// Keeps what a person makes on a "Create" screen as a draft, and hands it
/// over to [PostOutbox] when they share it.
mixin PostDrafting<T extends StatefulWidget> on State<T> {
  final media = PostMediaController();

  bool get draftIsFood;

  /// The text fields by their names in [PostDraft.fields].
  Map<String, TextEditingController> get draftTexts;

  /// Everything else this screen asks for.
  Map<String, dynamic> readDraftChoices();
  void showDraftChoices(Map<String, dynamic> fields);

  /// Goes back to where the person came from.
  void closeDrafting();

  String? _id;
  String _saved = '';
  Timer? _timer;
  bool _over = false;
  bool _hadContent = false;
  List<PostDraftSummary> drafts = const [];

  PostDraftStore get _store => PostDraftStore.instance;

  bool get hasDraftContent =>
      !media.isEmpty ||
      draftTexts.values.any((text) => text.text.trim().isNotEmpty);

  /// Call at the end of initState.
  void startDrafting() {
    for (final listenable in <Listenable>[media, ...draftTexts.values]) {
      listenable.addListener(noteDraft);
    }
    unawaited(loadDrafts());
  }

  /// Call at the start of dispose.
  void stopDrafting() {
    _timer?.cancel();
    for (final text in draftTexts.values) {
      text.removeListener(noteDraft);
    }
    if (_over) return;
    // Closed in another way than with the buttons: nothing is lost.
    if (hasDraftContent) {
      unawaited(_save(_read()));
    } else if (_id case final id?) {
      unawaited(_store.delete(id));
    }
    media
      ..removeListener(noteDraft)
      ..dispose();
  }

  Future<void> loadDrafts() async {
    try {
      final found = [
        for (final draft in await _store.list())
          if (!draft.sending && draft.food == draftIsFood && draft.id != _id)
            draft,
      ];
      if (mounted && !_over) setState(() => drafts = found);
    } catch (error) {
      debugPrint('Drafts could not be loaded: $error');
    }
  }

  PostDraft _read({bool sending = false}) => PostDraft(
        id: _id,
        food: draftIsFood,
        sending: sending,
        media: media.records,
        fields: {
          for (final MapEntry(:key, :value) in draftTexts.entries)
            key: value.text,
          ...readDraftChoices(),
          'call_to_action_enabled': FFAppState().calltoactionenabled,
          'call_to_action_text': FFAppState().calltoactiontext,
          'call_to_action_link': FFAppState().calltoactionurl,
          'labels': FFAppState().imageLabels,
          'tagged': [
            for (final person in FFAppState().taggedUsers) person.id,
          ],
          'tag_rows': media.tagRows(
            FFAppState().taggedUsers.map((person) => person.id),
          ),
        },
      );

  /// Saves a moment after a change, so that a call or a closed app loses
  /// nothing. Call it from build for choices that have no listener.
  void noteDraft() {
    if (_over) return;
    if (hasDraftContent != _hadContent) {
      _hadContent = hasDraftContent;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    if (!_store.available || !_hadContent || (_timer?.isActive ?? false)) {
      return;
    }
    _timer = Timer(const Duration(seconds: 2), () => _save(_read()));
  }

  Future<bool> _save(PostDraft draft) async {
    _id = draft.id;
    // Which files belong to it changes only together with these.
    final now = jsonEncode([
      draft.fields,
      for (final one in draft.media)
        [
          identityHashCode(one.photo),
          identityHashCode(one.video),
          identityHashCode(one.cover),
          one.item?.toRow(),
          one.sent?.toRow(),
          for (final sticker in one.stickers) sticker.toRow(),
        ],
    ]);
    if (now == _saved) return true;
    try {
      await _store.save(draft);
      _saved = now;
      return true;
    } catch (error) {
      debugPrint('The draft was not saved: $error');
      return false;
    }
  }

  Future<void> openDraft(PostDraftSummary summary) async {
    final draft = await _store.open(summary.id);
    if (!mounted) return;
    if (draft == null) return loadDrafts();
    _id = draft.id;
    for (final MapEntry(:key, :value) in draftTexts.entries) {
      value.text = (draft.fields[key] ?? '') as String;
    }
    FFAppState().update(() {
      FFAppState()
        ..calltoactionenabled = draft.fields['call_to_action_enabled'] == true
        ..calltoactiontext =
            (draft.fields['call_to_action_text'] ?? '') as String
        ..calltoactionurl =
            (draft.fields['call_to_action_link'] ?? '') as String
        ..taggedUsers = [
          for (final id in (draft.fields['tagged'] as List?) ?? const [])
            if (supaUserRef(id as String) case final DocumentReference person?)
              person,
        ];
    });
    setState(() {
      showDraftChoices(draft.fields);
      drafts = const [];
    });
    media
      ..restore(draft.media)
      ..restoreTags(
        ((draft.fields['tag_rows'] as List?) ?? const []).whereType<Map>(),
      );
  }

  Future<void> deleteDraft(PostDraftSummary draft) async {
    await _store.delete(draft.id);
    await loadDrafts();
  }

  static void _clearSharedChoices() {
    FFAppState().update(() {
      FFAppState()
        ..taggedUsers = []
        ..calltoactionenabled = false
        ..calltoactiontext = ''
        ..calltoactionurl = '';
    });
  }

  /// Hands the post over. The person can go on at once.
  void shareDraft() {
    if (_over) return;
    PostOutbox.instance.send(_read(sending: true), media);
    _finish();
  }

  void _finish() {
    _over = true;
    _timer?.cancel();
    media.removeListener(noteDraft);
    _clearSharedChoices();
  }

  /// Asks what should happen with an unfinished post.
  Future<void> leaveDrafting() async {
    if (_over) return;
    if (hasDraftContent) {
      final choice = await showModalBottomSheet<PostLeave>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => PostLeaveSheet(canSave: _store.available),
      );
      if (choice == null || !mounted) return;
      _timer?.cancel();
      if (choice == PostLeave.save) {
        if (!await _save(_read())) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text(context.uiText(
                  'The draft was not saved. Check the free space on your phone.')),
            ));
          return;
        }
        if (!mounted) return;
      } else if (_id case final id?) {
        unawaited(_store.delete(id));
      }
    } else if (_id case final id?) {
      unawaited(_store.delete(id));
    }
    _finish();
    media.dispose();
    closeDrafting();
  }
}

enum PostLeave { save, discard }

class PostLeaveSheet extends StatelessWidget {
  const PostLeaveSheet({super.key, required this.canSave});
  final bool canSave;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    Widget row(String key, IconData icon, String label, Color color,
            VoidCallback onTap) =>
        InkWell(
          key: Key(key),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  context.uiText(label),
                  style: theme.bodyMedium.override(
                    fontFamily: 'Poppins',
                    color: color,
                    fontSize: 14.5,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ]),
          ),
        );
    return StickerSheet(
      title: canSave ? 'Keep this for later?' : 'Discard this post?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canSave) ...[
            createPrimaryButton(
              context,
              label: context.uiText('Save draft'),
              onTap: () => Navigator.pop(context, PostLeave.save),
            ),
            const SizedBox(height: 14),
          ],
          createCard(
            context,
            child: Column(children: [
              row('draft-discard', Icons.delete_outline_rounded, 'Discard',
                  theme.error, () => Navigator.pop(context, PostLeave.discard)),
              createInnerDivider(),
              row('draft-keep-editing', Icons.edit_outlined, 'Keep editing',
                  theme.tertiary, () => Navigator.pop(context)),
            ]),
          ),
        ],
      ),
    );
  }
}

/// "Drafts 2 >" above an empty form.
class PostDraftsRow extends StatelessWidget {
  const PostDraftsRow({
    super.key,
    required this.drafts,
    required this.onOpen,
    required this.onDelete,
  });

  final List<PostDraftSummary> drafts;
  final ValueChanged<PostDraftSummary> onOpen;
  final Future<void> Function(PostDraftSummary) onDelete;

  Future<void> _choose(BuildContext context) async {
    final chosen = await showModalBottomSheet<PostDraftSummary>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PostDraftsSheet(drafts: drafts, onDelete: onDelete),
    );
    if (chosen != null) onOpen(chosen);
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
        key: const Key('post-drafts'),
        child: createCard(
          context,
          child: createChoiceRow(
            context,
            label: context.uiText('Drafts'),
            value: '${drafts.length}',
            onTap: () => _choose(context),
          ),
        ),
      );
}

class PostDraftsSheet extends StatefulWidget {
  const PostDraftsSheet(
      {super.key, required this.drafts, required this.onDelete});
  final List<PostDraftSummary> drafts;
  final Future<void> Function(PostDraftSummary) onDelete;

  @override
  State<PostDraftsSheet> createState() => _PostDraftsSheetState();
}

class _PostDraftsSheetState extends State<PostDraftsSheet> {
  late final _drafts = [...widget.drafts];

  /// The first tap on the bin asks, the second one deletes.
  String? _asking;

  Future<void> _delete(PostDraftSummary draft) async {
    if (_asking != draft.id) return setState(() => _asking = draft.id);
    setState(() => _drafts.remove(draft));
    await widget.onDelete(draft);
    if (mounted && _drafts.isEmpty) Navigator.pop(context);
  }

  /// Flutter writes Serbian months in Cyrillic, the app is in Latin.
  String _day(BuildContext context, DateTime date) =>
      Localizations.localeOf(context).languageCode == 'sr'
          ? '${date.day}.${date.month}.${date.year}.'
          : MaterialLocalizations.of(context).formatShortDate(date);

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final dates = MaterialLocalizations.of(context);
    TextStyle style(double size, Color color, FontWeight weight) =>
        theme.bodyMedium.override(
          fontFamily: 'Poppins',
          color: color,
          fontSize: size,
          letterSpacing: 0,
          fontWeight: weight,
        );
    return StickerSheet(
      title: 'Drafts',
      child: Column(
        children: [
          for (final draft in _drafts)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: createCard(
                context,
                child: InkWell(
                  key: Key('draft-${draft.id}'),
                  borderRadius: BorderRadius.circular(kCreateRadius),
                  onTap: () => Navigator.pop(context, draft),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      PostPicture(
                        bytes: draft.picture,
                        url: draft.pictureUrl,
                        isVideo: draft.isVideo,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              draft.title.isEmpty
                                  ? context.uiText('Without text')
                                  : draft.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  style(14, theme.tertiary, FontWeight.w500),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_day(context, draft.savedAt)}, '
                              '${dates.formatTimeOfDay(TimeOfDay.fromDateTime(draft.savedAt), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}',
                              style:
                                  style(12, kCreateHint, FontWeight.normal),
                            ),
                          ],
                        ),
                      ),
                      if (_asking == draft.id)
                        TextButton(
                          key: Key('draft-delete-sure-${draft.id}'),
                          onPressed: () => _delete(draft),
                          child: Text(context.uiText('Delete'),
                              style:
                                  style(13, theme.error, FontWeight.w600)),
                        )
                      else
                        IconButton(
                          key: Key('draft-delete-${draft.id}'),
                          tooltip: context.uiText('Delete'),
                          onPressed: () => _delete(draft),
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: kCreateHint, size: 20),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The small picture of a post that is not shared yet.
class PostPicture extends StatelessWidget {
  const PostPicture({
    super.key,
    this.bytes,
    this.url = '',
    this.isVideo = false,
    this.size = 52,
  });

  final Uint8List? bytes;
  final String url;
  final bool isVideo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final address = functions.bunnyCDNImagePath(url);
    final picture = bytes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: size,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: kCreateSurfaceAlt),
          if (picture != null)
            Image.memory(picture,
                fit: BoxFit.cover,
                cacheWidth: 200,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const SizedBox.shrink())
          else if (address.isNotEmpty)
            CachedNetworkImage(
              imageUrl: address,
              httpHeaders: gymFeedMediaHeaders(address),
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => const SizedBox.shrink(),
            )
          else if (!isVideo)
            const Icon(Icons.notes_rounded, color: kCreateHint, size: 20),
          if (isVideo)
            const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 24),
        ]),
      ),
    );
  }
}
