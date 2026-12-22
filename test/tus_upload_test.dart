import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/tus_upload.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A small upload server that can lose the connection on chosen requests.
class FakeServer {
  FakeServer({this.onPatch});
  final http.Response? Function(int call, FakeServer server, Uint8List body)?
      onPatch;
  final received = BytesBuilder();
  final log = <String>[];
  int patches = 0;

  late final client = MockClient((request) async {
    log.add(request.method);
    expect(request.headers['AuthorizationSignature'], 'sig');
    switch (request.method) {
      case 'POST':
        expect(request.headers['Upload-Length'], '10');
        return http.Response('', 201, headers: {'location': '/tusupload/abc'});
      case 'HEAD':
        return http.Response('', 200,
            headers: {'upload-offset': '${received.length}'});
      default:
        expect(request.url.toString(), 'https://video.test/tusupload/abc');
        patches++;
        final special = onPatch?.call(patches, this, request.bodyBytes);
        if (special != null) return special;
        if (request.headers['Upload-Offset'] != '${received.length}') {
          return http.Response('', 409);
        }
        received.add(request.bodyBytes);
        return http.Response('', 204,
            headers: {'upload-offset': '${received.length}'});
    }
  });
}

void main() {
  final file = Uint8List.fromList(List.generate(10, (i) => i));
  late List<Duration> waits;
  late List<double> progress;

  Future<void> send(http.Client client) => TusUpload(
        client: client,
        chunkSize: 4,
        wait: (delay) async => waits.add(delay),
      ).send(
        endpoint: Uri.parse('https://video.test/tusupload'),
        bytes: file,
        headers: {'AuthorizationSignature': 'sig'},
        metadata: {'title': 'Čučanj'},
        onProgress: (value) async => progress.add(value),
      );

  setUp(() {
    waits = [];
    progress = [];
  });

  test('sends the whole file in parts', () async {
    final server = FakeServer();
    await send(server.client);
    expect(server.received.toBytes(), file);
    expect(progress, [0.4, 0.8, 1.0]);
    expect(waits, isEmpty);
  });

  test('continues after the connection is lost before a part arrives',
      () async {
    final server = FakeServer(
        onPatch: (call, _, __) =>
            call == 2 ? throw http.ClientException('lost') : null);
    await send(server.client);
    expect(server.received.toBytes(), file);
    expect(server.log.where((m) => m == 'POST'), hasLength(1));
    expect(server.log, contains('HEAD'));
  });

  test('does not send a part twice when only the answer was lost', () async {
    final server = FakeServer(onPatch: (call, server, body) {
      if (call != 1) return null;
      server.received.add(body);
      throw http.ClientException('answer lost');
    });
    await send(server.client);
    expect(server.received.toBytes(), file);
  });

  test('waits longer each time and stops after six tries', () async {
    final server = FakeServer(onPatch: (_, __, ___) => http.Response('', 503));
    await expectLater(send(server.client), throwsA(isA<TusUploadException>()));
    expect(server.patches, 6);
    expect(waits.map((d) => d.inSeconds), [1, 2, 4, 8, 16]);
  });

  test('an expired or refused ticket stops at once', () async {
    final server = FakeServer(onPatch: (_, __, ___) => http.Response('', 401));
    await expectLater(send(server.client), throwsA(isA<TusUploadException>()));
    expect(server.patches, 1);
    expect(waits, isEmpty);
  });

  test('a permission that runs out is renewed and the upload continues',
      () async {
    var renewals = 0;
    final server = FakeServer(
        onPatch: (call, _, __) => call == 2 ? http.Response('', 401) : null);
    await TusUpload(client: server.client, chunkSize: 4).send(
      endpoint: Uri.parse('https://video.test/tusupload'),
      bytes: file,
      headers: {'AuthorizationSignature': 'sig'},
      renewHeaders: () async {
        renewals++;
        return {'AuthorizationSignature': 'sig'};
      },
    );
    expect(renewals, 1);
    expect(server.received.toBytes(), file);
  });

  test('a renewed permission that is refused again stops', () async {
    var renewals = 0;
    final server = FakeServer(onPatch: (_, __, ___) => http.Response('', 401));
    await expectLater(
        TusUpload(client: server.client, chunkSize: 4).send(
          endpoint: Uri.parse('https://video.test/tusupload'),
          bytes: file,
          headers: {'AuthorizationSignature': 'sig'},
          renewHeaders: () async {
            renewals++;
            return {'AuthorizationSignature': 'sig'};
          },
        ),
        throwsA(isA<TusUploadException>()));
    expect(renewals, 1);
    expect(server.patches, 2);
  });

  test('starting is retried, and the title is sent as UTF-8', () async {
    var calls = 0;
    final server = FakeServer();
    await send(MockClient((request) async {
      if (request.method == 'POST' && ++calls < 3) {
        throw http.ClientException('offline');
      }
      if (request.method == 'POST') {
        expect(request.headers['Upload-Metadata'],
            'title ${base64.encode(utf8.encode('Čučanj'))}');
      }
      final copy = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..bodyBytes = request.bodyBytes;
      return http.Response.fromStream(await server.client.send(copy));
    }));
    expect(server.received.toBytes(), file);
    expect(waits, hasLength(2));
  });
}
