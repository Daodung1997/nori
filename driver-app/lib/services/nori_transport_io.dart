import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'nori_local_kv_cipher.dart';

const String _kNoriUserAgent =
    'NoriMobility/1.0.1 (vn.nori.partner.driver; +https://nori-web-admin.vercel.app; support@nori-car.vn)';

const MethodChannel _kLauncherChannel = MethodChannel('vn.nori.app/launcher');

abstract interface class NoriWsSubscription {
  void close();
}

bool get isFlutterTestEnv => Platform.environment.containsKey('FLUTTER_TEST');
bool get isAndroidPlatform => Platform.isAndroid;

Map<String, String>? get mapTileHttpHeaders => const {
      'User-Agent': _kNoriUserAgent,
      'Referer': 'https://nori-web-admin.vercel.app/',
      'Accept': 'image/png,image/jpeg,image/*;q=0.9',
    };

final List<String> testDialedPhones = <String>[];
final List<({String text, String lang, double rate})> testSpokenPhrases =
    <({String text, String lang, double rate})>[];

String sanitizeTextForTts(String rawText) {
  return rawText
      .replaceAll(RegExp(r'https?://\S+', caseSensitive: false), '')
      .replaceAll(RegExp(r'^\[(?:VI|JA|EN)\]\s*', caseSensitive: false), '')
      .replaceAll(
        RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true),
        '',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

Completer<bool>? _activeIoTtsCompleter;
Timer? _activeIoTtsTimer;

void stopTtsPhrase() {
  _activeIoTtsTimer?.cancel();
  _activeIoTtsTimer = null;
  final c = _activeIoTtsCompleter;
  _activeIoTtsCompleter = null;
  if (c != null && !c.isCompleted) {
    c.complete(false);
  }
  if (!isFlutterTestEnv && (Platform.isAndroid || Platform.isIOS)) {
    unawaited(
      _kLauncherChannel
          .invokeMethod<bool>('stopTts')
          .catchError((_) => false),
    );
  }
}

Future<bool> speakTtsPhrase({
  required String text,
  required String langCode,
  double rate = 1.0,
}) async {
  final clean = sanitizeTextForTts(text);
  if (clean.isEmpty) return false;
  final normLang = langCode.trim().toLowerCase().startsWith('ja')
      ? 'ja'
      : (langCode.trim().toLowerCase().startsWith('en') ? 'en' : 'vi');
  final safeRate = rate.clamp(0.65, 1.45).toDouble();

  stopTtsPhrase();

  if (isFlutterTestEnv) {
    testSpokenPhrases.add((text: clean, lang: normLang, rate: safeRate));
    return true;
  }

  if (Platform.isAndroid || Platform.isIOS) {
    final completer = Completer<bool>();
    _activeIoTtsCompleter = completer;
    try {
      final ok = await _kLauncherChannel.invokeMethod<bool>(
        'speakTts',
        <String, dynamic>{
          'text': clean,
          'lang': normLang,
          'rate': safeRate,
        },
      );
      if (ok != true) {
        if (!completer.isCompleted) completer.complete(false);
        return false;
      }
      final estMs = ((clean.runes.length * 92) / safeRate)
          .round()
          .clamp(1300, 9500);
      _activeIoTtsTimer = Timer(Duration(milliseconds: estMs), () {
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      });
      return await completer.future;
    } catch (_) {
      if (!completer.isCompleted) completer.complete(false);
      return false;
    }
  }
  return false;
}

String sanitizePhoneForDialer(String rawPhone) {
  var s = rawPhone.trim();
  if (s.toLowerCase().startsWith('tel:')) {
    s = s.substring(4).trim();
  }
  final hasPlus = s.startsWith('+');
  final digits = s.replaceAll(RegExp(r'[^0-9*#]'), '');
  if (digits.length < 3) return '';
  return hasPlus ? '+$digits' : digits;
}

bool isMobileTouchBrowser() => false;
void playDialingRingbackTone() {}
void pushWebInAppHistoryGuard() {}
void registerWebBackInterceptor(bool Function()? onBack) {}
void registerWebMobileExperienceHooks({
  bool Function(String cleanPhone)? onDialPhone,
  bool Function(String url)? onOpenMapUrl,
  Future<String> Function({
    required String title,
    required String subtitle,
    required String description,
    required String cancelLabel,
    required String userId,
    required String userName,
    required bool isEnrollment,
  })? onBiometricPrompt,
  void Function({
    required String id,
    required String title,
    required String body,
    required bool sound,
  })? onLocalNotification,
}) {}

bool launchNativeSimDialerDirect(String rawPhone) => launchPhoneDialer(rawPhone);
bool openExternalBrowserTabDirect(String url) => openExternalUrl(url);

bool launchPhoneDialer(String rawPhone) {
  final clean = sanitizePhoneForDialer(rawPhone);
  if (clean.isEmpty) return false;
  if (isFlutterTestEnv) {
    testDialedPhones.add(clean);
    return true;
  }
  if (Platform.isAndroid || Platform.isIOS) {
    unawaited(
      _kLauncherChannel
          .invokeMethod<bool>('dialPhone', <String, dynamic>{'phone': clean})
          .then((ok) {
            if (ok == true) return true;
            return _kLauncherChannel
                .invokeMethod<bool>(
                  'openUrl',
                  <String, dynamic>{'url': 'tel:$clean'},
                )
                .then((fallbackOk) {
                  if (fallbackOk != true) {
                    Clipboard.setData(ClipboardData(text: clean));
                  }
                  return fallbackOk == true;
                });
          })
          .catchError((_) {
            Clipboard.setData(ClipboardData(text: clean));
            return false;
          }),
    );
    return true;
  }
  return false;
}

bool openExternalUrl(String url) {
  if (isFlutterTestEnv || url.trim().isEmpty) return false;
  if (url.trim().toLowerCase().startsWith('tel:')) {
    return launchPhoneDialer(url);
  }
  if (Platform.isAndroid || Platform.isIOS) {
    unawaited(
      _kLauncherChannel
          .invokeMethod<bool>('openUrl', <String, dynamic>{'url': url})
          .catchError((_) => false),
    );
    return true;
  }
  return false;
}

final Map<String, String> _ioMemKv = <String, String>{};

File _kvFile() {
  if (!isFlutterTestEnv && (Platform.isAndroid || Platform.isIOS)) {
    try {
      final envHome = (Platform.environment['HOME'] ?? '').trim();
      final base = (Platform.isIOS && envHome.isNotEmpty)
          ? envHome.replaceAll(RegExp(r'/+$'), '')
          : Directory.systemTemp.parent.path;
      final permanentDir = Platform.isIOS
          ? Directory('$base/Library/Application Support')
          : Directory('$base/files');
      if (!permanentDir.existsSync()) {
        permanentDir.createSync(recursive: true);
      }
      final target = File('${permanentDir.path}/nori_driver_secure_kv.json');
      if (Platform.isIOS && !target.existsSync()) {
        final legacy = File('$base/files/nori_driver_secure_kv.json');
        if (legacy.existsSync()) {
          try {
            legacy.copySync(target.path);
          } catch (_) {}
        }
      }
      return target;
    } catch (_) {}
  }
  return File('${Directory.systemTemp.path}/nori_driver_local_kv.json');
}

String _resolveIoMasterSecret(Map<String, dynamic>? diskData) {
  final memHit = _ioMemKv[kNoriDeviceMasterKvSlot];
  if (memHit != null && memHit.isNotEmpty) return memHit;
  final diskHit = diskData?[kNoriDeviceMasterKvSlot]?.toString();
  if (diskHit != null && diskHit.isNotEmpty) {
    _ioMemKv[kNoriDeviceMasterKvSlot] = diskHit;
    return diskHit;
  }
  final generated = generateDeviceMasterSecret();
  _ioMemKv[kNoriDeviceMasterKvSlot] = generated;
  if (diskData != null) {
    diskData[kNoriDeviceMasterKvSlot] = generated;
  }
  return generated;
}

String? readRawStoredLocalKV(String key) {
  if (isFlutterTestEnv) return _ioMemKv[key];
  try {
    final f = _kvFile();
    if (!f.existsSync()) return _ioMemKv[key];
    final decoded = jsonDecode(f.readAsStringSync());
    if (decoded is Map) {
      return decoded[key]?.toString();
    }
  } catch (_) {}
  return _ioMemKv[key];
}

String? readLocalKV(String key) {
  if (isFlutterTestEnv) {
    final master = _resolveIoMasterSecret(null);
    return unprotectLocalKvValue(
      key: key,
      stored: _ioMemKv[key],
      masterSecret: master,
    );
  }
  try {
    final f = _kvFile();
    if (!f.existsSync()) {
      final master = _resolveIoMasterSecret(null);
      return unprotectLocalKvValue(
        key: key,
        stored: _ioMemKv[key],
        masterSecret: master,
      );
    }
    final decoded = jsonDecode(f.readAsStringSync());
    if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      final hadMaster = map.containsKey(kNoriDeviceMasterKvSlot);
      final master = _resolveIoMasterSecret(map);
      if (!hadMaster) {
        try {
          f.writeAsStringSync(jsonEncode(map), flush: true);
        } catch (_) {}
      }
      return unprotectLocalKvValue(
        key: key,
        stored: map[key]?.toString(),
        masterSecret: master,
      );
    }
  } catch (_) {}
  final master = _resolveIoMasterSecret(null);
  return unprotectLocalKvValue(
    key: key,
    stored: _ioMemKv[key],
    masterSecret: master,
  );
}

