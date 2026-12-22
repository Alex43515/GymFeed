import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/components/home_post_engagement/home_post_engagement_widget.dart';
import 'package:gym_feed/components/post_caption/post_caption.dart';
import 'package:gym_feed/components/post_card/post_card_header.dart';
import 'package:gym_feed/flutter_flow/custom_icons.dart';

HomePostEngagementData _data(int likes, bool liked) => HomePostEngagementData(
      postId: 'p',
      likeCount: likes,
      commentCount: 2,
      likedByCurrentUser: liked,
    );

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('the buttons start and end on the line of the photo',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(HomePostEngagementWidget(
      data: _data(4, false),
      trailing: const SizedBox(width: 40, height: 44),
    )));

    expect(tester.getTopLeft(find.byIcon(FFIcons.kmuscles)).dx, kPostGutter);
    expect(
      tester.getCenter(find.byIcon(FFIcons.kmuscles)).dy,
      tester.getCenter(find.byIcon(Icons.send_outlined)).dy,
    );

    await tester
        .pumpWidget(_app(HomePostEngagementWidget(data: _data(4, false))));
    expect(tester.getTopRight(find.byIcon(Icons.send_outlined)).dx,
        390 - kPostGutter);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a like from the photo shows in the row', (tester) async {
    await tester
        .pumpWidget(_app(HomePostEngagementWidget(data: _data(4, false))));
    expect(find.byIcon(FFIcons.kmuscles), findsOneWidget);
    await tester
        .pumpWidget(_app(HomePostEngagementWidget(data: _data(5, true))));
    await tester.pumpAndSettle();
    expect(find.byIcon(FFIcons.k02012), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets("a post's own page shows the whole caption", (tester) async {
    final caption = List.filled(60, 'training').join(' ');
    await tester.pumpWidget(_app(PostCaption(
        caption: caption, style: const TextStyle(), maxLines: null)));
    expect(find.byType(TextButton), findsNothing);
    await tester.pumpWidget(
        _app(PostCaption(caption: caption, style: const TextStyle())));
    expect(find.byType(TextButton), findsOneWidget);
  });
}
