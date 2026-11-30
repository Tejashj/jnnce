typedef DropzoneFileCallback = void Function(String fileName, String content);

class PlatformDropzoneWatcher {
  String get defaultDropzonePath => 'Browser File Picker / Bundled Demo CSVs';
  bool get supportsDirectoryWatch => false;

  Future<void> startWatching(
    String folderPath,
    DropzoneFileCallback onCsvDropped,
  ) async {
    // Web uses file_picker & bundled CSV assets.
  }

  Future<void> copySampleToDropzone(
    String folderPath,
    String fileName,
    String content,
  ) async {}

  void dispose() {}
}
