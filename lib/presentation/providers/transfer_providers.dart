import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/data/datasources/local/local_transfer_service.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';

class TransferUiState {
  final bool isHosting;
  final bool isDiscovering;
  final List<DiscoveredPeerDevice> devices;
  final TransferProgressSnapshot progress;
  final IncomingTransferOffer? pendingIncomingOffer;
  final int? listeningPort;

  const TransferUiState({
    this.isHosting = false,
    this.isDiscovering = false,
    this.devices = const [],
    this.progress = const TransferProgressSnapshot(),
    this.pendingIncomingOffer,
    this.listeningPort,
  });

  TransferUiState copyWith({
    bool? isHosting,
    bool? isDiscovering,
    List<DiscoveredPeerDevice>? devices,
    TransferProgressSnapshot? progress,
    IncomingTransferOffer? pendingIncomingOffer,
    bool clearPendingOffer = false,
    int? listeningPort,
    bool clearListeningPort = false,
  }) {
    return TransferUiState(
      isHosting: isHosting ?? this.isHosting,
      isDiscovering: isDiscovering ?? this.isDiscovering,
      devices: devices ?? this.devices,
      progress: progress ?? this.progress,
      pendingIncomingOffer: clearPendingOffer
          ? null
          : (pendingIncomingOffer ?? this.pendingIncomingOffer),
      listeningPort: clearListeningPort
          ? null
          : (listeningPort ?? this.listeningPort),
    );
  }
}

final localTransferServiceProvider = Provider<LocalTransferService>((ref) {
  final repo = ref.watch(musicRepositoryProvider);
  final service = LocalTransferService(repository: repo);
  service.localFileResolver = repo.resolveSongFileForTransfer;
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

final localTransferNotifierProvider =
    StateNotifierProvider<LocalTransferNotifier, TransferUiState>((ref) {
      final service = ref.watch(localTransferServiceProvider);
      return LocalTransferNotifier(service, ref);
    });

class LocalTransferNotifier extends StateNotifier<TransferUiState> {
  final LocalTransferService _service;
  final Ref _ref;
  final List<StreamSubscription<dynamic>> _subs = [];

  LocalTransferNotifier(this._service, this._ref)
    : super(const TransferUiState()) {
    final userName = _ref.read(settingsProvider).userName;
    _service.updateDeviceName(
      userName.isNotEmpty
          ? userName
          : 'SpotyFa ${LocalTransferService.currentPlatformLabel}',
    );

    _subs.add(
      _service.peersStream.listen((peers) {
        if (!mounted) return;
        state = state.copyWith(devices: peers);
      }),
    );

    _subs.add(
      _service.progressStream.listen((prog) {
        if (!mounted) return;
        state = state.copyWith(progress: prog);
      }),
    );

    _subs.add(
      _service.incomingOfferStream.listen((offer) {
        if (!mounted) return;
        state = state.copyWith(pendingIncomingOffer: offer);
      }),
    );

    _subs.add(
      _service.songImportedStream.listen((_) {
        if (!mounted) return;
        _ref.invalidate(songsListProvider);
        _ref.invalidate(artistsListProvider);
        _ref.invalidate(albumsListProvider);
      }),
    );
  }

  String get _displayName {
    final userName = _ref.read(settingsProvider).userName;
    return userName.isNotEmpty
        ? userName
        : 'SpotyFa ${LocalTransferService.currentPlatformLabel}';
  }

  String _localNetworkErrorMessage() {
    final isEn = _ref.read(settingsProvider).localeCode == 'en';
    return isEn
        ? 'Could not start local network discovery or receiving. Make sure both devices are on the same private Wi-Fi and allow SpotyFa through Windows Firewall if prompted.'
        : 'شروع جستجو یا دریافت محلی ممکن نشد. مطمئن شوید هر دو دستگاه روی یک وای‌فای خصوصی هستند و در صورت درخواست ویندوز، SpotyFa را در فایروال مجاز کنید.';
  }

  Future<void> toggleHosting(bool enable) async {
    if (enable) {
      try {
        final port = await _service.startHosting(deviceName: _displayName);
        if (!mounted) return;
        state = state.copyWith(isHosting: true, listeningPort: port);
      } catch (_) {
        if (!mounted) return;
        state = state.copyWith(
          isHosting: false,
          progress: TransferProgressSnapshot(
            phase: TransferPhase.failed,
            direction: TransferDirection.receiving,
            errorMessage: _localNetworkErrorMessage(),
          ),
        );
      }
    } else {
      try {
        await _service.stopHosting();
        if (!mounted) return;
        state = state.copyWith(
          isHosting: false,
          clearPendingOffer: true,
          clearListeningPort: _service.listeningPort == null,
        );
      } catch (_) {
        if (!mounted) return;
        state = state.copyWith(
          isHosting: false,
          clearPendingOffer: true,
          clearListeningPort: true,
        );
      }
    }
  }

  Future<void> findDevices() async {
    try {
      await _service.startDiscovery(deviceName: _displayName);
      if (!mounted) return;
      state = state.copyWith(
        isDiscovering: true,
        isHosting: _service.isHosting,
        listeningPort: _service.listeningPort,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        isDiscovering: false,
        isHosting: _service.isHosting,
        progress: TransferProgressSnapshot(
          phase: TransferPhase.failed,
          direction: TransferDirection.idle,
          errorMessage: _localNetworkErrorMessage(),
        ),
      );
    }
  }

  Future<void> refreshDevices() async {
    try {
      await _service.refreshDiscovery();
    } catch (_) {}
  }

  Future<void> stopDiscovery() async {
    try {
      await _service.stopDiscovery();
    } catch (_) {}
    if (!mounted) return;
    state = state.copyWith(isDiscovering: false, devices: const []);
  }

  Future<void> stopAll() async {
    await _service.stopAll();
    if (!mounted) return;
    state = const TransferUiState();
  }

  void respondToOffer(String sessionId, {required bool accept}) {
    _service.respondToOffer(sessionId, accept: accept);
    state = state.copyWith(clearPendingOffer: true);
  }

  Future<bool> sendSongs({
    required DiscoveredPeerDevice target,
    required List<SongModel> songs,
  }) async {
    try {
      return await _service.sendSongs(
        target: target,
        songs: songs,
        senderDisplayName: _displayName,
      );
    } catch (error) {
      if (mounted) {
        state = state.copyWith(
          progress: TransferProgressSnapshot(
            phase: TransferPhase.failed,
            direction: TransferDirection.sending,
            peerName: target.deviceName,
            errorMessage: error.toString(),
          ),
        );
      }
      return false;
    }
  }

  void cancelActiveTransfer() {
    _service.cancelActiveTransfer();
  }

  void resetProgress() {
    _service.resetProgress();
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    super.dispose();
  }
}