void writeLocalKV(String key, String? value) {
  if (isFlutterTestEnv) {
    if (value == null) {
      _ioMemKv.remove(key);
    } else {
      final master = _resolveIoMasterSecret(null);
      _ioMemKv[key] = protectLocalKvValue(
        key: key,
        value: value,
        masterSecret: master,
      );
    }
    return;
  }
  try {
    final f = _kvFile();
    Map<String, dynamic> data = <String, dynamic>{};
    if (f.existsSync()) {
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is Map) {
        data = Map<String, dynamic>.from(decoded);
      }
    }
    final master = _resolveIoMasterSecret(data);
    if (value == null) {
      _ioMemKv.remove(key);
      data.remove(key);
    } else {
      final protectedVal = protectLocalKvValue(
        key: key,
        value: value,
        masterSecret: master,
      );
      _ioMemKv[key] = protectedVal;
      data[key] = protectedVal;
    }
    f.writeAsStringSync(jsonEncode(data), flush: true);
  } catch (_) {}
}

void playAlertSound({bool isChat = false}) {
  if (isFlutterTestEnv) return;
  try {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.mediumImpact();
  } catch (_) {}
  if (Platform.isAndroid || Platform.isIOS) {
    unawaited(
      _kLauncherChannel
          .invokeMethod<bool>(
            'playAlertSound',
            <String, dynamic>{'isChat': isChat},
          )
          .catchError((_) => false),
    );
  }
}

