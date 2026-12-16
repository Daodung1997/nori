import 'dart:async';

abstract interface class NoriWsSubscription {
  void close();
}

bool get isFlutterTestEnv => false;
bool get isAndroidPlatform => false;

Map<String, String>? get mapTileHttpHeaders => null;

bool openExternalUrl(String url) => false;

final Map<String, String> _stubKvStore = <String, String>{};

String? readLocalKV(String key) => _stubKvStore[key];

void writeLocalKV(String key, String? value) {
  if (value == null) {
    _stubKvStore.remove(key);
  } else {
    _stubKvStore[key] = value;
  }
}

void playAlertSound({bool isChat = false}) {}

Future<({double lat, double lng})?> requestBrowserGps() async => null;

String resolveWebAwareBaseUrl(String configured) =>
    configured.replaceAll(RegExp(r'/+$'), '');

Future<({int statusCode, String body})> transportHttpRequest({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  required Duration timeout,
}) =>
    Future.error(UnsupportedError('No transport available'));

Future<NoriWsSubscription> transportConnectWs(
  String wsUrl, {
  required Duration timeout,
  required void Function(String message) onMessage,
  required void Function() onDisconnected,
}) =>
    Future.error(UnsupportedError('No WS transport available'));
