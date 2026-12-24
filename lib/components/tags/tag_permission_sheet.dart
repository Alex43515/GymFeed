import 'package:flutter/material.dart';

import '/backend/supabase/repositories/tag_repository.dart';
import '/components/stickers/sticker_layer.dart';
import '/custom_code/widgets/create_ui.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';

Future<void> showTagPermission(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const StickerSheet(
          title: 'Who can tag me', child: _TagPermissionChoice()),
    );

class _TagPermissionChoice extends StatefulWidget {
  const _TagPermissionChoice();

  @override
  State<_TagPermissionChoice> createState() => _TagPermissionChoiceState();
}

class _TagPermissionChoiceState extends State<_TagPermissionChoice> {
  static const _names = {
    TagPermission.everyone: 'Everyone',
    TagPermission.following: 'People I follow',
    TagPermission.nobody: 'Nobody',
  };
  TagPermission? _chosen;
  bool _saving = false;
  String? _problem;

  TagServer get _server => TagRepository.instance.server;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final now = await _server.permission();
      if (mounted) setState(() => _chosen = now);
    } catch (error) {
      debugPrint('Tag permission failed: $error');
      if (mounted) {
        setState(() => _problem = 'This could not be loaded. Try again.');
      }
    }
  }

  Future<void> _choose(TagPermission value) async {
    if (_saving || value == _chosen) return;
    final before = _chosen;
    setState(() {
      _chosen = value;
      _saving = true;
      _problem = null;
    });
    try {
      await _server.setPermission(value);
    } catch (error) {
      debugPrint('Tag permission was not saved: $error');
      if (mounted) {
        setState(() {
          _chosen = before;
          _problem = 'This was not saved. Try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final green = FlutterFlowTheme.of(context).primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_chosen != null)
          createCard(
            context,
            child: Column(
              children: [
                for (final MapEntry(:key, :value) in _names.entries) ...[
                  if (key != TagPermission.everyone) createInnerDivider(),
                  InkWell(
                    key: ValueKey('tag-permission-${key.name}'),
                    onTap: () => _choose(key),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(context.uiText(value),
                                style: stickerText(context, 14.5)),
                          ),
                          Icon(
                            key == _chosen
                                ? Icons.check_circle_rounded
                                : Icons.circle_outlined,
                            color: key == _chosen ? green : kCreateHint,
                            size: 22,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          )
        else if (_problem == null)
          SizedBox(
            height: 150,
            child: Center(child: CircularProgressIndicator(color: green)),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            context.uiText(_problem ??
                'People you blocked can never tag you. You can take your name off any post.'),
            textAlign: TextAlign.center,
            style: stickerText(context, 13, muted: true),
          ),
        ),
      ],
    );
  }
}