Future<String> requestPlatformBiometricPrompt({
  required String title,
  required String subtitle,
  required String description,
  required String cancelLabel,
  required String userId,
  required String userName,
  bool isEnrollment = false,
}) async {
  if (isFlutterTestEnv) return 'SUCCESS';
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      final res = await _kLauncherChannel.invokeMethod<String>(
        'authenticateBiometric',
        <String, dynamic>{
          'title': title,
          'subtitle': subtitle,
          'description': description,
          'cancelLabel': cancelLabel,
        },
      );
      return res ?? 'SOFT_CONFIRM';
    } catch (_) {
      return 'SOFT_CONFIRM';
    }
  }
  return 'SOFT_CONFIRM';
}

void showLocalNotification({
  required String id,
  required String title,
  required String body,
  bool sound = true,
}) {
  if (isFlutterTestEnv) return;
  if (Platform.isAndroid || Platform.isIOS) {
    unawaited(
      _kLauncherChannel
          .invokeMethod<bool>(
            'showLocalNotification',
            <String, dynamic>{
              'id': id,
              'title': title,
              'body': body,
              'sound': sound,
            },
          )
          .catchError((_) => false),
    );
  }
}

Future<({double lat, double lng})?> requestBrowserGps() async {
  if (isFlutterTestEnv || !(Platform.isIOS || Platform.isAndroid)) return null;
  try {
    final res = await _kLauncherChannel
        .invokeMapMethod<String, dynamic>('getCurrentLocation')
        .timeout(const Duration(seconds: 7), onTimeout: () => null);
    if (res == null) return null;
    final lat = (res['lat'] as num?)?.toDouble();
    final lng = (res['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return (lat: lat, lng: lng);
  } catch (_) {
    return null;
  }
}

String resolveWebAwareBaseUrl(String configured) {
  final clean = configured.trim().replaceAll(RegExp(r'/+$'), '');
  return clean.isEmpty
      ? 'https://nori-api-server.onrender.com/api/v1'
      : clean;
}

({String fileName, String contentType, String dataBase64})?
    testMockPickedChatFile;

({
  String fileName,
  String contentType,
  String dataBase64,
  String nativeOcrText,
})? testMockPickedReportPhoto;

List<({String fileName, String contentType, String dataBase64})>?
    testMockPickedChatFiles;

String? testMockVoiceTranscript;
final List<({String langCode, String prompt})> testVoiceRequests =
    <({String langCode, String prompt})>[];

typedef PlatformVoiceCaptureRecord = ({
  String status,
  String transcript,
  String audioBase64,
  String audioMimeType,
});

bool get isPlatformVoiceRecognitionSupported =>
    testMockVoiceTranscript != null ||
    (!isFlutterTestEnv && (Platform.isAndroid || Platform.isIOS));

void stopPlatformVoiceRecognition() {
  if (!isFlutterTestEnv && (Platform.isAndroid || Platform.isIOS)) {
    unawaited(
      _kLauncherChannel
          .invokeMethod<bool>('stopVoiceRecognition')
          .catchError((_) => false),
    );
  }
}

Future<PlatformVoiceCaptureRecord> requestPlatformVoiceCapture({
  required String langCode,
  String prompt = '',
  bool allowLongSentence = true,
  void Function(String partial)? onPartialTranscript,
}) async {
  testVoiceRequests.add((langCode: langCode, prompt: prompt));
  if (testMockVoiceTranscript != null) {
    final spoken = testMockVoiceTranscript!;
    if (spoken == '__DENIED__') {
      return (status: 'DENIED', transcript: '', audioBase64: '', audioMimeType: '');
    }
    if (spoken == '__UNSUPPORTED__') {
      return (status: 'UNSUPPORTED', transcript: '', audioBase64: '', audioMimeType: '');
    }
    onPartialTranscript?.call(spoken);
    return (
      status: spoken.trim().isEmpty ? 'EMPTY' : 'OK',
      transcript: spoken.trim(),
      audioBase64: '',
      audioMimeType: '',
    );
  }
  if (isFlutterTestEnv || !(Platform.isAndroid || Platform.isIOS)) {
    return (status: 'UNSUPPORTED', transcript: '', audioBase64: '', audioMimeType: '');
  }
  try {
    final normLang = langCode.trim().toLowerCase().startsWith('ja')
        ? 'ja'
        : (langCode.trim().toLowerCase().startsWith('en') ? 'en' : 'vi');
    final res = await _kLauncherChannel
        .invokeMethod<String>(
          'startVoiceRecognition',
          <String, dynamic>{
            'lang': normLang,
            'prompt': prompt,
            'allowLongSentence': allowLongSentence,
          },
        )
        .timeout(const Duration(seconds: 24), onTimeout: () => null);
    final trimmed = res?.trim() ?? '';
    if (trimmed == '__DENIED__') {
      return (status: 'DENIED', transcript: '', audioBase64: '', audioMimeType: '');
    }
    if (trimmed == '__UNSUPPORTED__') {
      return (status: 'UNSUPPORTED', transcript: '', audioBase64: '', audioMimeType: '');
    }
    if (trimmed.isNotEmpty) {
      onPartialTranscript?.call(trimmed);
      return (
        status: 'OK',
        transcript: trimmed,
        audioBase64: '',
        audioMimeType: '',
      );
    }
    return (status: 'EMPTY', transcript: '', audioBase64: '', audioMimeType: '');
  } catch (_) {
    return (status: 'UNSUPPORTED', transcript: '', audioBase64: '', audioMimeType: '');
  }
}

Future<String?> requestPlatformVoiceRecognition({
  required String langCode,
  String prompt = '',
  void Function(String partial)? onPartialTranscript,
}) async {
  final cap = await requestPlatformVoiceCapture(
    langCode: langCode,
    prompt: prompt,
    onPartialTranscript: onPartialTranscript,
  );
  if (cap.status == 'DENIED') return '__DENIED__';
  if (cap.status == 'UNSUPPORTED') return '__UNSUPPORTED__';
  return cap.transcript.isEmpty ? null : cap.transcript;
}

Future<
    ({
      String fileName,
      String contentType,
      String dataBase64,
      String nativeOcrText,
    })?> pickPlatformReportPhoto({bool preferCamera = false}) async {
  if (testMockPickedReportPhoto != null) {
    return testMockPickedReportPhoto;
  }
  if (testMockPickedChatFile != null) {
    final f = testMockPickedChatFile!;
    return (
      fileName: f.fileName,
      contentType: f.contentType,
      dataBase64: f.dataBase64,
      nativeOcrText: '',
    );
  }
  if (isFlutterTestEnv || !(Platform.isIOS || Platform.isAndroid)) {
    return null;
  }
  try {
    final res = await _kLauncherChannel.invokeMapMethod<String, dynamic>(
      'pickReportImage',
      <String, dynamic>{'preferCamera': preferCamera},
    );
    if (res == null) return null;
    final fileName = (res['fileName'] ?? '').toString().trim();
    final contentType = (res['contentType'] ?? 'image/jpeg').toString();
    final dataBase64 = (res['dataBase64'] ?? '').toString().trim();
    final nativeOcrText = (res['nativeOcrText'] ?? '').toString().trim();
    if (fileName.isEmpty || dataBase64.isEmpty) return null;
    return (
      fileName: fileName,
      contentType: contentType,
      dataBase64: dataBase64,
      nativeOcrText: nativeOcrText,
    );
  } catch (_) {
    final fallback = await pickPlatformChatFile();
    if (fallback == null) return null;
    return (
      fileName: fallback.fileName,
      contentType: fallback.contentType,
      dataBase64: fallback.dataBase64,
      nativeOcrText: '',
    );
  }
}

Future<({String fileName, String contentType, String dataBase64})?>
    pickPlatformChatFile() async {
  if (testMockPickedChatFile != null) {
    return testMockPickedChatFile;
  }
  if (isFlutterTestEnv || !(Platform.isIOS || Platform.isAndroid)) {
    return null;
  }
  try {
    final res = await _kLauncherChannel
        .invokeMapMethod<String, dynamic>('pickChatFile');
    if (res == null) return null;
    final fileName = (res['fileName'] ?? '').toString().trim();
    final contentType =
        (res['contentType'] ?? 'application/octet-stream').toString();
    final dataBase64 = (res['dataBase64'] ?? '').toString().trim();
    if (fileName.isEmpty || dataBase64.isEmpty) return null;
    return (
      fileName: fileName,
      contentType: contentType,
      dataBase64: dataBase64,
    );
  } catch (_) {
    return null;
  }
}

Future<List<({String fileName, String contentType, String dataBase64})>>
    pickPlatformChatFiles() async {
  if (testMockPickedChatFiles != null) {
    return testMockPickedChatFiles!;
  }
  if (testMockPickedChatFile != null) {
    return [testMockPickedChatFile!];
  }
  if (isFlutterTestEnv || !(Platform.isIOS || Platform.isAndroid)) {
    return const [];
  }
  try {
    final rawList = await _kLauncherChannel.invokeMethod<dynamic>('pickChatFiles');
    if (rawList is List) {
      final out = <({String fileName, String contentType, String dataBase64})>[];
      for (final entry in rawList) {
        if (entry is Map) {
          final fn = (entry['fileName'] ?? '').toString().trim();
          final ct = (entry['contentType'] ?? 'application/octet-stream').toString();
          final b64 = (entry['dataBase64'] ?? '').toString().trim();
          if (fn.isNotEmpty && b64.isNotEmpty) {
            out.add((fileName: fn, contentType: ct, dataBase64: b64));
          }
        }
      }
      return out;
    }
    final single = await pickPlatformChatFile();
    return single != null ? [single] : const [];
  } catch (_) {
    final single = await pickPlatformChatFile();
    return single != null ? [single] : const [];
  }
}

bool downloadChatAttachmentUrl(String url, {String fileName = ''}) {
  final sep = url.contains('?') ? '&' : '?';
  return openExternalUrl('$url${sep}download=1');
}

Future<({int statusCode, String body})> transportHttpRequest({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  required Duration timeout,
}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = _kNoriUserAgent;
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
