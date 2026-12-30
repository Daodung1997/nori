import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'nori_local_kv_cipher.dart';

abstract interface class NoriWsSubscription {
  void close();
}

@JS('window.open')
external JSObject? _jsWindowOpen(String url, String target);

@JS('document')
external _JSDocument? get _jsDocument;

extension type _JSDocument._(JSObject _) implements JSObject {
  external _JSAnchorElement createElement(String tagName);
  external _JSElement? get body;
}

extension type _JSElement._(JSObject _) implements JSObject {
  external void appendChild(JSObject child);
}

extension type _JSAnchorElement._(JSObject _) implements JSObject {
  external void setAttribute(String name, String value);
  external void click();
  external void remove();
}

@JS('AudioContext')
extension type _JSAudioContext._(JSObject _) implements JSObject {
  external factory _JSAudioContext();
  external double get currentTime;
  external String get state;
  external JSPromise<JSAny?> resume();
  external JSObject get destination;
  external _JSOscillatorNode createOscillator();
  external _JSGainNode createGain();
}

extension type _JSOscillatorNode._(JSObject _) implements JSObject {
  external set type(String value);
  external _JSAudioParam get frequency;
  external void connect(JSObject target);
  external void start([double when]);
  external void stop([double when]);
}

extension type _JSGainNode._(JSObject _) implements JSObject {
  external _JSAudioParam get gain;
  external void connect(JSObject target);
}

extension type _JSAudioParam._(JSObject _) implements JSObject {
  external void setValueAtTime(double value, double startTime);
  external void exponentialRampToValueAtTime(double value, double endTime);
}

@JS('window.localStorage')
external _JSLocalStorage? get _jsLocalStorage;

extension type _JSLocalStorage._(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

String _resolveWebMasterSecret(_JSLocalStorage st) {
  final existing = st.getItem(kNoriDeviceMasterKvSlot);
  if (existing != null && existing.isNotEmpty) return existing;
  final generated = generateDeviceMasterSecret();
  st.setItem(kNoriDeviceMasterKvSlot, generated);
  return generated;
}

String? readRawStoredLocalKV(String key) {
  try {
    return _jsLocalStorage?.getItem(key);
  } catch (_) {
    return null;
  }
}

String? readLocalKV(String key) {
  try {
    final st = _jsLocalStorage;
    if (st == null) return null;
    final raw = st.getItem(key);
    if (raw == null) return null;
    final master = _resolveWebMasterSecret(st);
    return unprotectLocalKvValue(key: key, stored: raw, masterSecret: master);
  } catch (_) {
    return null;
  }
}

void writeLocalKV(String key, String? value) {
  try {
    final st = _jsLocalStorage;
    if (st == null) return;
    if (value == null) {
      st.removeItem(key);
    } else {
      final master = _resolveWebMasterSecret(st);
      final protectedVal = protectLocalKvValue(
        key: key,
        value: value,
        masterSecret: master,
      );
      st.setItem(key, protectedVal);
    }
  } catch (_) {}
}

@JS('window.navigator.userAgent')
external String? get _jsUserAgent;

@JS('window.navigator.maxTouchPoints')
external int? get _jsMaxTouchPoints;

@JS('window.history')
external _JSHistory? get _jsHistory;

extension type _JSHistory._(JSObject _) implements JSObject {
  external JSAny? get state;
  external void pushState(JSAny? data, String unused, [String? url]);
}

@JS('window.addEventListener')
external void _jsWindowAddEventListener(String type, JSFunction listener);

bool Function(String cleanPhone)? _webPhoneDialerHook;
bool Function(String url)? _webMapUrlHook;
Future<String> Function({
  required String title,
  required String subtitle,
  required String description,
  required String cancelLabel,
  required String userId,
  required String userName,
  required bool isEnrollment,
})? _webBiometricHook;
void Function({
  required String id,
  required String title,
  required String body,
  required bool sound,
})? _webLocalNotifHook;

bool Function()? _webBackInterceptor;
bool _webPopListenerAttached = false;
int _webGuardDepth = 0;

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
}) {
  _webPhoneDialerHook = onDialPhone;
  _webMapUrlHook = onOpenMapUrl;
  _webBiometricHook = onBiometricPrompt;
  _webLocalNotifHook = onLocalNotification;
}

