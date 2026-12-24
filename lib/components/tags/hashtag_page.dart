import 'package:flutter/material.dart';

import '/backend/backend.dart';
import '/backend/supabase/repositories/tag_repository.dart';
import '/components/post_card/post_grid_tile.dart';
import '/components/stickers/sticker_layer.dart' show stickerText;
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/pages/posts/post_details/post_details_widget.dart';

/// Opens the posts with a #word. Tests replace it.
Future<void> Function(BuildContext context, String tag) openHashtag =
    (context, tag) => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => HashtagPage(tag: tag)),
        );

/// The newest posts whose caption has this #word.
class HashtagPage extends StatefulWidget {
  const HashtagPage({super.key, required this.tag});

  final String tag;

  @override
  State<HashtagPage> createState() => _HashtagPageState();
}

class _HashtagPageState extends State<HashtagPage> {
  static const _page = 30;
  final _scroll = ScrollController();
  final _posts = <PostsRecord>[];
  DateTime? _last;
  bool _loading = false, _failed = false, _more = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 500 && !_failed) _load();
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final rows = await TagRepository.instance.server
          .withHashtag(widget.tag, _last)
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      setState(() {
        for (final row in rows.whereType<Map<String, dynamic>>()) {
          _posts.add(PostsRecord.fromSupabase(row));
          _last = DateTime.tryParse('${row['created_at']}') ?? _last;
        }
        _more = rows.length >= _page;
      });
    } catch (error) {
      debugPrint('Hashtag failed: $error');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0A),
        foregroundColor: theme.tertiary,
        centerTitle: true,
        title: Text('#${widget.tag}',
            style: stickerText(context, 17, weight: FontWeight.w600)),
      ),
      body: SafeArea(
        child: _posts.isEmpty
            ? Center(
                child: _loading
                    ? CircularProgressIndicator(color: theme.primary)
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            context.uiText(_failed
                                ? 'This could not be loaded. Try again.'
                                : 'No posts yet'),
                            style: stickerText(context, 14, muted: true),
                          ),
                          if (_failed)
                            TextButton(
                              onPressed: _load,
                              style: TextButton.styleFrom(
                                  foregroundColor: theme.primary),
                              child: Text(context.uiText('Try again')),
                            ),
                        ],
                      ),
              )
            : GridView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(10),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                  childAspectRatio: 3 / 4,
                ),
                itemCount: _posts.length,
                itemBuilder: (context, index) => PostGridTile(
                  post: _posts[index],
                  onTap: () => context.pushNamed(
                    PostDetailsWidget.routeName,
                    queryParameters: {
                      'post': serializeParam(_posts[index].reference,
                          ParamType.DocumentReference),
                    }.withoutNulls,
                  ),
                ),
              ),
      ),
    );
  }
}
