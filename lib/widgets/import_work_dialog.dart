// 导入向导：把外部 txt 导入成一部作品前，先给用户看一眼识别结果。
//
// 为什么要有这一步：章节识别是「猜」的，原文排版千奇百怪。
// 先预览、再确认，比导进去发现切错了再返工要好。
import 'package:flutter/material.dart';

import '../data/io_adapter.dart';
import '../data/txt_work.dart';
import '../theme/app_theme.dart';

/// 导入结果的两种切分方式。
enum ImportSplitMode { auto, singleChapter }

class ImportWorkDialog extends StatefulWidget {
  /// 要导入的文件（绝对路径），第一个 txt 会用来做预览。
  final List<String> paths;

  /// 目标目录（通常是作品根目录）。
  final String targetDir;

  /// 目标目录是不是作品根目录：只有在根目录，txt 才会变成一部作品。
  final bool targetIsBooksRoot;

  final void Function(ImportSplitMode mode) onConfirm;

  const ImportWorkDialog({
    super.key,
    required this.paths,
    required this.targetDir,
    required this.targetIsBooksRoot,
    required this.onConfirm,
  });

  @override
  State<ImportWorkDialog> createState() => _ImportWorkDialogState();
}

class _ImportWorkDialogState extends State<ImportWorkDialog> {
  ImportSplitMode _mode = ImportSplitMode.auto;
  bool _loading = true;
  String? _error;
  String _fileName = '';
  ParsedWork? _parsed;
  ParsedWork? _singleChapterParsed;
  List<String> _previewTitles = const [];

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  String _titleOf(String path) {
    final name = path.split(RegExp(r'[\\/]')).last;
    return name.toLowerCase().endsWith('.txt')
        ? name.substring(0, name.length - 4)
        : name;
  }

  Future<void> _prepare() async {
    final txt = widget.paths.firstWhere(
      (p) => p.toLowerCase().endsWith('.txt'),
      orElse: () => '',
    );
    if (txt.isEmpty) {
      setState(() {
        _loading = false;
        _error = '选中的文件里没有 txt，纯文本以外的格式暂时不支持解析';
      });
      return;
    }
    _fileName = txt.split(RegExp(r'[\\/]')).last;
    final raw = await readTextFileLenient(txt);
    if (!mounted) return;
    if (raw == null) {
      setState(() {
        _loading = false;
        _error = '读不出这个文件的内容';
      });
      return;
    }
    final title = _titleOf(txt);
    final auto = parseTxtWork(raw, title);
    setState(() {
      _loading = false;
      _parsed = auto;
      _singleChapterParsed = parseTxtWork(raw, title, forceSingleChapter: true);
      _previewTitles = [
        for (final v in auto.volumes)
          for (final c in v.chapters) c.title,
      ].take(12).toList();
    });
  }

  ParsedWork? get _current =>
      _mode == ImportSplitMode.auto ? _parsed : _singleChapterParsed;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('导入作品',
                  style: TextStyle(fontFamily: appFontFamily, fontSize: 20, fontWeight: FontWeight.w600)),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 20),
                splashRadius: 16,
                color: AppColors.outline,
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _error != null
                      ? Text(_error!, style: const TextStyle(fontSize: 14, color: AppColors.error))
                      : _buildPreview(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Row(children: [
              Expanded(
                child: Text(
                  widget.targetIsBooksRoot
                      ? '导入后直接成为一部作品；一修改就自动升级成作品文件夹'
                      : '当前文件夹不是作品根目录，导入后这里只是普通文件',
                  style: const TextStyle(fontSize: 12, color: AppColors.outline),
                ),
              ),
              const SizedBox(width: 12),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _loading || _error != null
                    ? null
                    : () {
                        widget.onConfirm(_mode);
                        Navigator.pop(context);
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                ),
                child: const Text('导入'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _buildPreview() {
    final parsed = _current;
    final chapters = parsed?.chapterCount ?? 0;
    final volumes = parsed?.volumes.length ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.onSurface)),
      const SizedBox(height: 4),
      Text('识别结果：$volumes 卷 · $chapters 章',
          style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
      const SizedBox(height: 16),
      const Text('切分方式',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
      const SizedBox(height: 8),
      _modeChip(ImportSplitMode.auto, '自动识别章节标题（推荐）'),
      const SizedBox(height: 6),
      _modeChip(ImportSplitMode.singleChapter, '整篇作为一章，不切分'),
      const SizedBox(height: 16),
      if (_mode == ImportSplitMode.auto && _previewTitles.isNotEmpty) ...[
        const Text('前几个章节',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final t in _previewTitles)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('· $t',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
              ),
            if (chapters > _previewTitles.length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('…… 共 $chapters 章',
                    style: const TextStyle(fontSize: 12, color: AppColors.outline)),
              ),
          ]),
        ),
      ],
    ]);
  }

  Widget _modeChip(ImportSplitMode mode, String label) {
    final selected = _mode == mode;
    return InkWell(
      onTap: () => setState(() => _mode = mode),
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.secondaryContainer.withAlpha(70) : AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(children: [
          Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              size: 18, color: selected ? AppColors.primary : AppColors.outline),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.primary : AppColors.onSurfaceVariant)),
          ),
        ]),
      ),
    );
  }
}
