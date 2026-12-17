import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/ai_providers.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import 'ai_settings_page.dart';

class AiSettingsEntryCard extends ConsumerWidget {
  const AiSettingsEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final config = ref.watch(aiConfigProvider).asData?.value;
    final configured = config?.isConfigured ?? false;
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
        );
      },
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: p.primarySoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.primaryBorder, width: 0.5),
            ),
            child: Icon(LucideIcons.sparkles, size: 18, color: p.primaryGlow),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'AI 助手',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 7),
                    MomoPill(
                      label: configured ? '已配置' : '未配置',
                      color: configured ? p.primaryGlow : p.textSecondary,
                      background: configured ? p.primarySoft : p.insetFill,
                      borderColor: configured ? p.primaryBorder : p.outline,
                      fontSize: 9.5,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  configured
                      ? '${config!.displayModel} · 点击管理'
                      : '保持纯离线运行 · 点击配置',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: p.textFaint),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(LucideIcons.chevronRight, size: 18, color: p.textFaint),
        ],
      ),
    );
  }
}