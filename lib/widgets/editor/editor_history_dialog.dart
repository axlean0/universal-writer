// 编辑历史面板：只读列表（作者定的：不做搜索、不做回滚）。
import 'package:flutter/material.dart';

import '../../data/history_store.dart';
import '../../theme/app_theme.dart';

class EditorHistoryDialog extends StatelessWidget {
  final List<HistoryEntry> entries;

  const EditorHistoryDialog({super.key, required this.entries});

  String _fmt(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.month}月${t.day}日 ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        width: 520,
        constraints: const BoxConstraints(maxHeight: 560),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 16, 12),
            child: Row(children: [
              const Expanded(
                child: Text('编辑历史',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
              ),
              Text('最近 ${entries.length} 条',
                  style: const TextStyle(fontSize: 12, color: AppColors.outline)),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 20),
                splashRadius: 16,
                color: AppColors.outline,
              ),
            ]),
          ),
          const Divider(height: 1, color: AppColors.outlineVariant),
          Flexible(
            child: entries.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text('还没有编辑记录\n保存之后会自动记一笔',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, height: 1.6, color: AppColors.outline)),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 24, endIndent: 24, color: AppColors.outlineVariant),
                    itemBuilder: (_, i) => _row(entries[i]),
                  ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 10, 24, 16),
            child: Text('只记录，不回滚；更早的记录会自动丢弃，只保留最近 200 条。',
                style: TextStyle(fontSize: 12, color: AppColors.outline)),
          ),
        ]),
      ),
    );
  }

  Widget _row(HistoryEntry e) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: switch (e.type) {
              'body' => const Color(0xFFE8F1FF),
              'title' => const Color(0xFFFFF4E5),
              _ => const Color(0xFFEFEFEF),
            },
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(e.typeLabel,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: switch (e.type) {
                    'body' => const Color(0xFF2F6FED),
                    'title' => const Color(0xFFB26A00),
                    _ => AppColors.onSurfaceVariant,
                  })),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.chapterTitle.isEmpty ? '（未命名）' : e.chapterTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
            if (e.detail.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(e.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(_fmt(e.at), style: const TextStyle(fontSize: 12, color: AppColors.outline)),
          if (e.wordCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('${e.wordCount} 字', style: const TextStyle(fontSize: 11, color: AppColors.outline)),
            ),
        ]),
      ]),
    );
  }
}