void pushWebInAppHistoryGuard() {
  try {
    final existingState = _jsHistory?.state;
    final safeState = (existingState != null && existingState.isA<JSObject>())
        ? existingState
        : <String, Object?>{'serialCount': 0, 'state': null}.jsify();
    _jsHistory?.pushState(safeState, '');
    _webGuardDepth += 1;
  } catch (_) {}
}

void registerWebBackInterceptor(bool Function()? onBack) {
  _webBackInterceptor = onBack;
  if (!_webPopListenerAttached) {
    _webPopListenerAttached = true;
    try {
      _jsWindowAddEventListener(
        'popstate',
        ((JSObject _) {
          if (_webGuardDepth > 0) {
            _webGuardDepth -= 1;
          }
          final handler = _webBackInterceptor;
          if (handler != null && handler()) {
            pushWebInAppHistoryGuard();
          }
        }).toJS,
      );
    } catch (_) {}
  }
  if (onBack != null && _webGuardDepth == 0) {
    Future<void>.delayed(const Duration(milliseconds: 60), () {
      if (_webBackInterceptor != null && _webGuardDepth == 0) {
        pushWebInAppHistoryGuard();
      }
    });
  }
}

bool isMobileTouchBrowser() {
  try {
    final ua = (_jsUserAgent ?? '').toLowerCase();
    if (ua.contains('iphone') ||
        ua.contains('android') ||
        ua.contains('ipod') ||
        ua.contains('mobile')) {
      return true;
    }
    if (ua.contains('ipad') ||
        (ua.contains('macintosh') && (_jsMaxTouchPoints ?? 0) > 1)) {
      return true;
    }
  } catch (_) {}
  return false;
}

bool isMapOrLocationUrl(String rawUrl) {
  final lower = rawUrl.trim().toLowerCase();
  return lower.startsWith('geo:') ||
      lower.contains('google.com/maps') ||
      lower.contains('maps.google.') ||
      lower.contains('goo.gl/maps') ||
      lower.contains('maps.app.goo.gl') ||
      lower.contains('openstreetmap.org');
}

void playDialingRingbackTone() {
  try {
    final ctx = _sharedWebAudioCtx ??= _JSAudioContext();
    if (ctx.state == 'suspended') {
      ctx.resume();
    }
    _playWebTone(ctx, 425.0, 0.0, 0.65, 0.07, 'sine');
    _playWebTone(ctx, 450.0, 0.0, 0.65, 0.05, 'sine');
  } catch (_) {}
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
  final hook = _webBiometricHook;
  if (hook != null) {
    return hook(
      title: title,
      subtitle: subtitle,
      description: description,
      cancelLabel: cancelLabel,
      userId: userId,
      userName: userName,
      isEnrollment: isEnrollment,
    );
  }
  return 'SOFT_CONFIRM';
}

@JS('navigator.geolocation')
external _JSGeolocation? get _jsGeolocation;

extension type _JSGeolocation._(JSObject _) implements JSObject {
  external void getCurrentPosition(
    JSFunction success, [
    JSFunction? error,
  ]);
}

extension type _JSGeoPosition._(JSObject _) implements JSObject {
  external _JSGeoCoords get coords;
}

extension type _JSGeoCoords._(JSObject _) implements JSObject {
  external double get latitude;
  external double get longitude;
}

_JSAudioContext? _sharedWebAudioCtx;
int _lastWebSoundMs = 0;

void _playWebTone(
  _JSAudioContext ctx,
  double freq,
  double offsetSec,
  double durSec,
  double peakGain,
  String wave,
) {
  final t0 = ctx.currentTime + offsetSec;
  final osc = ctx.createOscillator();
  final gain = ctx.createGain();
  osc.type = wave;
  osc.frequency.setValueAtTime(freq, t0);
  gain.gain.setValueAtTime(0.0001, t0);
  gain.gain.exponentialRampToValueAtTime(peakGain, t0 + 0.015);
  gain.gain.exponentialRampToValueAtTime(0.0001, t0 + durSec);
  osc.connect(gain);
  gain.connect(ctx.destination);
  osc.start(t0);
  osc.stop(t0 + durSec + 0.02);
}

