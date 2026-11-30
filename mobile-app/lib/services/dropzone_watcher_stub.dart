typedef DropzoneFileCallback = void Function(String fileName, String content);

class PlatformDropzoneWatcher {
  String get defaultDropzonePath => 'Browser File Picker';
  bool get supportsDirectoryWatch => false;

  Future<void> startWatching(
    String folderPath,
    DropzoneFileCallback onCsvDropped,
  ) async {
    // Web uses browser file_picker for CSV ingestion.
  }

  void dispose() {}
}
