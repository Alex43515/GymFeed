import 'dart:async';

import 'package:flutter/material.dart';

import '/backend/supabase/repositories/tag_repository.dart';
import '/components/stickers/sticker_layer.dart' show stickerText;
import '/custom_code/widgets/create_ui.dart';

/// The @name in which the cursor is, as (start, letters so far).
(int, String)? mentionAtCursor(TextEditingValue value) {
  final cursor = value.selection;
  if (!cursor.isValid || !cursor.isCollapsed) return null;
  final match = RegExp(r'(?<![\p{L}\p{N}_@.])@([A-Za-z0-9_]{0,30})$',
          unicode: true)
      .firstMatch(value.text.substring(0, cursor.baseOffset));
  return match == null ? null : (match.start, match[1]!);
}

/// People to choose from while an @name is being written in [controller].
class MentionSuggestions extends StatefulWidget {
  const MentionSuggestions({super.key, required this.controller});

  final TextEditingController controller;

  @override
  State<MentionSuggestions> createState() => _MentionSuggestionsState();
}

class _MentionSuggestionsState extends State<MentionSuggestions> {
  Timer? _pause;
  String? _query;
  List<Person> _found = const [];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant MentionSuggestions old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_changed);
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    _pause?.cancel();
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final query = mentionAtCursor(widget.controller.value)?.$2;
    if (query == _query) return;
    _query = query;
    _pause?.cancel();
    if (query == null) {
      if (_found.isNotEmpty) setState(() => _found = const []);
      return;
    }
    _pause = Timer(const Duration(milliseconds: 250), () => _search(query));
  }

  Future<void> _search(String query) async {
    try {
      final found = await TagRepository.instance.people(query);
      if (mounted && query == _query) {
        setState(() => _found = found.take(4).toList());
      }
    } catch (error) {
      // The name can still be written by hand.
      debugPrint('Names failed: $error');
      if (mounted && query == _query) setState(() => _found = const []);
    }
  }

  void _choose(Person person) {
    final value = widget.controller.value;
    final at = mentionAtCursor(value);
    if (at == null) return;
    final before = '${value.text.substring(0, at.$1)}@${person.username} ';
    final after = value.text.substring(value.selection.baseOffset);
    widget.controller.value = TextEditingValue(
      text: before + after.replaceFirst(RegExp(r'^ '), ''),
      selection: TextSelection.collapsed(offset: before.length),
    );
  }

  @override
  Widget build(BuildContext context) => _found.isEmpty
      ? const SizedBox.shrink()
      : Container(
          key: const Key('mention-suggestions'),
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: kCreateSurface,
            borderRadius: BorderRadius.circular(kCreateRadius),
            border: Border.all(color: kCreateStroke),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final person in _found)
                PersonRow(person: person, onTap: () => _choose(person)),
            ],
          ),
        );
}

/// One person in a list to choose from.
class PersonRow extends StatelessWidget {
  const PersonRow({super.key, required this.person, this.onTap, this.trailing});

  final Person person;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => InkWell(
        key: ValueKey('person-${person.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(kCreateRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: kCreateSurfaceAlt,
                foregroundImage:
                    person.photo.isEmpty ? null : NetworkImage(person.photo),
                child: const Icon(Icons.person_rounded,
                    color: kCreateHint, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(person.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: stickerText(context, 14.5,
                            weight: FontWeight.w500)),
                    if (person.name.isNotEmpty)
                      Text(person.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: stickerText(context, 12.5, muted: true)),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      );
}
