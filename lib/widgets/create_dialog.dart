import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../data/import_bridge.dart';
import '../data/io_adapter.dart';
import '../models/book.dart';
import 'cover_crop_dialog.dart';
import 'group_picker.dart';

/// Dialog for creating a new work (book or article).
class CreateWorkDialog extends StatefulWidget {
  /// 带封面的创建回调：coverBytes 为 null 表示没选封面
  final Function(Book book, Uint8List? coverBytes) onCreate;

  /// 书架上已有的分组，供直接点选
  final List<String> existingGroups;

  const CreateWorkDialog({
    super.key,
    required this.onCreate,
    this.existingGroups = const [],
  });

  @override
  State<CreateWorkDialog> createState() => _CreateWorkDialogState();
}

class _CreateWorkDialogState extends State<CreateWorkDialog> {
  BookType _type = BookType.book;
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  String _selectedGroup = '未分类';

  /// 新选的封面（PNG 字节，裁剪后）
  Uint8List? _coverBytes;
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(12),
              blurRadius: 40,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Title bar
              Padding(
                padding:
                    const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '创建新作品',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: AppColors.onBackground,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 20),
                      splashRadius: 16,
                      color: AppColors.outline,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Type Toggle ──
                      const Text(
                        '作品类型',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _buildTypeChip('书籍', BookType.book,
                              Icons.menu_book),
                          const SizedBox(width: 12),
                          _buildTypeChip('文章', BookType.article,
                              Icons.article),
                        ],
                      ),
                      const SizedBox(height: 24),
                      // ── Cover (placeholder) ──
                      const Text(
                        '作品封面',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 120,
                        decoration: BoxDecoration(
                          color: _type == BookType.book
                              ? AppColors.primaryContainer.withAlpha(40)
                              : AppColors.tertiaryContainer.withAlpha(40),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(
                            color: AppColors.outlineVariant,
                            width: 2,
                            strokeAlign: BorderSide.strokeAlignInside,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_photo_alternate,
                              size: 32,
                              color: AppColors.outline,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '点击上传封面（可选）',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.outline,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _type == BookType.book ? '默认：书籍样式封面' : '默认：文章样式封面',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      // ── Name ──
                      const Text(
                        '作品名称',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _titleController,
                        maxLength: 30,
                        decoration: const InputDecoration(
                          hintText: '请输入作品名称',
                          counterText: '',
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return '作品名称不能为空';
                          }
                          if (v.trim().length > 30) {
                            return '名称不超过30个字符';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 20),
                      // ── Description ──
                      const Text(
                        '作品简介',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _descriptionController,
                        maxLength: 300,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          hintText: '简介（非必填，最多300字）',
                          contentPadding: EdgeInsets.all(12),
                        ),
                      ),
                      const SizedBox(height: 20),
                      // ── Cover ──
                      const Text(
                        '作品封面',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _coverPreview(),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Text('可以上传图片并框选裁剪；不上传就用默认样式，卡片尺寸不变。',
                                style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.outline)),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 4, children: [
                              OutlinedButton.icon(
                                onPressed: _pickCover,
                                icon: const Icon(Icons.image_outlined, size: 16),
                                label: Text(_coverBytes == null ? '选择图片' : '更换封面'),
                              ),
                              if (_coverBytes != null)
                                TextButton(
                                  onPressed: () => setState(() => _coverBytes = null),
                                  child: const Text('移除'),
                                ),
                            ]),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 20),
                      // ── Group ──
                      const Text(
                        '作品分组',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _groupField(),
                    ],
                  ),
                ),
              ),
              // ── Create Button ──
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: _handleCreate,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('创建作品'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeChip(String label, BookType type, IconData icon) {
    final selected = _type == type;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _type = type),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: selected
                ? null
                : Border.all(color: AppColors.outlineVariant),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 28,
                color: selected ? Colors.white : AppColors.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : AppColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 作品分组：自由输入 + 点选已有分组。
  Widget _groupField() {
    return GroupPicker(
      initialValue: _selectedGroup,
      existingGroups: widget.existingGroups,
      onChanged: (v) => setState(() => _selectedGroup = v.trim().isEmpty ? '未分类' : v.trim()),
    );
  }

  Widget _coverPreview() {
    if (_coverBytes == null) {
      return Container(
        width: 80,
        height: 120,
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.outlineVariant),
        ),
        child: const Center(
          child: Text('默认', style: TextStyle(fontSize: 12, color: AppColors.outline)),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Image.memory(_coverBytes!, width: 80, height: 120, fit: BoxFit.cover),
    );
  }

  Future<void> _pickCover() async {
    final paths = await ImportBridge.pickFiles();
    if (paths.isEmpty || !mounted) return;
    final bytes = await readBinaryFile(paths.first);
    if (bytes == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('读不出这张图片')));
      }
      return;
    }
    if (!mounted) return;
    final cropped = await showDialog<Uint8List>(
      context: context,
      builder: (_) => CoverCropDialog(bytes: bytes),
    );
    if (cropped == null || !mounted) return;
    setState(() => _coverBytes = cropped);
  }

  void _handleCreate() {
    if (!_formKey.currentState!.validate()) return;

    final title = _titleController.text.trim();
    final group = _selectedGroup.trim().isEmpty ? '未分类' : _selectedGroup.trim();

    final now = DateTime.now();
    final book = Book(
      id: now.millisecondsSinceEpoch.toString(),
      title: title,
      description: _descriptionController.text.trim(),
      type: _type,
      wordCount: 0,
      group: group,
      createdAt: now,
      lastEditedAt: now,
    );

    widget.onCreate(book, _coverBytes);
    Navigator.of(context).pop();
  }
}