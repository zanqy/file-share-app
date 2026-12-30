import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/model.dart';
import '../core/progress.dart';
import '../core/protocol.dart';
import 'transferTransport.dart';

class TransferException implements Exception {
  const TransferException(this.message);
  final String message;

  @override
  String toString() => 'TransferException: $message';
}

class TransferEngine {
  TransferEngine({this.chunkSize = 64 * 1024, this.ackTimeout = const Duration(seconds: 30)});

  final int chunkSize;
  final Duration ackTimeout;

  /// Sends every item in [plan] sequentially over [channel].
  ///
  /// Progress is driven only by `fileAck` frames confirmed by the receiver.
  Future<void> sendPlan(
    TransferPlan plan,
    TransferChannel channel, {
    String? senderId,
    String? senderName,
    Duration handshakeTimeout = const Duration(seconds: 60),
    void Function(TransferProgress progress)? onProgress,
  }) async {
    plan.validate();
    final sub = _SenderAckState();
    final subscription = channel.messages.listen(
      sub.onMessage,
      onDone: sub.onDone,
      onError: sub.onError,
    );
    try {
      if (senderId != null && senderId.isNotEmpty) {
        final hello = utf8.encode(
          jsonEncode({'id': senderId, 'name': senderName ?? senderId}),
        );
        await channel.send(MessageKind.hello, hello);
        final accepted = await sub.waitForHandshake(handshakeTimeout);
        if (!accepted) {
          throw const TransferException('Pengiriman ditolak oleh penerima');
        }
      }
      for (final item in plan.items) {
        if (item.type == ItemType.text) {
          final payload = utf8.encode(
            jsonEncode({'id': item.id, 'name': item.name, 'text': item.text}),
          );
          await channel.send(MessageKind.textRequest, payload);
          continue;
        }
        final total = item.sizeBytes!;
        final tracker = ProgressTracker(totalBytes: total);
        sub.begin(total, tracker, onProgress);
        final meta = utf8.encode(
          jsonEncode({
            'name': item.name,
            'mimeType': mimeTypeForName(item.name),
            'sizeBytes': total,
          }),
        );
        await channel.send(MessageKind.fileMeta, meta);

        final file = _fileForUri(item.uri!);
        if (!await file.exists()) {
          throw TransferException('File sumber tidak ditemukan: ${item.name}');
        }
        final raf = await file.open();
        var sent = 0;
        try {
          while (sent < total) {
            final chunk = await raf.read(chunkSize);
            if (chunk.isEmpty) break;
            await channel.send(MessageKind.fileChunk, chunk);
            sent += chunk.length;
            if (sent > total) {
              throw TransferException('Ukuran file sumber melebihi metadata: ${item.name}');
            }
          }
        } finally {
          await raf.close();
        }
        if (sent != total) {
          throw TransferException('File sumber lebih pendek dari metadata: ${item.name}');
        }
        await sub.waitForTotal(total, ackTimeout);
        await channel.sendEnd();
        final progress = tracker.current();
        onProgress?.call(progress);
      }
    } on TransferException {
      rethrow;
    } catch (error) {
      throw TransferException('Transfer gagal: $error');
    } finally {
      await subscription.cancel();
    }
  }

