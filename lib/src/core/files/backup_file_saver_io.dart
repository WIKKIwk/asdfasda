import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'backup_file_saver_types.dart';

Future<SavedBackupFile> saveBackupStream({
  required Stream<List<int>> stream,
  required String filename,
  required int contentLength,
  BackupProgressCallback? onProgress,
}) async {
  final documents = await getApplicationDocumentsDirectory();
  final directory = Directory('${documents.path}/Backups');
  await directory.create(recursive: true);
  final (safeName, temporary, target) =
      await _reserveBackupFile(directory, _safeFilename(filename));
  var received = 0;
  var lastPercent = -1;
  try {
    // Pipe respects disk backpressure and closes the file on completion.
    // The file consumer already closes it on stream errors.
    await stream.map((chunk) {
      received += chunk.length;
      if (contentLength > 0) {
        if (received > contentLength) {
          throw StateError('Backup download exceeds expected size');
        }
        final percent = received * 100 ~/ contentLength;
        if (percent != lastPercent && percent < 100) {
          lastPercent = percent;
          onProgress?.call(received, contentLength);
        }
      }
      return chunk;
    }).pipe(temporary.openWrite(mode: FileMode.writeOnly));
    if (contentLength > 0 && received != contentLength) {
      throw StateError('Backup download size mismatch');
    }
    // Rename on the same filesystem only after all integrity checks succeed.
    await temporary.rename(target.path);
  } catch (_) {
    if (await temporary.exists()) {
      await temporary.delete();
    }
    rethrow;
  }
  onProgress?.call(received, contentLength);
  return SavedBackupFile(filename: safeName, path: target.path);
}

// The server reuses the database name across snapshots. Reserve a private
// writer slot without replacing a previous download or another active stream.
Future<(String, File, File)> _reserveBackupFile(
  Directory directory,
  String name,
) async {
  for (var copy = 1;; copy++) {
    final candidate = copy == 1 ? name : '$copy-$name';
    final target = File('${directory.path}/$candidate');
    final temporary = File('${target.path}.part');
    if (await target.exists()) continue;
    try {
      await temporary.create(exclusive: true);
    } on PathExistsException {
      continue;
    }
    // Another download could have renamed its file just before our create.
    if (!await target.exists()) return (candidate, temporary, target);
    await temporary.delete();
  }
}

String _safeFilename(String value) {
  final cleaned = value
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
      .replaceAll(RegExp(r'_+'), '_');
  return cleaned.isEmpty ? 'mini_rs_erp.dump' : cleaned;
}
