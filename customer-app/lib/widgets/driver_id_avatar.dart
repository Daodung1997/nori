import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/driver.dart';
import '../services/nori_api_client.dart';
import 'nori_badge.dart';

/// Pure-Dart 3:4 ID Card Portrait Widget for recognizing the assigned NORI driver
/// in Customer App without any third-party image plugins.
class DriverIdAvatar extends StatelessWidget {
  const DriverIdAvatar({
    super.key,
    required this.avatarUrl,
    required this.driverName,
    this.width = 54,
    this.height = 72,
    this.borderRadius = 8,
    this.showZoomBadge = true,
    this.onTap,
  });

  final String avatarUrl;
  final String driverName;
  final double width;
  final double height;
  final double borderRadius;
  final bool showZoomBadge;
  final VoidCallback? onTap;

  static final Map<String, Uint8List> _decodedDataUrlCache =
      <String, Uint8List>{};

  static Uint8List? decodeDataUrlBytes(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (!trimmed.startsWith('data:image/')) return null;
    final cached = _decodedDataUrlCache[trimmed];
    if (cached != null) return cached;

    final commaIdx = trimmed.indexOf(',');
    if (commaIdx <= 0 || commaIdx >= trimmed.length - 1) return null;
    final meta = trimmed.substring(0, commaIdx).toLowerCase();
    if (!meta.contains(';base64') || meta.contains('svg')) return null;

    try {
      final cleaned =
          trimmed.substring(commaIdx + 1).replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(cleaned);
      if (bytes.isEmpty) return null;
      if (_decodedDataUrlCache.length >= 64) {
        _decodedDataUrlCache.remove(_decodedDataUrlCache.keys.first);
      }
      _decodedDataUrlCache[trimmed] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static String extractInitials(String rawName) {
    final parts = rawName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'TX';
    if (parts.length == 1) {
      final s = parts.first;
      return (s.length >= 2 ? s.substring(0, 2) : s).toUpperCase();
    }
    final first = parts.first;
    final last = parts.last;
    return '${first[0]}${last[0]}'.toUpperCase();
  }

  static String resolveAvatarHttpUrl(String raw) {
    final s = raw.trim();
    if (s.isEmpty || s.startsWith('data:image/')) return '';
    const envBase = String.fromEnvironment(
      'NORI_API_BASE',
      defaultValue: 'https://nori-api-server.onrender.com/api/v1',
    );
    final base = (envBase.isNotEmpty
            ? envBase
            : 'https://nori-api-server.onrender.com/api/v1')
        .replaceAll(RegExp(r'/+$'), '');
    final root =
        base.endsWith('/api/v1') ? base.substring(0, base.length - 7) : base;

    for (final marker in const [
      '/api/v1/drivers/avatars/',
      '/drivers/avatars/',
    ]) {
      final idx = s.indexOf(marker);
      if (idx >= 0) {
        final filePart = s.substring(idx + marker.length);
        return '$base/drivers/avatars/$filePart';
      }
    }

    if (s.startsWith('/api/v1/') || s.startsWith('/releases/')) {
      return '$root$s';
    }
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    return '';
  }

  static String _resolveHttpUrl(String raw) => resolveAvatarHttpUrl(raw);

  Widget _buildFallbackBadge() {
    final initials = extractInitials(driverName);
    final compact = width <= 30;
    return Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFDBEAFE), Color(0xFFEFF6FF)],
        ),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.badge_outlined,
            size: compact ? 11 : (width * 0.34).clamp(13.0, 24.0),
            color: const Color(0xFF2563EB),
          ),
          SizedBox(height: compact ? 1 : 2),
          Text(
            initials,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: compact ? 8.5 : (width * 0.24).clamp(10.0, 18.0),
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1E3A8A),
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final memBytes = decodeDataUrlBytes(avatarUrl);
    final httpUrl = memBytes == null ? _resolveHttpUrl(avatarUrl) : '';

    Widget inner;
    if (memBytes != null) {
      inner = Image.memory(
        memBytes,
        width: width,
        height: height,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildFallbackBadge(),
      );
    } else if (httpUrl.isNotEmpty && !NoriCustomerApiClient.isTestEnv) {
      inner = Image.network(
        httpUrl,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildFallbackBadge(),
      );
    } else {
      inner = _buildFallbackBadge();
    }

    Widget card = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: memBytes != null || httpUrl.isNotEmpty
              ? const Color(0xFF93C5FD)
              : const Color(0xFFBFDBFE),
          width: 1.4,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular((borderRadius - 1.2).clamp(2.0, 20.0)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            inner,
            if (onTap != null && showZoomBadge && width >= 36)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    color: const Color(0xCC0F172A),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.zoom_in_rounded,
                    size: 10.5,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: card,
      ),
    );
  }
}

