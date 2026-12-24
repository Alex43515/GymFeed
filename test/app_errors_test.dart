import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/app_errors.dart';

class _Closed implements Exception {
  @override
  String toString() => 'HttpException: Connection closed';
}

void main() {
  late List<Map<String, String>> sent;
  AppErrors errors() => AppErrors(
        version: '3.0.35+272',
        screen: () => '/post?id=secret',
        send: (row) async => sent.add(row),
      );
  setUp(() => sent = []);

  test('says what happened, without what belongs to a person', () {
    errors().report(
      StateError('User ana@mail.com wrote "my secret" on https://x.y/z?token=1 '
          'for 0d9f1c1e-1111-4222-8333-444455556666, call +381 64 123 4567'),
      StackTrace.fromString('#0  main (package:gym_feed/a.dart:1:2)'),
    );
    final row = sent.single;
    expect(row['p_message'], contains('Bad state'));
    for (final secret in ['ana@', 'my secret', 'token', '0d9f1c1e', '4567']) {
      expect(row.toString(), isNot(contains(secret)));
    }
    expect(row['p_screen'], '/post');
    expect(row['p_version'], '3.0.35+272');
    expect(row['p_stack'], contains('a.dart'));
  });

  test('one kind is told once, and never more than ten', () {
    final one = errors();
    for (var i = 0; i < 3; i++) {
      one.report(StateError('same'), StackTrace.fromString('#0 a'));
    }
    expect(sent, hasLength(1));
    for (var i = 0; i < 30; i++) {
      one.report(StateError('x'), StackTrace.fromString('#0 place$i'));
    }
    expect(sent, hasLength(10));
  });

  test('a bad connection is not an error of the app', () {
    final one = errors();
    one.report(TimeoutException('slow'), StackTrace.current);
    one.report(_Closed(), StackTrace.current);
    expect(sent, isEmpty);
  });

  test('a failure while telling stays quiet', () async {
    AppErrors(send: (_) async => throw StateError('no server'))
        .report(StateError('x'), null);
    await Future<void>.delayed(Duration.zero);
  });
}
