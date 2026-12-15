import 'dart:async';

abstract interface class NoriWsSubscription {
  void close();
}

bool get isFlutterTestEnv => false;
bool get isAndroidPlatform => false;

Map<String, String>? get mapTileHttpHeaders => null;

bool openExternalUrl(String url) => false;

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
