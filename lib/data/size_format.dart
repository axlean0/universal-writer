// 作品占用空间显示：≥1GB 用 GB，≥1MB 用 MB，其余用 KB（作者确定的规则）。
String formatStorageSize(int bytes) {
  const kb = 1024.0;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  if (bytes <= 0) return '0 KB';
  final value = bytes / kb;
  if (value < 10) return '${value.toStringAsFixed(1)} KB';
  return '${value.round()} KB';
}