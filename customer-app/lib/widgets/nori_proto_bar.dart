import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../screens/scr_cus_hub_sheet.dart';
import '../state/customer_store.dart';

/// Sleek, collapsible dark top Prototype Quick-Switch Bar (`#0F172A`, height ~36px)
/// allowing testers to open the 10-screen Hub, jump directly between
/// `SCR_CUS_001` .. `SCR_CUS_010`, switch language (`VI`/`JA`/`EN`), and Reset Demo Data.
class NoriProtoBar extends StatefulWidget {
  const NoriProtoBar({super.key});

  @override
  State<NoriProtoBar> createState() => _NoriProtoBarState();
}

class _NoriProtoBarState extends State<NoriProtoBar> {
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final current = store.currentScreen;

    if (_collapsed) {
      return Container(
        width: double.infinity,
        color: NoriTheme.protoBarBg,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => showCustomerHubSheet(context),
              child: Text(
                '🏠 ${current.code}',
                style: const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: () => setState(() => _collapsed = false),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                child: Icon(
                  Icons.expand_more_rounded,
                  size: 16,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      color: NoriTheme.protoBarBg,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        children: [
          // Hub Pill
          _ProtoPillButton(
            label: '🏠 Hub',
            isActive: false,
            onTap: () => showCustomerHubSheet(context),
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
          // Direct Screen Quick-Jump Dropdown
          Expanded(
            child: PopupMenuButton<CustomerScreenId>(
              tooltip: bi(lang, 'Chọn nhanh màn hình', '画面クイック切替',
                  'Quick Switch Screen'),
              onSelected: store.navigate,
              itemBuilder: (context) => CustomerScreenId.values.map((scr) {
                final selected = scr == current;
                return PopupMenuItem<CustomerScreenId>(
                  value: scr,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: selected
                              ? NoriTheme.primary
                              : NoriTheme.pillBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          scr.code,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: selected ? Colors.white : NoriTheme.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          scr.title(lang),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
              child: Container(
                height: 25,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: NoriTheme.primary.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        '${current.code} ▾',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // VI / JA / EN Quick Toggles
          Container(
            height: 25,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: AppLang.values.map((l) {
                final active = l == lang;
                return GestureDetector(
                  onTap: () => store.setLang(l),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: active ? NoriTheme.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      l.shortCode,
                      style: TextStyle(
                        color: active ? Colors.white : const Color(0xFFCBD5E1),
                        fontSize: 10.5,
                        fontWeight:
                            active ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(width: 6),
          // Reset Demo Data Icon/Pill
          _ProtoPillButton(
            label: '🔄',
            tooltip: bi(lang, 'Reset dữ liệu mẫu', 'デモデータ初期化',
                'Reset Demo Data'),
            onTap: store.resetDemoData,
          ),
          const SizedBox(width: 2),
          InkWell(
            onTap: () => setState(() => _collapsed = true),
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.all(3),
              child: Icon(
                Icons.expand_less_rounded,
                size: 16,
                color: Color(0xFF94A3B8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProtoPillButton extends StatelessWidget {
  const _ProtoPillButton({
    required this.label,
    required this.onTap,
    this.isActive = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback onTap;
  final bool isActive;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final pill = Material(
      color: isActive
          ? NoriTheme.primary
          : Colors.white.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 25,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: pill);
    }
    return pill;
  }
}
