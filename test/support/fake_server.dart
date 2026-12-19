import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A fake server: each handler gets the request and returns
/// (status, body). Every call is recorded.
class FakeServer implements HttpClientAdapter {
  FakeServer(this.handler);
  final (int, Object?) Function(RequestOptions o) handler;
  final calls = <RequestOptions>[];

  /// How long each answer takes.
  Duration delay = const Duration(milliseconds: 5);

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(o);
    // Read the body as a real connection does, so a multipart file is
    // closed (on Windows an open file can't be deleted).
    if (requestStream != null) await requestStream.drain<void>();
    await Future<void>.delayed(delay);
    final (status, body) = handler(o);
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        'x-request-id': ['req-${calls.length}'],
      },
    );
  }

  int count(String path) => calls.where((c) => c.path == path).length;

  @override
  void close({bool force = false}) {}
}