/// Opens a clean, overflow-safe Driver ID Card Recognition modal so the passenger
/// can verify the driver's portrait photo, license, vehicle plate, and call directly.
Future<void> showDriverIdCardDialog({
  required BuildContext context,
  required AppLang lang,
  required String driverName,
  String driverId = '',
  String avatarUrl = '',
  String license = '',
  String rating = '4.9',
  List<String> langs = const <String>[],
  String vehicleLabel = '',
  String phone = '',
  Driver? driver,
  VoidCallback? onCallDriver,
}) {
  final effName = driverName.trim().isNotEmpty
      ? driverName.trim()
      : (driver?.name ?? '—');
  final effId = driverId.trim().isNotEmpty ? driverId.trim() : (driver?.id ?? '');
  final effAvatar = avatarUrl.trim().isNotEmpty
      ? avatarUrl.trim()
      : (driver?.avatarUrl ?? '');
  final effLicense =
      license.trim().isNotEmpty ? license.trim() : (driver?.license ?? '');
  final effRating =
      rating.trim().isNotEmpty ? rating.trim() : (driver?.rating ?? '4.9');
  final effLangs = langs.isNotEmpty ? langs : (driver?.langs ?? const <String>[]);
  final effPhone =
      phone.trim().isNotEmpty ? phone.trim() : (driver?.phone ?? '');
  final effExp = driver != null ? driver.expFor(lang).trim() : '';

  String langBadgeLabel(String code) {
    switch (code.toUpperCase()) {
      case 'VI':
        return '🇻🇳 VI';
      case 'JA':
        return '🇯🇵 JA';
      case 'EN':
        return '🇬🇧 EN';
      default:
        return code.toUpperCase();
    }
  }

  return showDialog<void>(
    context: context,
    builder: (dlgCtx) {
      return Dialog(
        key: const Key('dlg_cus_driver_id_card'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        bi(
                          lang,
                          '🪪 Thẻ Nhận diện Tài xế',
                          '🪪 担当運転手 身分証',
                          '🪪 Driver ID Card',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E3A8A),
                        ),
                      ),
                    ),
                    InkWell(
                      key: const Key('btn_close_driver_id_card'),
                      onTap: () => Navigator.of(dlgCtx).pop(),
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 19,
                          color: NoriTheme.textSub,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DriverIdAvatar(
                  key: const Key('img_dlg_driver_id_photo'),
                  avatarUrl: effAvatar,
                  driverName: effName,
                  width: 120,
                  height: 160,
                  borderRadius: 12,
                  showZoomBadge: false,
                ),
                const SizedBox(height: 12),
                Text(
                  effName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: NoriTheme.text,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (effId.isNotEmpty)
                      NoriBadge(label: effId, tone: NoriBadgeTone.info),
                    if (effLicense.isNotEmpty)
                      NoriBadge(
                        label:
                            '${bi(lang, 'Bằng', '免許', 'Lic')} $effLicense',
                        tone: NoriBadgeTone.neutral,
                      ),
                    NoriBadge(
                      label: '★$effRating',
                      tone: NoriBadgeTone.warn,
                    ),
                    for (final code in effLangs)
                      NoriBadge(
                        label: langBadgeLabel(code),
                        tone: NoriBadgeTone.teal,
                      ),
                  ],
                ),
                if (vehicleLabel.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      '🚘 ${vehicleLabel.trim()}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: NoriTheme.textBody,
                      ),
                    ),
                  ),
                ],
                if (effExp.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    effExp,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: NoriTheme.textSub,
                      height: 1.35,
                    ),
                  ),
                ],
                if (effPhone.isNotEmpty && onCallDriver != null) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 38,
                    child: ElevatedButton.icon(
                      key: const Key('btn_dlg_call_driver'),
                      onPressed: () {
                        Navigator.of(dlgCtx).pop();
                        onCallDriver();
                      },
                      icon: const Icon(Icons.phone_in_talk_rounded, size: 16),
                      label: Text(
                        '${bi(lang, 'Gọi tài xế', '電話する', 'Call')} ($effPhone)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NoriTheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
