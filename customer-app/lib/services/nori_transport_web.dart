import 'dart:async';
import 'dart:js_interop';

abstract interface class NoriWsSubscription {
  void close();
}

@JS('window.open')
external JSObject? _jsWindowOpen(String url, String target);

bool get isFlutterTestEnv => false;
bool get isAndroidPlatform => false;

Map<String, String>? get mapTileHttpHeaders => null;

bool openExternalUrl(String url) {
  try {
    _jsWindowOpen(url, '_blank');
    return true;
  } catch (_) {
    return false;
  }
}

String resolveWebAwareBaseUrl(String configured) {
  final clean = configured.replaceAll(RegExp(r'/+$'), '');
  final host = Uri.base.host;
  if (host.isNotEmpty &&
      host != 'localhost' &&
      host != '127.0.0.1' &&
      (clean.contains('://localhost:') || clean.contains('://127.0.0.1:'))) {
    return clean
        .replaceFirst('://localhost:', '://$host:')
        .replaceFirst('://127.0.0.1:', '://$host:');
  }
  return clean;
}

@JS('XMLHttpRequest')
extension type _JSXMLHttpRequest._(JSObject _) implements JSObject {
  external factory _JSXMLHttpRequest();
  external void open(String method, String url, bool async);
  external void setRequestHeader(String name, String value);
  external void send([JSAny? body]);
  external int get status;
  external String get responseText;
  external set timeout(int ms);
  external set onload(JSFunction? fn);
  external set onerror(JSFunction? fn);
  external set ontimeout(JSFunction? fn);
}

@JS('WebSocket')
extension type _JSWebSocket._(JSObject _) implements JSObject {
  external factory _JSWebSocket(String url);
  external void close();
  external set onopen(JSFunction? fn);
  external set onmessage(JSFunction? fn);
  external set onclose(JSFunction? fn);
  external set onerror(JSFunction? fn);
}

extension type _JSMessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

Future<({int statusCode, String body})> transportHttpRequest({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  required Duration timeout,
}) {
  final completer = Completer<({int statusCode, String body})>();
  final xhr = _JSXMLHttpRequest();
  xhr.open(method, uri.toString(), true);
  xhr.timeout = timeout.inMilliseconds;
  headers.forEach((key, value) {
    xhr.setRequestHeader(key, value);
  });

  xhr.onload = ((JSObject _) {
    if (!completer.isCompleted) {
      completer.complete((statusCode: xhr.status, body: xhr.responseText));
    }
  }).toJS;

  xhr.onerror = ((JSObject _) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('XHR network error'));
    }
  }).toJS;

  xhr.ontimeout = ((JSObject _) {
    if (!completer.isCompleted) {
      completer.completeError(TimeoutException('XHR timeout', timeout));
    }
  }).toJS;

  if (body != null) {
    xhr.send(body.toJS);
  } else {
    xhr.send();
  }
  return completer.future;
}

class _WebWsSub implements NoriWsSubscription {
  _WebWsSub(this._ws);
  final _JSWebSocket _ws;

  @override
  void close() {
    try {
      _ws.onopen = null;
      _ws.onmessage = null;
      _ws.onclose = null;
      _ws.onerror = null;
      _ws.close();
    } catch (_) {}
  }
}

Future<NoriWsSubscription> transportConnectWs(
  String wsUrl, {
  required Duration timeout,
  required void Function(String message) onMessage,
  required void Function() onDisconnected,
}) {
  final completer = Completer<NoriWsSubscription>();
  late final _JSWebSocket ws;
  try {
    ws = _JSWebSocket(wsUrl);
  } catch (e) {
    return Future<NoriWsSubscription>.error(e);
  }
  final sub = _WebWsSub(ws);
  var closedNotified = false;
  void notifyOnce() {
    if (!closedNotified) {
      closedNotified = true;
      onDisconnected();
    }
  }

  final timer = Timer(timeout, () {
    if (!completer.isCompleted) {
      sub.close();
      completer.completeError(TimeoutException('WS connect timeout', timeout));
    }
  });

  ws.onopen = ((JSObject _) {
    timer.cancel();
    if (!completer.isCompleted) {
      completer.complete(sub);
    }
  }).toJS;

  ws.onmessage = ((_JSMessageEvent ev) {
    final raw = ev.data;
    if (raw != null && raw.isA<JSString>()) {
      onMessage((raw as JSString).toDart);
    }
  }).toJS;

  ws.onerror = ((JSObject _) {
    timer.cancel();
    if (!completer.isCompleted) {
      completer.completeError(StateError('WS error'));
    } else {
      notifyOnce();
    }
  }).toJS;

  ws.onclose = ((JSObject _) {
    timer.cancel();
    if (!completer.isCompleted) {
      completer.completeError(StateError('WS closed'));
    } else {
      notifyOnce();
    }
  }).toJS;

  return completer.future;
}