void playAlertSound({bool isChat = false}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  if (now - _lastWebSoundMs < 320) return;
  _lastWebSoundMs = now;
  try {
    final ctx = _sharedWebAudioCtx ??= _JSAudioContext();
    if (ctx.state == 'suspended') {
      ctx.resume();
    }
    if (isChat) {
      _playWebTone(ctx, 587.33, 0, 0.14, 0.14, 'triangle');
      _playWebTone(ctx, 880.0, 0.09, 0.22, 0.16, 'sine');
    } else {
      _playWebTone(ctx, 523.25, 0, 0.12, 0.14, 'triangle');
      _playWebTone(ctx, 659.25, 0.09, 0.13, 0.15, 'triangle');
      _playWebTone(ctx, 1046.5, 0.18, 0.26, 0.17, 'sine');
    }
  } catch (_) {}
}

void showLocalNotification({
  required String id,
  required String title,
  required String body,
  bool sound = true,
}) {
  if (sound) {
    playAlertSound(isChat: false);
  }
  _webLocalNotifHook?.call(id: id, title: title, body: body, sound: sound);
}

Future<({double lat, double lng})?> requestBrowserGps() {
  final geo = _jsGeolocation;
  if (geo == null) return Future.value(null);
  final completer = Completer<({double lat, double lng})?>();
  final timer = Timer(const Duration(milliseconds: 1400), () {
    if (!completer.isCompleted) completer.complete(null);
  });
  try {
    geo.getCurrentPosition(
      ((JSObject posObj) {
        timer.cancel();
        if (!completer.isCompleted) {
          final pos = _JSGeoPosition._(posObj);
          completer.complete(
            (lat: pos.coords.latitude, lng: pos.coords.longitude),
          );
        }
      }).toJS,
      ((JSObject _) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete(null);
      }).toJS,
    );
  } catch (_) {
    timer.cancel();
    if (!completer.isCompleted) completer.complete(null);
  }
  return completer.future;
}

bool get isFlutterTestEnv => false;
bool get isAndroidPlatform => false;

Map<String, String>? get mapTileHttpHeaders => null;

final List<String> testDialedPhones = <String>[];
final List<({String text, String lang, double rate})> testSpokenPhrases =
    <({String text, String lang, double rate})>[];

@JS('window.speechSynthesis')
external _JSSpeechSynthesis? get _jsSpeechSynthesis;

extension type _JSSpeechSynthesis._(JSObject _) implements JSObject {
  external JSArray<_JSSpeechVoice> getVoices();
  external void speak(_JSSpeechUtterance utterance);
  external void cancel();
}

extension type _JSSpeechVoice._(JSObject _) implements JSObject {
  external String get lang;
  external String get name;
}

@JS('SpeechSynthesisUtterance')
extension type _JSSpeechUtterance._(JSObject _) implements JSObject {
  external factory _JSSpeechUtterance(String text);
  external set lang(String value);
  external set rate(double value);
  external set voice(_JSSpeechVoice? value);
  external set onend(JSFunction? fn);
  external set onerror(JSFunction? fn);
}

@JS('Audio')
extension type _JSHtmlAudio._(JSObject _) implements JSObject {
  external factory _JSHtmlAudio([String src]);
  external set playbackRate(double value);
  external set onended(JSFunction? fn);
  external set onerror(JSFunction? fn);
  external JSPromise<JSAny?> play();
  external void pause();
}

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

Completer<bool>? _activeWebTtsCompleter;
Timer? _activeWebTtsTimer;
_JSHtmlAudio? _activeWebTtsAudio;

