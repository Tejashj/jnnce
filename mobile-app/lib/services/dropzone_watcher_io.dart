import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

typedef DropzoneFileCallback = void Function(String fileName, String content);

class PlatformDropzoneWatcher {
  StreamSubscription<FileSystemEvent>? _sub;
  final Map<String, DateTime> _debounce = {};

  bool get supportsDirectoryWatch =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  String get defaultDropzonePath {
    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    return p.join(home, 'PharmaLead_Dropzone');
  }

  Future<void> startWatching(
    String folderPath,
    DropzoneFileCallback onCsvDropped,
  ) async {
    if (!supportsDirectoryWatch) return;
    await _sub?.cancel();

    final dir = Directory(folderPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    _sub = dir
        .watch(events: FileSystemEvent.create | FileSystemEvent.modify)
        .listen((event) async {
      if (!event.path.toLowerCase().endsWith('.csv')) return;
      final now = DateTime.now();
      final last = _debounce[event.path];
      if (last != null && now.difference(last).inMilliseconds < 800) {
        return;
      }
      _debounce[event.path] = now;

      try {
        await Future.delayed(const Duration(milliseconds: 250));
        final file = File(event.path);
        if (await file.exists()) {
          final text = await file.readAsString();
          onCsvDropped(p.basename(event.path), text);
        }
      } catch (_) {}
    });
  }

  Future<void> copySampleToDropzone(
    String folderPath,
    String fileName,
    String content,
  ) async {
    if (!supportsDirectoryWatch) return;
    final dir = Directory(folderPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(p.join(folderPath, fileName));
    await file.writeAsString(content);
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
  }
}
