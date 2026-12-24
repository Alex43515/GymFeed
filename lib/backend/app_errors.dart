import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:package_info_plus/package_info_plus.dart';

import '/backend/supabase/supabase.dart';

/// Tells our own database that something in the app went wrong, so that we
/// learn of it without a message from a person. It never says whose phone it
/// was, and leaves out names, links and everything a person wrote.
class AppErrors {
  AppErrors({required this.send, this.screen = _none, this.version = ''});

  static const _perStart = 10;
  static String _none() => '';

  final Future<void> Function(Map<String, String> row) send;
  final String Function() screen;
  String version;
  final _told = <String>{};

  static void start({required String Function() screen}) {
    if (!kReleaseMode) return;
    final errors = AppErrors(
      screen: screen,
      send: (row) async {
        if (supabase.auth.currentUser == null) return;
        await supabase.rpc('report_app_error', params: row);
      },
    )..listen();
    unawaited(PackageInfo.fromPlatform().then(
      (app) => errors.version = '${app.version}+${app.buildNumber}',
      onError: (_) => '',
    ));
  }

  /// What happened with errors before stays as it was.
  void listen() {
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      before?.call(details);
      if (!details.silent) report(details.exception, details.stack);
    };
    final dispatcher = PlatformDispatcher.instance;
    final other = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      report(error, stack);
      return other?.call(error, stack) ?? false;
    };
  }

  void report(Object error, StackTrace? stack) {
    try {
      final row = describe(error, stack);
      if (row == null || _told.length >= _perStart) return;
      if (!_told.add(row['p_fingerprint']!)) return;
      unawaited(
        send(row).timeout(const Duration(seconds: 10)).catchError((_) {}),
      );
    } catch (_) {
      // Telling about an error must never make another one.
    }
  }

  @visibleForTesting
  Map<String, String>? describe(Object error, StackTrace? stack) {
    final kind = error.runtimeType.toString();
    final said = '$error';
    if (_isConnection(kind, said)) return null;
    final lines = [
      for (final line in '${stack ?? ''}'.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ].take(25).toList();
    final message = clean('$kind: $said');
    // Release builds have only addresses, which change with every build.
    final seed = lines.isEmpty
        ? message
        : '$kind ${lines.take(6).map((line) => line.replaceAll(_address, '')).join()}';
    return {
      'p_fingerprint': _hash(seed),
      'p_version': version,
      'p_platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'p_message': _cut(message, 600),
      'p_stack': _cut(clean(lines.join('\n')), 4000),
      'p_screen': _cut(screen().split('?').first, 120),
    };
  }

  static final _address = RegExp(r'\babs [0-9a-f]+|\bpid: \d+|\b0x[0-9a-f]+');

  /// A bad connection is not a mistake in the app.
  static bool _isConnection(String kind, String said) => RegExp(
        r'SocketException|HttpException|ClientException|TimeoutException|'
        r'HandshakeException|AuthRetryableFetch|Failed host lookup|'
        r'Connection (closed|reset|refused)|NetworkImageLoadException',
      ).hasMatch('$kind $said');

  @visibleForTesting
  static String clean(String text) => text
      .replaceAll(RegExp(r'https?://\S+'), '<link>')
      .replaceAll(RegExp(r'[^\s@]+@[^\s@]+\.[^\s@]+'), '<mail>')
      .replaceAll(
          RegExp(r'[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}'),
          '<id>')
      .replaceAll(RegExp(r'eyJ[\w.-]{20,}'), '<key>')
      .replaceAll(RegExp(r'''"[^"\n]*"|(?<!\w)'[^'\n]*'(?!\w)'''), '<text>')
      .replaceAll(RegExp(r'\+?\d[\d ]{7,}\d'), '<number>');

  static String _cut(String text, int most) =>
      text.length <= most ? text : text.substring(0, most);

  /// Two short sums, the same on every phone.
  static String _hash(String text) {
    var a = 5381, b = 52711;
    for (final unit in text.codeUnits) {
      a = (a * 33 + unit) & 0x7fffffff;
      b = (b * 31 + unit) & 0x7fffffff;
    }
    return a.toRadixString(16).padLeft(8, '0') +
        b.toRadixString(16).padLeft(8, '0');
  }
}
