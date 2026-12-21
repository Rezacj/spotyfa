import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';

/// File/folder paths passed to the Windows executable from Explorer.
final windowsStartupPathsProvider = Provider<List<String>>((ref) {
  return const [];
});

class WindowsLibraryScanState {
  final bool isScanning;
  final bool isImporting;
  final int processedFiles;
  final int songsFound;
  final String currentFile;
  final String? error;
  final int? lastCompletedSongCount;

  const WindowsLibraryScanState({
    this.isScanning = false,
    this.isImporting = false,
    this.processedFiles = 0,
    this.songsFound = 0,
    this.currentFile = '',
    this.error,
    this.lastCompletedSongCount,
  });

  WindowsLibraryScanState copyWith({
    bool? isScanning,
    bool? isImporting,
    int? processedFiles,
    int? songsFound,
    String? currentFile,
    String? error,
    bool clearError = false,
    int? lastCompletedSongCount,
  }) {
    return WindowsLibraryScanState(
      isScanning: isScanning ?? this.isScanning,
      isImporting: isImporting ?? this.isImporting,
      processedFiles: processedFiles ?? this.processedFiles,
      songsFound: songsFound ?? this.songsFound,
      currentFile: currentFile ?? this.currentFile,
      error: clearError ? null : (error ?? this.error),
      lastCompletedSongCount:
          lastCompletedSongCount ?? this.lastCompletedSongCount,
    );
  }
}

final windowsLibraryScanProvider =
    StateNotifierProvider<WindowsLibraryController, WindowsLibraryScanState>((
      ref,
    ) {
      return WindowsLibraryController(ref);
    });

class WindowsLibraryController extends StateNotifier<WindowsLibraryScanState> {
  final Ref _ref;

  WindowsLibraryController(this._ref) : super(const WindowsLibraryScanState());

  void _invalidateLibrary() {
    _ref.invalidate(songsListProvider);
    _ref.invalidate(albumsListProvider);
    _ref.invalidate(artistsListProvider);
    _ref.invalidate(favoriteSongsProvider);
    _ref.invalidate(recentlyPlayedSongsProvider);
  }

  Future<int> rescan({bool force = true}) async {
    if (state.isScanning || state.isImporting) return 0;
    state = const WindowsLibraryScanState(isScanning: true, currentFile: '');
    try {
      final repo = _ref.read(musicRepositoryProvider);
      final songs = await repo.syncDeviceSongs(
        force: force,
        onScanProgress: (progress) {
          if (!mounted) return;
          state = state.copyWith(
            processedFiles: progress.processedFiles,
            songsFound: progress.songsFound,
            currentFile: progress.currentFile,
          );
        },
      );
      _invalidateLibrary();
      if (!mounted) return songs.length;
      state = WindowsLibraryScanState(
        lastCompletedSongCount: songs.length,
        processedFiles: state.processedFiles,
        songsFound: songs.length,
        currentFile: '',
      );
      return songs.length;
    } catch (_) {
      if (!mounted) return 0;
      state = state.copyWith(isScanning: false, error: 'library_scan_failed');
      return 0;
    }
  }

  Future<int> importPaths(List<String> paths) async {
    if (paths.isEmpty || state.isImporting) return 0;
    state = const WindowsLibraryScanState(isImporting: true);
    try {
      final repo = _ref.read(musicRepositoryProvider);
      final imported = await repo.importWindowsPaths(paths);
      _invalidateLibrary();
      if (!mounted) return imported;
      state = state.copyWith(isImporting: false, clearError: true);
      return imported;
    } catch (_) {
      if (!mounted) return 0;
      state = state.copyWith(isImporting: false, error: 'import_failed');
      return 0;
    }
  }
}
