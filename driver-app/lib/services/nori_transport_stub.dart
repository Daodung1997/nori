import 'dart:async';

abstract interface class NoriWsSubscription {
  void close();
}

bool get isFlutterTestEnv => false;
bool get isAndroidPlatform => false;

Map<String, String>? get mapTileHttpHeaders => null;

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

bool openExternalUrl(String url) => false;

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

void stopTtsPhrase() {}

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
  testSpokenPhrases.add((text: clean, lang: normLang, rate: rate));
  return true;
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

bool launchPhoneDialer(String rawPhone) {
  final clean = sanitizePhoneForDialer(rawPhone);
  if (clean.isEmpty) return false;
  testDialedPhones.add(clean);
  return false;
}

final Map<String, String> _stubKvStore = <String, String>{};

String? readRawStoredLocalKV(String key) => _stubKvStore[key];

String? readLocalKV(String key) => _stubKvStore[key];

void writeLocalKV(String key, String? value) {
  if (value == null) {
    _stubKvStore.remove(key);
  } else {
    _stubKvStore[key] = value;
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
}) async =>
    'SUCCESS';

void playAlertSound({bool isChat = false}) {}

void showLocalNotification({
  required String id,
  required String title,
  required String body,
  bool sound = true,
}) {}

Future<({double lat, double lng})?> requestBrowserGps() async => null;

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
    testMockVoiceTranscript != null;

void stopPlatformVoiceRecognition() {}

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
  return (status: 'UNSUPPORTED', transcript: '', audioBase64: '', audioMimeType: '');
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

Future<({String fileName, String contentType, String dataBase64})?>
    pickPlatformChatFile() async => testMockPickedChatFile;

Future<
    ({
      String fileName,
      String contentType,
      String dataBase64,
      String nativeOcrText,
    })?> pickPlatformReportPhoto({bool preferCamera = false}) async {
  if (testMockPickedReportPhoto != null) return testMockPickedReportPhoto;
  if (testMockPickedChatFile != null) {
    final f = testMockPickedChatFile!;
    return (
      fileName: f.fileName,
      contentType: f.contentType,
      dataBase64: f.dataBase64,
      nativeOcrText: '',
    );
  }
  return null;
}

Future<List<({String fileName, String contentType, String dataBase64})>>
    pickPlatformChatFiles() async {
  if (testMockPickedChatFiles != null) return testMockPickedChatFiles!;
  if (testMockPickedChatFile != null) return [testMockPickedChatFile!];
  return const [];
}

bool downloadChatAttachmentUrl(String url, {String fileName = ''}) {
  final sep = url.contains('?') ? '&' : '?';
  return openExternalUrl('$url${sep}download=1');
}

String resolveWebAwareBaseUrl(String configured) {
  final clean = configured.trim().replaceAll(RegExp(r'/+$'), '');
  return clean.isEmpty
      ? 'https://nori-api-server.onrender.com/api/v1'
      : clean;
}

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