  /// Receives items until [channel] closes, writing file payloads into [outDir].
  ///
  /// Partial files are kept as `.part` and removed if the transfer breaks
  /// before `fileEnd`, so a truncated file is never exposed.
  Future<List<ShareItem>> receivePlan(
    TransferChannel channel, {
    required Directory outDir,
    void Function(TransferProgress progress)? onProgress,
    Future<bool> Function(String senderId, String senderName)? onAccept,
  }) async {
    await outDir.create(recursive: true);
    final items = <ShareItem>[];
    _ReceivingFile? current;
    Object? failure;
    String? senderId;
    String? senderName;

    Future<void> fail(Object error) async {
      failure ??= error;
      if (current != null) {
        await _discard(current!);
        current = null;
      }
    }

    try {
      await for (final message in channel.messages) {
        switch (message.header.kind) {
          case MessageKind.hello:
            Map<String, dynamic> hello = const {};
            try {
              hello = jsonDecode(utf8.decode(message.payload)) as Map<String, dynamic>;
            } catch (_) {}
            senderId = hello['id'] as String?;
            senderName = hello['name'] as String? ?? senderId;
            var accepted = true;
            if (onAccept != null) {
              try {
                accepted = await onAccept(senderId ?? '', senderName ?? '');
              } catch (_) {
                accepted = false;
              }
            }
            if (!accepted) {
              await channel.send(
                MessageKind.reject,
                utf8.encode(jsonEncode({'reason': 'ditolak'})),
              );
              throw const TransferException('Pengiriman ditolak oleh penerima');
            }
            await channel.send(
              MessageKind.accept,
              utf8.encode(jsonEncode({'accepted': true})),
            );
            break;
          case MessageKind.accept:
          case MessageKind.reject:
            // Only meaningful for the sender during handshake.
            break;
          case MessageKind.fileAck:
            // Acks are only meaningful for the sender; ignore them here.
            break;
          case MessageKind.fileMeta:
            if (current != null) {
              await fail(const TransferException('fileMeta ganda tanpa fileEnd'));
              break;
            }
            final meta = jsonDecode(utf8.decode(message.payload)) as Map<String, dynamic>;
            final name = meta['name'] as String;
            final sizeBytes = meta['sizeBytes'] as int;
            final mimeType = meta['mimeType'] as String? ?? 'application/octet-stream';
            final safeName = _safeFileName(name);
            final partFile = File('${outDir.path}/$safeName.part');
            final sink = partFile.openWrite();
            current = _ReceivingFile(
              name: safeName,
              mimeType: mimeType,
              sizeBytes: sizeBytes,
              partFile: partFile,
              sink: sink,
            );
            break;
          case MessageKind.fileChunk:
            final active = current;
            if (active == null) {
              await fail(const TransferException('fileChunk tanpa fileMeta'));
              break;
            }
            active.sink.add(message.payload);
            active.received += message.payload.length;
            if (active.received > active.sizeBytes) {
              await fail(const TransferException('Data melebihi ukuran metadata'));
              break;
            }
            await channel.send(
              MessageKind.fileAck,
              encodeFileAckPayload(FileAckPayload(receivedBytes: active.received)),
            );
            onProgress?.call(
              TransferProgress(
                totalBytes: active.sizeBytes,
                receivedBytes: active.received,
              ),
            );
            break;
          case MessageKind.fileEnd:
            final active = current;
            if (active == null) {
              await fail(const TransferException('fileEnd tanpa fileMeta'));
              break;
            }
            await active.sink.close();
            if (active.received != active.sizeBytes) {
              try {
                if (await active.partFile.exists()) await active.partFile.delete();
              } catch (_) {}
              current = null;
              await fail(
                TransferException(
                  'Transfer tidak lengkap: ${active.received}/${active.sizeBytes} byte',
                ),
              );
              break;
            }
            final finalFile = await _uniqueFile(outDir, active.name);
            await active.partFile.rename(finalFile.path);
            items.add(
              ShareItem(
                id: '${DateTime.now().microsecondsSinceEpoch}-${items.length}',
                name: finalFile.uri.pathSegments.last,
                type: itemTypeForMime(active.mimeType),
                sizeBytes: active.sizeBytes,
                uri: finalFile.uri,
                senderDeviceId: senderId,
                senderName: senderName,
              ),
            );
            current = null;
            break;
          case MessageKind.textRequest:
            final data = jsonDecode(utf8.decode(message.payload)) as Map<String, dynamic>;
            final name = data['name'] as String? ?? 'pesan.txt';
            final text = data['text'] as String? ?? '';
            items.add(
              ShareItem(
                id: data['id'] as String? ?? '${DateTime.now().microsecondsSinceEpoch}-${items.length}',
                name: _safeFileName(name),
                type: ItemType.text,
                text: text,
                senderDeviceId: senderId,
                senderName: senderName,
              ),
            );
            break;
          case MessageKind.textDeliver:
            break;
        }
      }
      if (current != null) {
        final active = current!;
        current = null;
        await _discard(active);
        await fail(
          TransferException(
            'Transfer terputus: ${active.received}/${active.sizeBytes} byte',
          ),
        );
      }
    } on TransferException catch (error) {
      await fail(error);
    } finally {
      if (current != null) {
        await _discard(current!);
        current = null;
      }
    }
    if (failure != null) {
      throw failure!;
    }
    return items;
  }

  Future<void> _discard(_ReceivingFile active) async {
    try {
      await active.sink.close();
    } catch (_) {}
    try {
      if (await active.partFile.exists()) await active.partFile.delete();
    } catch (_) {}
  }

  File _fileForUri(Uri uri) {
    if (uri.scheme == 'file') return File.fromUri(uri);
    if (uri.scheme.isEmpty) return File(uri.path);
    return File(uri.toFilePath());
  }
}

