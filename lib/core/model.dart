enum ItemType { file, image, video, music, text }

class ShareItem {
  const ShareItem({
    required this.id,
    required this.name,
    required this.type,
    this.sizeBytes,
    this.uri,
    this.text,
    this.senderDeviceId,
    this.senderName,
  });

  final String id;
  final String name;
  final ItemType type;
  final int? sizeBytes;
  final Uri? uri;
  final String? text;

  /// Populated by the receiver from the sender's `hello` handshake.
  final String? senderDeviceId;
  final String? senderName;

  /// Rejects items that cannot be transferred safely.
  ///
  /// Throws [ArgumentError] on empty/unsafe names, empty text payloads, and
  /// missing/zero/negative sizes for non-text items.
  void validate() {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Nama item tidak boleh kosong');
    }
    if (name.contains('/') ||
        name.contains('\\') ||
        name.contains('\u0000') ||
        name == '.' ||
        name == '..') {
      throw ArgumentError('Nama item tidak aman: $name');
    }
    if (type == ItemType.text) {
      if (text == null || text!.trim().isEmpty) {
        throw ArgumentError('Isi teks tidak boleh kosong');
      }
      return;
    }
    if (sizeBytes == null || sizeBytes! <= 0) {
      throw ArgumentError('Ukuran item harus lebih dari 0');
    }
    if (uri == null) {
      throw ArgumentError('URI sumber wajib ada untuk item file');
    }
  }
}

class TransferPlan {
  const TransferPlan({required this.items, required this.targetDeviceId});

  final List<ShareItem> items;
  final String targetDeviceId;

  void validate() {
    if (targetDeviceId.trim().isEmpty) {
      throw ArgumentError('Perangkat tujuan tidak boleh kosong');
    }
    if (items.isEmpty) {
      throw ArgumentError('Daftar item tidak boleh kosong');
    }
    for (final item in items) {
      item.validate();
    }
  }
}