void stopTtsPhrase() {
  _activeWebTtsTimer?.cancel();
  _activeWebTtsTimer = null;
  try {
    final aud = _activeWebTtsAudio;
    _activeWebTtsAudio = null;
    if (aud != null) {
      aud.onended = null;
      aud.onerror = null;
      aud.pause();
    }
  } catch (_) {}
  try {
    _jsSpeechSynthesis?.cancel();
  } catch (_) {}
  final c = _activeWebTtsCompleter;
  _activeWebTtsCompleter = null;
  if (c != null && !c.isCompleted) {
    c.complete(false);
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
  final bcp47 = normLang == 'ja'
      ? 'ja-JP'
      : (normLang == 'en' ? 'en-US' : 'vi-VN');
  final safeRate = rate.clamp(0.65, 1.45).toDouble();

  stopTtsPhrase();

  final completer = Completer<bool>();
  _activeWebTtsCompleter = completer;

  void finish(bool ok) {
    _activeWebTtsTimer?.cancel();
    _activeWebTtsTimer = null;
    if (!completer.isCompleted) {
      completer.complete(ok);
    }
  }

  final safetyMs = ((clean.runes.length * 145) / safeRate)
      .round()
      .clamp(3500, 14000);
  _activeWebTtsTimer = Timer(Duration(milliseconds: safetyMs), () {
    finish(true);
  });

  void playCloudAudioUrl(String url, {String? fallbackUrl}) {
    try {
      final audio = _JSHtmlAudio(url);
      _activeWebTtsAudio = audio;
      audio.playbackRate = safeRate;
      audio.onended = ((JSObject _) {
        finish(true);
      }).toJS;
      audio.onerror = ((JSObject _) {
        if (fallbackUrl != null && fallbackUrl != url) {
          playCloudAudioUrl(fallbackUrl);
        } else {
          finish(false);
        }
      }).toJS;
      unawaited(
        audio.play().toDart.catchError((_) {
          if (fallbackUrl != null && fallbackUrl != url) {
            playCloudAudioUrl(fallbackUrl);
          } else {
            finish(false);
          }
          return null;
        }),
      );
    } catch (_) {
      finish(false);
    }
  }

  void startCloudFallback() {
    final q =
        'lang=${Uri.encodeQueryComponent(normLang)}&rate=${Uri.encodeQueryComponent(safeRate.toStringAsFixed(2))}&text=${Uri.encodeQueryComponent(clean)}';
    const prodUrl = 'https://nori-web-admin.vercel.app/api/tts';
    final host = Uri.base.host;
    if (host == 'localhost' || host == '127.0.0.1') {
      playCloudAudioUrl(
        'http://$host:3001/api/tts?$q',
        fallbackUrl: '$prodUrl?$q',
      );
    } else {
      playCloudAudioUrl('$prodUrl?$q');
    }
  }

  try {
    final synth = _jsSpeechSynthesis;
    if (synth != null) {
      final voices = synth.getVoices().toDart;
      _JSSpeechVoice? bestVoice;
      for (final v in voices) {
        final vLang = v.lang.toLowerCase();
        if (vLang.startsWith(normLang)) {
          bestVoice ??= v;
          final vName = v.name.toLowerCase();
          if (vName.contains('google') ||
              vName.contains('natural') ||
              vName.contains('linh') ||
              vName.contains('hoaimy') ||
              vName.contains('kyoko') ||
              vName.contains('samantha')) {
            bestVoice = v;
            break;
          }
        }
      }
      if (bestVoice != null) {
        final u = _JSSpeechUtterance(clean);
        u.lang = bcp47;
        u.rate = safeRate;
        u.voice = bestVoice;
        u.onend = ((JSObject _) {
          finish(true);
        }).toJS;
        u.onerror = ((JSObject _) {
          startCloudFallback();
        }).toJS;
        synth.speak(u);
        return await completer.future;
      }
    }
  } catch (_) {
    // fall through to neural cloud audio
  }

  startCloudFallback();
  return await completer.future;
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

bool _clickSelfSchemeLink(String schemeUrl) {
  try {
    final doc = _jsDocument;
    final body = doc?.body;
    if (doc != null && body != null) {
      final a = doc.createElement('a');
      a.setAttribute('href', schemeUrl);
      a.setAttribute('target', '_self');
      a.setAttribute('rel', 'noopener');
      a.setAttribute('style', 'display:none');
      body.appendChild(a);
      a.click();
      a.remove();
      return true;
    }
    _jsWindowOpen(schemeUrl, '_self');
    return true;
  } catch (_) {
    return false;
  }
}

bool launchNativeSimDialerDirect(String rawPhone) {
  final clean = sanitizePhoneForDialer(rawPhone);
  if (clean.isEmpty) return false;
  return _clickSelfSchemeLink('tel:$clean');
}

bool launchPhoneDialer(String rawPhone) {
  final clean = sanitizePhoneForDialer(rawPhone);
  if (clean.isEmpty) return false;
  final hook = _webPhoneDialerHook;
  if (hook != null && hook(clean)) {
    return true;
  }
  return _clickSelfSchemeLink('tel:$clean');
}

bool openExternalBrowserTabDirect(String url) {
  final clean = url.trim();
  if (clean.isEmpty) return false;
  try {
    _jsWindowOpen(clean, '_blank');
    return true;
  } catch (_) {
    return false;
  }
}

bool openExternalUrl(String url) {
  final clean = url.trim();
  if (clean.isEmpty) return false;
  final lower = clean.toLowerCase();
  if (lower.startsWith('tel:')) {
    return launchPhoneDialer(clean);
  }
  if (lower.startsWith('mailto:') || lower.startsWith('sms:')) {
    return _clickSelfSchemeLink(clean);
  }
  final mapHook = _webMapUrlHook;
  if (mapHook != null && isMapOrLocationUrl(clean) && mapHook(clean)) {
    return true;
  }
  return openExternalBrowserTabDirect(clean);
}

String resolveWebAwareBaseUrl(String configured) {
  final clean = configured.trim().replaceAll(RegExp(r'/+$'), '');
  final host = Uri.base.host.trim().toLowerCase();
  if (clean.isEmpty) {
    if (host == 'localhost' || host == '127.0.0.1') {
      return 'http://$host:8088/api/v1';
    }
    return 'https://nori-api-server.onrender.com/api/v1';
  }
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

extension type _JSFileInputElement._(JSObject _) implements JSObject {
  external set type(String value);
  external set accept(String value);
  external set multiple(bool value);
  external set onchange(JSFunction? fn);
  external set oncancel(JSFunction? fn);
  external _JSFileList? get files;
  external void click();
  external void remove();
}

extension type _JSDownloadAnchor._(JSObject _) implements JSObject {
  external set href(String value);
  external set download(String value);
  external set rel(String value);
  external void click();
  external void remove();
}

extension type _JSFileList._(JSObject _) implements JSObject {
  external int get length;
  external _JSBlobFile? item(int index);
}

extension type _JSBlobFile._(JSObject _) implements JSObject {
  external String get name;
  external String get type;
  external int get size;
}

@JS('FileReader')
extension type _JSFileReader._(JSObject _) implements JSObject {
  external factory _JSFileReader();
  external JSAny? get result;
  external set onload(JSFunction? fn);
  external set onerror(JSFunction? fn);
  external void readAsDataURL(JSObject blob);
}

@JS('Image')
extension type _JSImageElement._(JSObject _) implements JSObject {
  external factory _JSImageElement();
  external int get naturalWidth;
  external int get naturalHeight;
  external set src(String value);
  external set onload(JSFunction? fn);
  external set onerror(JSFunction? fn);
}

extension type _JSCanvasElement._(JSObject _) implements JSObject {
  external set width(int value);
  external set height(int value);
  external _JSCanvasCtx2D? getContext(String contextId);
  external String toDataURL(String type, [double quality]);
}

extension type _JSCanvasCtx2D._(JSObject _) implements JSObject {
  external void drawImage(JSObject image, num dx, num dy, num dw, num dh);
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

JSObject? _activeWebSpeechRec;
Completer<String?>? _activeWebSpeechCompleter;
Timer? _activeWebSpeechTimer;

JSFunction? _resolveWebSpeechCtor() {
  try {
    final std = globalContext['SpeechRecognition'];
    if (std != null && std.isA<JSFunction>()) {
      return std as JSFunction;
    }
    final wk = globalContext['webkitSpeechRecognition'];
    if (wk != null && wk.isA<JSFunction>()) {
      return wk as JSFunction;
    }
  } catch (_) {}
  return null;
}

bool get isPlatformVoiceRecognitionSupported =>
    testMockVoiceTranscript != null || _resolveWebSpeechCtor() != null;

void stopPlatformVoiceRecognition() {
  _activeWebSpeechTimer?.cancel();
  _activeWebSpeechTimer = null;
  final rec = _activeWebSpeechRec;
  _activeWebSpeechRec = null;
  if (rec != null) {
    try {
      rec.callMethod('stop'.toJS);
    } catch (_) {}
  }
}

Future<String?> requestPlatformVoiceRecognition({
  required String langCode,
  String prompt = '',
  void Function(String partial)? onPartialTranscript,
}) async {
  testVoiceRequests.add((langCode: langCode, prompt: prompt));
  if (testMockVoiceTranscript != null) {
    final spoken = testMockVoiceTranscript!;
    onPartialTranscript?.call(spoken);
    return spoken;
  }

  final ctor = _resolveWebSpeechCtor();
  if (ctor == null) {
    return '__UNSUPPORTED__';
  }

  stopPlatformVoiceRecognition();

  final normLang = langCode.trim().toLowerCase().startsWith('ja')
      ? 'ja-JP'
      : (langCode.trim().toLowerCase().startsWith('en') ? 'en-US' : 'vi-VN');

  final completer = Completer<String?>();
  _activeWebSpeechCompleter = completer;
  var latestTranscript = '';

  void finishOnce(String? value) {
    _activeWebSpeechTimer?.cancel();
    _activeWebSpeechTimer = null;
    _activeWebSpeechRec = null;
    if (identical(_activeWebSpeechCompleter, completer)) {
      _activeWebSpeechCompleter = null;
    }
    if (!completer.isCompleted) {
      completer.complete(value);
    }
  }

  try {
    final rec = ctor.callAsConstructor<JSObject>();
    _activeWebSpeechRec = rec;
    rec['lang'] = normLang.toJS;
    rec['interimResults'] = true.toJS;
    rec['continuous'] = false.toJS;
    rec['maxAlternatives'] = 1.toJS;

    rec['onresult'] = ((JSObject ev) {
      try {
        final resultsAny = ev['results'];
        if (resultsAny == null || !resultsAny.isA<JSObject>()) return;
        final resultsObj = resultsAny as JSObject;
        final lenAny = resultsObj['length'];
        final len =
            (lenAny != null && lenAny.isA<JSNumber>()) ? (lenAny as JSNumber).toDartInt : 0;
        final buf = StringBuffer();
        var sawFinal = false;
        for (var i = 0; i < len; i++) {
          final itemAny = resultsObj['$i'];
          if (itemAny == null || !itemAny.isA<JSObject>()) continue;
          final itemObj = itemAny as JSObject;
          final isFinAny = itemObj['isFinal'];
          if (isFinAny != null && isFinAny.isA<JSBoolean>() && (isFinAny as JSBoolean).toDart) {
            sawFinal = true;
          }
          final alt0Any = itemObj['0'];
          if (alt0Any != null && alt0Any.isA<JSObject>()) {
            final trAny = (alt0Any as JSObject)['transcript'];
            if (trAny != null && trAny.isA<JSString>()) {
              final seg = (trAny as JSString).toDart.trim();
              if (seg.isNotEmpty) {
                if (buf.isNotEmpty) buf.write(' ');
                buf.write(seg);
              }
            }
          }
        }
        final combined = buf.toString().trim();
        if (combined.isNotEmpty) {
          latestTranscript = combined;
          onPartialTranscript?.call(combined);
        }
        if (sawFinal && latestTranscript.isNotEmpty) {
          try {
            rec.callMethod('stop'.toJS);
          } catch (_) {}
          finishOnce(latestTranscript);
        }
      } catch (_) {}
    }).toJS;

    rec['onerror'] = ((JSObject ev) {
      try {
        final errAny = ev['error'];
        final errCode = (errAny != null && errAny.isA<JSString>())
            ? (errAny as JSString).toDart.toLowerCase()
            : '';
        if (errCode.contains('not-allowed') || errCode.contains('permission')) {
          finishOnce('__DENIED__');
          return;
        }
      } catch (_) {}
      finishOnce(latestTranscript.isNotEmpty ? latestTranscript : null);
    }).toJS;

    rec['onend'] = ((JSObject _) {
      finishOnce(latestTranscript.isNotEmpty ? latestTranscript : null);
    }).toJS;

    _activeWebSpeechTimer = Timer(const Duration(seconds: 12), () {
      try {
        rec.callMethod('stop'.toJS);
      } catch (_) {}
      finishOnce(latestTranscript.isNotEmpty ? latestTranscript : null);
    });

    rec.callMethod('start'.toJS);
  } catch (_) {
    finishOnce('__UNSUPPORTED__');
  }

  return completer.future;
}

Future<({String fileName, String contentType, String dataBase64})?>
    _readJsBlobFile(_JSBlobFile file) {
  final c =
      Completer<({String fileName, String contentType, String dataBase64})?>();
  final reader = _JSFileReader();
  reader.onload = ((JSObject _) {
    final raw = reader.result;
    if (raw != null && raw.isA<JSString>()) {
      final dataUrl = (raw as JSString).toDart;
      final idx = dataUrl.indexOf(',');
      final b64 = idx >= 0 ? dataUrl.substring(idx + 1) : dataUrl;
      if (!c.isCompleted) {
        c.complete((
          fileName: file.name,
          contentType:
              file.type.isNotEmpty ? file.type : 'application/octet-stream',
          dataBase64: b64,
        ));
      }
    } else if (!c.isCompleted) {
      c.complete(null);
    }
  }).toJS;
  reader.onerror = ((JSObject _) {
    if (!c.isCompleted) c.complete(null);
  }).toJS;
  reader.readAsDataURL(file as JSObject);
  return c.future;
}

Future<({String fileName, String contentType, String dataBase64})?>
    pickPlatformChatFile() async {
  final list = await pickPlatformChatFiles(allowMultiple: false);
  return list.isNotEmpty ? list.first : null;
}

Future<String?> _downscaleDataUrlOnCanvas(
  String rawDataUrl, {
  int maxDimension = 1600,
  double quality = 0.85,
}) {
  final doc = _jsDocument;
  if (doc == null) return Future.value(null);
  final c = Completer<String?>();
  final img = _JSImageElement();
  img.onload = ((JSObject _) {
    try {
      final w = img.naturalWidth;
      final h = img.naturalHeight;
      if (w <= 0 || h <= 0) {
        if (!c.isCompleted) c.complete(null);
        return;
      }
      var targetW = w;
      var targetH = h;
      if (w > maxDimension || h > maxDimension) {
        if (w >= h) {
          targetW = maxDimension;
          targetH = ((h * maxDimension) / w).round().clamp(1, maxDimension);
        } else {
          targetH = maxDimension;
          targetW = ((w * maxDimension) / h).round().clamp(1, maxDimension);
        }
      }
      final canvas = _JSCanvasElement._(doc.createElement('canvas') as JSObject);
      canvas.width = targetW;
      canvas.height = targetH;
      final ctx = canvas.getContext('2d');
      if (ctx == null) {
        if (!c.isCompleted) c.complete(null);
        return;
      }
      ctx.drawImage(img as JSObject, 0, 0, targetW, targetH);
      final compressedUrl = canvas.toDataURL('image/jpeg', quality);
      final idx = compressedUrl.indexOf(',');
      final b64 = idx >= 0 ? compressedUrl.substring(idx + 1) : compressedUrl;
      if (!c.isCompleted) c.complete(b64.isNotEmpty ? b64 : null);
    } catch (_) {
      if (!c.isCompleted) c.complete(null);
    }
  }).toJS;
  img.onerror = ((JSObject _) {
    if (!c.isCompleted) c.complete(null);
  }).toJS;
  img.src = rawDataUrl;
  return c.future;
}

Future<
    ({
      String fileName,
      String contentType,
      String dataBase64,
      String nativeOcrText,
    })?> pickPlatformReportPhoto({bool preferCamera = false}) {
  if (testMockPickedReportPhoto != null) {
    return Future.value(testMockPickedReportPhoto);
  }
  if (testMockPickedChatFile != null) {
    final f = testMockPickedChatFile!;
    return Future.value((
      fileName: f.fileName,
      contentType: f.contentType,
      dataBase64: f.dataBase64,
      nativeOcrText: '',
    ));
  }
  final doc = _jsDocument;
  if (doc == null) return Future.value(null);
  final completer = Completer<
      ({
        String fileName,
        String contentType,
        String dataBase64,
        String nativeOcrText,
      })?>();
  final inputEl = doc.createElement('input');
  final input = _JSFileInputElement._(inputEl as JSObject);
  input.type = 'file';
  input.multiple = false;
  input.accept = 'image/*,.jpg,.jpeg,.png,.webp,.heic,.heif';
  if (preferCamera) {
    inputEl.setAttribute('capture', 'environment');
  }

  input.oncancel = ((JSObject _) {
    input.remove();
    if (!completer.isCompleted) completer.complete(null);
  }).toJS;

  input.onchange = ((JSObject _) {
    final files = input.files;
    final count = files != null ? files.length : 0;
    if (files == null || count <= 0) {
      input.remove();
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final f = files.item(0);
    input.remove();
    if (f == null) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    unawaited(() async {
      final raw = await _readJsBlobFile(f);
      if (raw == null) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      var finalB64 = raw.dataBase64;
      var finalMime =
          raw.contentType.startsWith('image/') ? raw.contentType : 'image/jpeg';
      // Auto-downscale oversized camera photos (> 650 KB) to <= 1600px JPEG (~250 KB)
      if (raw.dataBase64.length > 880000) {
        final compressed = await _downscaleDataUrlOnCanvas(
          'data:$finalMime;base64,${raw.dataBase64}',
        );
        if (compressed != null && compressed.isNotEmpty) {
          finalB64 = compressed;
          finalMime = 'image/jpeg';
        }
      }
      if (!completer.isCompleted) {
        completer.complete((
          fileName: raw.fileName,
          contentType: finalMime,
          dataBase64: finalB64,
          nativeOcrText: '',
        ));
      }
    }());
  }).toJS;

  doc.body?.appendChild(input as JSObject);
  input.click();
  return completer.future;
}

Future<List<({String fileName, String contentType, String dataBase64})>>
    pickPlatformChatFiles({bool allowMultiple = true}) {
  if (testMockPickedChatFiles != null) {
    return Future.value(testMockPickedChatFiles!);
  }
  if (testMockPickedChatFile != null) {
    return Future.value([testMockPickedChatFile!]);
  }
  final doc = _jsDocument;
  if (doc == null) return Future.value(const []);
  final completer =
      Completer<List<({String fileName, String contentType, String dataBase64})>>();
  final input = _JSFileInputElement._(doc.createElement('input') as JSObject);
  input.type = 'file';
  input.multiple = allowMultiple;
  input.accept =
      '.xlsx,.xls,.csv,.docx,.doc,.pdf,.jpg,.jpeg,.png,.webp,.gif,.heic,.heif,image/*,application/pdf';

  input.oncancel = ((JSObject _) {
    input.remove();
    if (!completer.isCompleted) completer.complete(const []);
  }).toJS;

  input.onchange = ((JSObject _) {
    final files = input.files;
    final count = files != null ? files.length : 0;
    if (files == null || count <= 0) {
      input.remove();
      if (!completer.isCompleted) completer.complete(const []);
      return;
    }
    final maxCount = count > 10 ? 10 : count;
    final blobList = <_JSBlobFile>[];
    for (var i = 0; i < maxCount; i++) {
      final f = files.item(i);
      if (f != null) blobList.add(f);
    }
    input.remove();
    unawaited(() async {
      final out = <({String fileName, String contentType, String dataBase64})>[];
      for (final f in blobList) {
        final item = await _readJsBlobFile(f);
        if (item != null) out.add(item);
      }
      if (!completer.isCompleted) completer.complete(out);
    }());
  }).toJS;

  doc.body?.appendChild(input as JSObject);
  input.click();
  return completer.future;
}

bool downloadChatAttachmentUrl(String url, {String fileName = ''}) {
  final doc = _jsDocument;
  final sep = url.contains('?') ? '&' : '?';
  final dlUrl = '$url${sep}download=1';
  if (doc == null) return openExternalUrl(dlUrl);
  try {
    final a = _JSDownloadAnchor._(doc.createElement('a') as JSObject);
    a.href = dlUrl;
    if (fileName.trim().isNotEmpty) {
      a.download = fileName.trim();
    }
    a.rel = 'noopener';
    doc.body?.appendChild(a as JSObject);
    a.click();
    a.remove();
    return true;
  } catch (_) {
    return openExternalUrl(dlUrl);
  }
}
