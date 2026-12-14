import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';

/// Sleek dark Prototype Quick-Switch Bar (`#0F172A`, height ~36px)
/// allowing direct jump between all 7 Driver screens (`SCR_DRV_001..007`),
/// language switching (`VI` / `JA` / `EN`), and Reset Demo Data.
class NoriProtoBar extends StatelessWidget {
  const NoriProtoBar({
    super.key,
    required this.store,
    required this.onOpenScreenHub,
  });

  final DriverStore store;
  final VoidCallback onOpenScreenHub;

  @override
  Widget build(BuildContext context) {
    final curId = store.currentScreenId;
    final lang = store.lang;

    return Container(
      height: 36,
      width: double.infinity,
      color: NoriColors.protoBar,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          InkWell(
            onTap: onOpenScreenHub,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: NoriColors.teal,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '🚘 ',
                    style: TextStyle(fontSize: 11),
                  ),
                  Text(
                    curId,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: store.apiOnline
                ? 'Connected to NORI Cloud API (nori-api-server.onrender.com)'
                : 'Local Offline Mode',
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: store.apiOnline
                    ? const Color(0xFF22C55E)
                    : const Color(0xFF64748B),
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: NoriI18n.driverScreens.map((scr) {
                  final active = scr.id == curId;
                  return Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      key: ValueKey('proto_jump_${scr.id}'),
                      onTap: () => store.navigateTo(scr.id),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0x382DD4BF)
                              : const Color(0x1AFFFFFF),
                          borderRadius: BorderRadius.circular(10),
                          border: active
                              ? Border.all(
                                  color: const Color(0xFF2DD4BF),
                                  width: 1,
                                )
                              : null,
                        ),
                        child: Text(
                          scr.shortNum,
                          style: TextStyle(
                            color: active
                                ? Colors.white
                                : const Color(0xFFCBD5E1),
                            fontSize: 11,
                            fontWeight:
                                active ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            key: const ValueKey('proto_lang_btn'),
            onTap: store.cycleLang,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0x26FFFFFF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0x47FFFFFF)),
              ),
              child: Text(
                '${lang.flag} ${lang.shortLabel}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Tooltip(
            message: store.bi(
              'Reset dữ liệu mẫu',
              'デモデータ初期化',
              'Reset Demo Data',
            ),
            child: InkWell(
              key: const ValueKey('proto_reset_btn'),
              onTap: store.resetDemoData,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.refresh_rounded,
                  size: 14,
                  color: Color(0xFFE2E8F0),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Modal bottom sheet listing all 7 Driver screens (`SCR_DRV_001` .. `SCR_DRV_007`)
/// with their SCR IDs, localized titles, and subtitles.
void showDriverScreenHubModal(BuildContext context, DriverStore store) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) {
      return AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final lang = store.lang;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: NoriColors.inputBorder,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: NoriColors.driverHeaderGradient,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'N',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.bi(
                                'Danh mục 7 Màn hình App Tài xế',
                                '運転手アプリ 全7画面一覧',
                                'NORI Driver App — All 7 Screens',
                              ),
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.text,
                              ),
                            ),
                            Text(
                              store.bi(
                                'Bấm để chuyển nhanh giữa các màn hình & kịch bản',
                                'タップして各画面へ直接ジャンプ',
                                'Tap any screen ID to jump immediately',
                              ),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: NoriColors.textSub,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          store.resetDemoData();
                          Navigator.of(sheetCtx).pop();
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(
                          store.bi('Reset', '初期化', 'Reset'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: NoriI18n.driverScreens.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final scr = NoriI18n.driverScreens[index];
                        final active = scr.id == store.currentScreenId;
                        return InkWell(
                          onTap: () {
                            store.navigateTo(scr.id);
                            Navigator.of(sheetCtx).pop();
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? NoriColors.tealLight
                                  : NoriColors.phoneBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: active
                                    ? NoriColors.teal
                                    : NoriColors.border,
                                width: active ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? NoriColors.teal
                                        : (scr.isAuth
                                            ? NoriColors.surfaceMuted
                                            : NoriColors.tealBadgeBg),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    scr.id,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: active
                                          ? Colors.white
                                          : (scr.isAuth
                                              ? NoriColors.textSecondary
                                              : NoriColors.tealDark),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        scr.title(lang),
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: NoriColors.text,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        scr.subtitle(lang),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: NoriColors.textSub,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  active
                                      ? Icons.check_circle_rounded
                                      : Icons.chevron_right_rounded,
                                  size: 18,
                                  color: active
                                      ? NoriColors.teal
                                      : NoriColors.textSub,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
