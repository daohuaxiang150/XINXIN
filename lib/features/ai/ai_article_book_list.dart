import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ai/ai_article_parser.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/models/ai_article.dart';
import '../../data/repositories/ai_article_repository.dart';
import 'ai_reader_page.dart';

class AiArticleBookList extends ConsumerStatefulWidget {
  const AiArticleBookList({super.key, this.repository});

  final AiArticleRepository? repository;

  @override
  ConsumerState<AiArticleBookList> createState() => _AiArticleBookListState();
}

class _AiArticleBookListState extends ConsumerState<AiArticleBookList> {
  late final AiArticleRepository _repository =
      widget.repository ?? AiArticleRepository();
  List<AiArticle> _articles = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final articles = await _repository.list();
      if (!mounted) return;
      setState(() {
        _articles = articles;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _open(AiArticle article) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiReaderPage.saved(article: article),
      ),
    );
  }

  Future<void> _share(AiArticle article) async {
    await SharePlus.instance.share(
      ShareParams(text: article.plainText, subject: article.title),
    );
  }

  Future<void> _delete(AiArticle article) async {
    final id = article.id;
    if (id == null) return;
    final confirmed = await showFluidGlassDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final p = dialogContext.palette;
        return Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '删除这篇文章？',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '「${article.title}」将从本地文章本永久删除，无法恢复。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: Text(
                      '取消',
                      style: TextStyle(color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: Text(
                      '删除',
                      style: TextStyle(
                        color: p.again,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (confirmed != true) return;
    await _repository.delete(id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: p.primaryGlow,
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '文章本读取失败',
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
            const SizedBox(height: 10),
            FluidPressable(
              pressedScale: 0.94,
              onTap: _load,
              child: MomoPill(
                label: '重试',
                color: p.primaryGlow,
                background: p.primarySoft,
                borderColor: p.primaryBorder,
                fontSize: 11,
              ),
            ),
          ],
        ),
      );
    }
    if (_articles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  color: p.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.bookOpen,
                  size: 28,
                  color: p.primaryGlow,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '还没有 AI 短文',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                '去「生成新短文」用今天背过的词写一篇吧',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
      itemCount: _articles.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final article = _articles[index];
        final excerpt = article.paragraphs.isEmpty
            ? ''
            : AiArticleParser.tokenize(
                article.paragraphs.first.en,
              ).map((token) => token.text).join();
        return SquircleCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          onTap: () => _open(article),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      article.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FluidPressable(
                    pressedScale: 0.88,
                    haptic: FluidHaptic.selection,
                    minHitSize: 34,
                    onTap: () => _share(article),
                    child: Icon(
                      LucideIcons.share2,
                      size: 16,
                      color: p.textFaint,
                    ),
                  ),
                  FluidPressable(
                    pressedScale: 0.88,
                    haptic: FluidHaptic.selection,
                    minHitSize: 34,
                    onTap: () => _delete(article),
                    child: Icon(
                      LucideIcons.trash2,
                      size: 16,
                      color: p.textFaint,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '${article.dateLabel} · ${article.styleLabel} · ${article.length.label}',
                style: TextStyle(fontSize: 10.5, color: p.textFaint),
              ),
              if (excerpt.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  excerpt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: p.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 9),
              Row(
                children: [
                  MomoPill(
                    label:
                        '已涵盖 ${article.coveredCount}/${article.targetCount} 词',
                    color: p.primaryGlow,
                    background: p.primarySoft,
                    borderColor: p.primaryBorder,
                    fontSize: 9.5,
                  ),
                  const Spacer(),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: p.textFaint,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}