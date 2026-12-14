import 'dart:async';
import 'dart:convert';
import 'dart:io';

abstract interface class NoriWsSubscription {
  void close();
}

bool get isFlutterTestEnv => Platform.environment.containsKey('FLUTTER_TEST');
bool get isAndroidPlatform => Platform.isAndroid;

bool openExternalUrl(String url) => false;

String resolveWebAwareBaseUrl(String configured) =>
    configured.replaceAll(RegExp(r'/+$'), '');

Future<({int statusCode, String body})> transportHttpRequest({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  required Duration timeout,
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.openUrl(method, uri).timeout(timeout);
    headers.forEach((key, value) {
      req.headers.set(key, value);
    });
    if (body != null) {
      final encoded = utf8.encode(body);
      req.contentLength = encoded.length;
      req.add(encoded);
    }
    final resp = await req.close().timeout(timeout);
    final rawText = await resp.transform(utf8.decoder).join().timeout(timeout);
    return (statusCode: resp.statusCode, body: rawText);
  } finally {
    client.close(force: true);
  }
}

class _IoWsSub implements NoriWsSubscription {
  _IoWsSub(this._ws, this._sub);
  final WebSocket _ws;
  final StreamSubscription<dynamic> _sub;

  @override
  void close() {
    unawaited(_sub.cancel());
    unawaited(_ws.close());
  }
}

Future<NoriWsSubscription> transportConnectWs(
  String wsUrl, {
  required Duration timeout,
  required void Function(String message) onMessage,
  required void Function() onDisconnected,
}) async {
  final socket = await WebSocket.connect(wsUrl).timeout(timeout);
  var closedNotified = false;
  void notifyOnce() {
    if (!closedNotified) {
      closedNotified = true;
      onDisconnected();
    }
  }

  final sub = socket.listen(
    (raw) => onMessage(raw.toString()),
    onDone: notifyOnce,
    onError: (_) {
      unawaited(socket.close());
      notifyOnce();
    },
  );
  return _IoWsSub(socket, sub);
}
