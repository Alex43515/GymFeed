import 'dart:async';

import 'package:flutter/material.dart';

import '/backend/supabase/repositories/tag_repository.dart';
import '/components/stickers/sticker_layer.dart';
import '/custom_code/widgets/create_ui.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'mention_suggestions.dart';

/// Asks for one person who may be tagged.
Future<Person?> choosePerson(BuildContext context) =>
    showModalBottomSheet<Person>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          const StickerSheet(title: 'Tag people', child: _PersonSearch()),
    );

class _PersonSearch extends StatefulWidget {
  const _PersonSearch();

  @override
  State<_PersonSearch> createState() => _PersonSearchState();
}

class _PersonSearchState extends State<_PersonSearch> {
  final _name = TextEditingController();
  Timer? _pause;
  List<Person>? _found;
  bool _failed = false;

  /// So that a late answer to an old question is ignored.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _pause?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final asked = ++_asked;
    if (_failed) setState(() => _failed = false);
    try {
      final found =
          await TagRepository.instance.people(_name.text, toTag: true);
      if (mounted && asked == _asked) setState(() => _found = found);
    } catch (error) {
      debugPrint('People failed: $error');
      if (mounted && asked == _asked) {
        setState(() {
          _found = null;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Column(
      children: [
        TextField(
          key: const Key('tag-users-search'),
          controller: _name,
          autofocus: true,
          autocorrect: false,
          cursorColor: FlutterFlowTheme.of(context).primary,
          style: stickerText(context, 14.5),
          onChanged: (_) {
            _pause?.cancel();
            _pause = Timer(const Duration(milliseconds: 300), _search);
          },
          decoration: createInputDecoration(
            context,
            hintText: context.uiText('Search by name or username'),
            prefixIcon:
                const Icon(Icons.search_rounded, color: kCreateHint, size: 20),
          ),
        ),
        const SizedBox(height: 12),
        // As tall as a few people, so that the sheet does not jump.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 220),
          child: found != null && found.isNotEmpty
              ? Column(
                  children: [
                    for (final person in found)
                      PersonRow(
                        person: person,
                        onTap: () => Navigator.of(context).pop(person),
                      ),
                  ],
                )
              : SizedBox(
                  height: 220,
                  child: Center(
                    child: found == null && !_failed
                        ? CircularProgressIndicator(
                            color: FlutterFlowTheme.of(context).primary,
                            strokeWidth: 2.5,
                          )
                        : Text(
                            context.uiText(_failed
                                ? 'This could not be loaded. Try again.'
                                : 'Nobody found.'),
                            style: stickerText(context, 14, muted: true),
                          ),
                  ),
                ),
        ),
      ],
    );
  }
}
