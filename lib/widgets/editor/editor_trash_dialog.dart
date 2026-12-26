// 编辑器回收站：本作品内删掉的 章节 / 卷 / 卡片 可以在这里恢复。
import 'package:flutter/material.dart';

import '../../data/editor_repository.dart';
import '../../data/editor_trash.dart';
import '../../theme/app_theme.dart';

class EditorTrashDialog extends StatefulWidget {
  final String bookDir;

  /// 恢复 / 删除后通知外面刷新编辑界面
  final VoidCallback? onChanged;

  const EditorTrashDialog({super.key, required this.bookDir, this.onChanged});

  @override
  State<EditorTrashDialog> createState() => _EditorTrashDialogState();
}

class _EditorTrashDialogState extends State<EditorTrashDialog> {
  List<EditorTrashItem> _items = const [];
  String _filter = 'all'; // all / chapter / volume / card
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await EditorTrashStore.load(widget.bookDir);
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  List<EditorTrashItem> get _shown {
    final q = _query.trim();
    return [
      for (final i in _items)
        if ((_filter == 'all' || i.kind == _filter) &&
            (q.isEmpty ||
                i.name.contains(q) ||
                i.detail.contains(q) ||
                i.kindLabel.contains(q)))
          i,
    ];
  }

  Future<void> _restore(EditorTrashItem item) async {
    final ok = EditorRepository.i.restoreTrashItem(item);
    if (ok) {
      await EditorTrashStore.remove(widget.bookDir, item.id);
      widget.onChanged?.call();
    }
    if (!mounted) return;
    _toast(ok ? '已恢复「${item.name}」' : '恢复失败：「${item.name}」');
    await _load();
  }

  Future<void> _deleteForever(EditorTrashItem item) async {
    final sure = await _confirm('彻底删除', '「${item.name}」会被永久删除，无法恢复。确定吗？');
    if (sure != true) return;
    await EditorTrashStore.remove(widget.bookDir, item.id);
    if (!mounted) return;
    await _load();
  }

  Future<void> _clear() async {
    final sure = await _confirm('清空回收站', '回收站里的所有章节 / 卷 / 卡片都会被永久删除，无法恢复。');
    if (sure != true) return;
    await EditorTrashStore.clear(widget.bookDir);
    if (!mounted) return;
    _toast('回收站已清空');
    await _load();
  }

  Future<bool?> _confirm(String title, String content) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _fmt(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.month}月${t.day}日 ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 620),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 12, 6),
            child: Row(children: [
              const Expanded(
                child: Text('回收站',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
              ),
              Text('${_items.length} 项', style: const TextStyle(fontSize: 12, color: AppColors.outline)),
              TextButton(
                onPressed: _items.isEmpty ? null : _clear,
                child: const Text('清空'),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 20),
                splashRadius: 16,
                color: AppColors.outline,
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 10),
            child: Row(children: [
              _chip('全部', 'all'),
              const SizedBox(width: 6),
              _chip('章节', 'chapter'),
              const SizedBox(width: 6),
              _chip('卷', 'volume'),
              const SizedBox(width: 6),
              _chip('卡片', 'card'),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: '在回收站里找…',
                      hintStyle: const TextStyle(fontSize: 13, color: AppColors.outline),
                      prefixIcon: const Icon(Icons.search, size: 16, color: AppColors.outline),
                      prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surfaceContainerLow,
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          const Divider(height: 1, color: AppColors.outlineVariant),
          Flexible(
            child: _loading
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : shown.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: Text(
                            _items.isEmpty ? '这里空空的\n删掉章节 / 卷 / 卡片时会先存一份' : '没有找到',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13, height: 1.6, color: AppColors.outline),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemCount: shown.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, indent: 24, endIndent: 24, color: AppColors.outlineVariant),
                        itemBuilder: (_, i) => _row(shown[i]),
                      ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 10, 24, 16),
            child: Text('只显示本作品里删掉的内容；图片、txt 等文件请去文件界面。',
                style: TextStyle(fontSize: 12, color: AppColors.outline)),
          ),
        ]),
      ),
    );
  }

  Widget _chip(String label, String value) {
    final active = _filter == value;
    return GestureDetector(
      onTap: () => setState(() => _filter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(label,
            style: TextStyle(fontSize: 12, color: active ? Colors.white : AppColors.onSurfaceVariant)),
      ),
    );
  }

  Widget _row(EditorTrashItem item) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 16, 10),
      child: Row(children: [
        Icon(
          switch (item.kind) {
            'chapter' => Icons.article_outlined,
            'volume' => Icons.library_books_outlined,
            _ => Icons.style_outlined,
          },
          size: 18,
          color: AppColors.primary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('${item.kindLabel} · ${item.detail} · ${_fmt(item.deletedAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.outline)),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: () => _restore(item),
          child: const Text('恢复', style: TextStyle(fontSize: 13)),
        ),
        TextButton(
          onPressed: () => _deleteForever(item),
          child: const Text('彻底删除', style: TextStyle(fontSize: 13, color: AppColors.error)),
        ),
      ]),
    );
  }
}
