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
    if (userName.isNotEmpty) {
      _service.updateDeviceName(userName);
    } else {
      _service.updateDeviceName(
        'SpotyFa ${LocalTransferService.currentPlatformLabel}',
      );
    }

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
      }),
    );
  }

  Future<void> toggleHosting(bool enable) async {
    final userName = _ref.read(settingsProvider).userName;
    final displayName = userName.isNotEmpty
        ? userName
        : 'SpotyFa ${LocalTransferService.currentPlatformLabel}';
    if (enable) {
      final port = await _service.startHosting(deviceName: displayName);
      if (!mounted) return;
      state = state.copyWith(isHosting: true, listeningPort: port);
    } else {
      await _service.stopHosting();
      if (!mounted) return;
      state = state.copyWith(
        isHosting: false,
        clearPendingOffer: true,
        clearListeningPort: _service.listeningPort == null,
      );
    }
  }

  Future<void> findDevices() async {
    final userName = _ref.read(settingsProvider).userName;
    final displayName = userName.isNotEmpty
        ? userName
        : 'SpotyFa ${LocalTransferService.currentPlatformLabel}';
    await _service.startDiscovery(deviceName: displayName);
    if (!mounted) return;
    state = state.copyWith(
      isDiscovering: true,
      isHosting: _service.isHosting,
      listeningPort: _service.listeningPort,
    );
  }

  Future<void> refreshDevices() async {
    await _service.refreshDiscovery();
  }

  Future<void> stopDiscovery() async {
    await _service.stopDiscovery();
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
    final userName = _ref.read(settingsProvider).userName;
    final displayName = userName.isNotEmpty
        ? userName
        : 'SpotyFa ${LocalTransferService.currentPlatformLabel}';
    return await _service.sendSongs(
      target: target,
      songs: songs,
      senderDisplayName: displayName,
    );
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
