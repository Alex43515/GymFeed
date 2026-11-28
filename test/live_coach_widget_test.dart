import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/workout/live_coach/live_coach_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  final channels = <String>[];
  const codec = StandardMethodCodec();

  Future<void> emit(String channel, Map<String, dynamic> data) async {
    await messenger.handlePlatformMessage(
        channel, codec.encodeSuccessEnvelope(data), (_) {});
  }

  setUp(() {
    calls.clear();
    channels.clear();
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      final args = call.arguments;
      if (call.method == 'create') {
        final id = (args as Map)['id'];
        final native = 'gymfeed/live_coach/$id';
        final events = '$native/events';
        channels.addAll([native, events]);
        messenger.setMockMethodCallHandler(MethodChannel(events),
            (eventCall) async {
          if (eventCall.method == 'listen') {
            unawaited(emit(events, {
              'voice': {
                'state': 'ready',
                'message': 'Offline voice ready (en-GB)',
                'muted': false
              }
            }));
          }
          return null;
        });
        messenger.setMockMethodCallHandler(MethodChannel(native),
            (nativeCall) async {
          calls.add(nativeCall.method);
          if (nativeCall.method == 'start')
            unawaited(emit(events, {'ready': true}));
          if (nativeCall.method == 'testVoice') {
            unawaited(emit(events, {
              'voice': {
                'state': 'speaking',
                'message': 'Speaking',
                'muted': false
              }
            }));
            return true;
          }
          return null;
        });
        return id;
      }
      if (call.method == 'resize')
        return {'width': (args as Map)['width'], 'height': args['height']};
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    for (final channel in channels) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), null);
    }
  });

  testWidgets(
      'voice readiness and test button work without a paid AI check; pause stops native session',
      (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: const LiveCoachWidget(exercise: 'Squat')));
    expect(calls, isEmpty); // No camera/voice before session consent.
    await tester
        .ensureVisible(find.text('Allow camera + AI sharing and start'));
    await tester.pump();
    await tester.tap(find.text('Allow camera + AI sharing and start'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Offline voice ready (en-GB)'), findsOneWidget);
    expect(find.textContaining('0 AI requests'), findsOneWidget);
    await tester.tap(find.text('Test voice'));
    await tester.pump();
    expect(calls, contains('testVoice'));
    expect(find.text('Speaking'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(calls, contains('pause'));
    expect(find.text('Resume'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