class _ReceivingFile {
  _ReceivingFile({
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.partFile,
    required this.sink,
  });

  final String name;
  final String mimeType;
  final int sizeBytes;
  final File partFile;
  final IOSink sink;
  int received = 0;
}

class _SenderAckState {
  int total = 0;
  int lastAck = -1;
  ProgressTracker? tracker;
  void Function(TransferProgress)? onProgress;
  Completer<void>? done;
  Object? error;
  final Completer<bool> _handshake = Completer<bool>();

  Future<bool> waitForHandshake(Duration timeout) async {
    try {
      return await _handshake.future.timeout(timeout);
    } on TimeoutException {
      throw const TransferException('Penerima tidak merespons konfirmasi');
    }
  }

  void begin(int itemTotal, ProgressTracker itemTracker, void Function(TransferProgress)? cb) {
    total = itemTotal;
    lastAck = -1;
    tracker = itemTracker;
    onProgress = cb;
    done = Completer<void>();
    error = null;
  }

  void onMessage(ProtocolMessage message) {
    if (message.header.kind == MessageKind.accept) {
      if (!_handshake.isCompleted) _handshake.complete(true);
      return;
    }
    if (message.header.kind == MessageKind.reject) {
      if (!_handshake.isCompleted) _handshake.complete(false);
      return;
    }
    if (message.header.kind != MessageKind.fileAck) return;
    final activeDone = done;
    if (activeDone == null || activeDone.isCompleted) return;
    final ack = decodeFileAckPayload(message.payload);
    if (ack.receivedBytes < 0 || ack.receivedBytes > total || ack.receivedBytes < lastAck) {
      error = TransferException(
        'fileAck tidak valid: ${ack.receivedBytes} dari total $total',
      );
      activeDone.complete();
      return;
    }
    lastAck = ack.receivedBytes;
    tracker?.record(ack.receivedBytes, DateTime.now());
    onProgress?.call(tracker!.current());
    if (ack.receivedBytes == total) {
      activeDone.complete();
    }
  }

  void onDone() {
    if (!_handshake.isCompleted) _handshake.complete(false);
    final activeDone = done;
    if (activeDone != null && !activeDone.isCompleted) {
      error ??= const TransferException('Koneksi ditutup sebelum konfirmasi penerima');
      activeDone.complete();
    }
  }

  void onError(Object error, StackTrace stack) {
    if (!_handshake.isCompleted) _handshake.complete(false);
    final activeDone = done;
    if (activeDone != null && !activeDone.isCompleted) {
      this.error ??= TransferException('Kanal error: $error');
      activeDone.complete();
    }
  }

  Future<void> waitForTotal(int expected, Duration timeout) async {
    final completer = done;
    if (completer == null) {
      throw const TransferException('Tidak ada fileAck yang ditunggu');
    }
    if (error != null) {
      throw error!;
    }
    try {
      await completer.future.timeout(timeout);
    } on TimeoutException {
      throw TransferException('Menunggu konfirmasi penerima terlalu lama ($expected byte)');
    }
    if (error != null) throw error!;
  }
}

String _safeFileName(String name) {
  final base = name.split('/').last.split('\\').last.trim();
  if (base.isEmpty || base == '.' || base == '..') {
    throw const TransferException('Nama file tidak aman');
  }
  return base;
}

Future<File> _uniqueFile(Directory dir, String name) async {
  var candidate = File('${dir.path}/$name');
  if (!await candidate.exists()) return candidate;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var i = 1;
  while (await candidate.exists()) {
    candidate = File('${dir.path}/$stem ($i)$ext');
    i++;
  }
  return candidate;
}

String mimeTypeForName(String name) {
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  final ext = dot >= 0 ? lower.substring(dot + 1) : '';
  switch (ext) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'png':
      return 'image/png';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'mp4':
      return 'video/mp4';
    case 'mkv':
      return 'video/x-matroska';
    case 'webm':
      return 'video/webm';
    case 'mp3':
      return 'audio/mpeg';
    case 'wav':
      return 'audio/wav';
    case 'ogg':
      return 'audio/ogg';
    case 'm4a':
      return 'audio/mp4';
    case 'txt':
      return 'text/plain';
    default:
      return 'application/octet-stream';
  }
}

ItemType itemTypeForMime(String mimeType) {
  if (mimeType.startsWith('image/')) return ItemType.image;
  if (mimeType.startsWith('video/')) return ItemType.video;
  if (mimeType.startsWith('audio/')) return ItemType.music;
  if (mimeType.startsWith('text/')) return ItemType.text;
  return ItemType.file;
}
