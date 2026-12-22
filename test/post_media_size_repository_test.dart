import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/supabase/repositories/post_media_size_repository.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(MediaAspectRatioCache.clear);

  test('stored sizes are ready before the posts are shown', () async {
    List<String>? asked;
    final repository = PostMediaSizeRepository(load: (ids) async {
      asked = ids;
      return [
        {'post_id': 'a', 'width': 1080, 'height': 1920},
        {'post_id': 'b', 'width': 0, 'height': 10},
        {'post_id': 'other', 'width': 10, 'height': 10},
      ];
    });
    await repository
        .prepare({'a': 'https://v/a.mp4', 'b': 'https://p/b.jpg', 'text': ''});
    expect(asked, ['a', 'b']);
    expect(MediaAspectRatioCache.read('https://v/a.mp4'), closeTo(.5625, 1e-6));
    expect(MediaAspectRatioCache.read('https://p/b.jpg'), isNull);
  });

  test('known shapes are not requested again', () async {
    var calls = 0;
    MediaAspectRatioCache.write('https://p/a.jpg', 1);
    await PostMediaSizeRepository(load: (_) async {
      calls++;
      return [];
    }).prepare({'a': 'https://p/a.jpg'});
    expect(calls, 0);
  });

  test('a missing server function is asked for once and never throws',
      () async {
    var calls = 0;
    final repository = PostMediaSizeRepository(load: (_) async {
      calls++;
      throw const PostgrestException(message: 'missing', code: 'PGRST202');
    });
    await repository.prepare({'a': 'https://p/a.jpg'});
    await repository.prepare({'b': 'https://p/b.jpg'});
    expect(calls, 1);
  });

  test('a slow or offline server does not hold back the feed', () async {
    final slow = Completer<List<dynamic>>();
    final watch = Stopwatch()..start();
    await PostMediaSizeRepository(load: (_) => slow.future)
        .prepare({'a': 'https://p/a.jpg'});
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    await PostMediaSizeRepository(
            load: (_) async => throw StateError('offline'))
        .prepare({'a': 'https://p/a.jpg'});
  });
}
