import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const String kNoriDeviceMasterKvSlot = '_nori_kv_master_v1';
const String _kVaultPrefix = 'nkv:v1:';

bool shouldProtectLocalKvKey(String key) {
  if (key == kNoriDeviceMasterKvSlot) return false;
  return key.endsWith('_token') ||
      key.endsWith('_ident') ||
      key.endsWith('_phone') ||
      key.endsWith('_account_id') ||
      key.endsWith('_driver_id') ||
      key.endsWith('_login_day');
}

String generateDeviceMasterSecret() {
  final rng = Random.secure();
  final bytes = Uint8List.fromList(
    List<int>.generate(32, (_) => rng.nextInt(256)),
  );
  return base64UrlEncode(bytes).replaceAll('=', '');
}

List<int> _deriveSubKey(String masterSecret, String purpose) {
  final mac = Hmac(sha256, utf8.encode('nori:$masterSecret'));
  return mac.convert(utf8.encode(purpose)).bytes;
}

List<int> _buildKeystream(List<int> encKey, List<int> nonce, int length) {
  final out = <int>[];
  var blockIndex = 0;
  final hmac = Hmac(sha256, encKey);
  while (out.length < length) {
    final blockInput = <int>[
      ...nonce,
      (blockIndex >> 24) & 0xff,
      (blockIndex >> 16) & 0xff,
      (blockIndex >> 8) & 0xff,
      blockIndex & 0xff,
    ];
    out.addAll(hmac.convert(blockInput).bytes);
    blockIndex += 1;
  }
  return out.sublist(0, length);
}

bool _constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

String protectLocalKvValue({
  required String key,
  required String value,
  required String masterSecret,
}) {
  if (!shouldProtectLocalKvKey(key) ||
      value.isEmpty ||
      value.startsWith(_kVaultPrefix)) {
    return value;
  }
  final rng = Random.secure();
  final nonce = List<int>.generate(16, (_) => rng.nextInt(256));
  final encKey = _deriveSubKey(masterSecret, 'kv-enc-v1');
  final macKey = _deriveSubKey(masterSecret, 'kv-mac-v1');

  final plainBytes = utf8.encode(value);
  final stream = _buildKeystream(encKey, nonce, plainBytes.length);
  final cipherBytes = List<int>.generate(
    plainBytes.length,
    (i) => plainBytes[i] ^ stream[i],
  );

  final tagFull = Hmac(sha256, macKey)
      .convert(<int>[...utf8.encode(key), 0, ...nonce, ...cipherBytes])
      .bytes;
  final tag16 = tagFull.sublist(0, 16);

  final nB64 = base64UrlEncode(nonce).replaceAll('=', '');
  final cB64 = base64UrlEncode(cipherBytes).replaceAll('=', '');
  final tB64 = base64UrlEncode(tag16).replaceAll('=', '');
  return '$_kVaultPrefix$nB64:$cB64:$tB64';
}

String? unprotectLocalKvValue({
  required String key,
  required String? stored,
  required String masterSecret,
}) {
  if (stored == null || !stored.startsWith(_kVaultPrefix)) {
    return stored;
  }
  final parts = stored.substring(_kVaultPrefix.length).split(':');
  if (parts.length != 3) return null;
  try {
    final nonce = base64Url.decode(base64Url.normalize(parts[0]));
    final cipherBytes = base64Url.decode(base64Url.normalize(parts[1]));
    final tagBytes = base64Url.decode(base64Url.normalize(parts[2]));
    if (nonce.length != 16 || tagBytes.length != 16) return null;

    final encKey = _deriveSubKey(masterSecret, 'kv-enc-v1');
    final macKey = _deriveSubKey(masterSecret, 'kv-mac-v1');
    final expectedTag = Hmac(sha256, macKey)
        .convert(<int>[...utf8.encode(key), 0, ...nonce, ...cipherBytes])
        .bytes
        .sublist(0, 16);
    if (!_constantTimeEquals(tagBytes, expectedTag)) {
      return null;
    }

    final stream = _buildKeystream(encKey, nonce, cipherBytes.length);
    final plainBytes = List<int>.generate(
      cipherBytes.length,
      (i) => cipherBytes[i] ^ stream[i],
    );
    return utf8.decode(plainBytes);
  } catch (_) {
    return null;
  }
}
