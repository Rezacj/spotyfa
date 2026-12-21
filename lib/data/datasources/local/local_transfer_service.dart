import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';

enum TransferDirection { idle, sending, receiving }

enum TransferPhase {
  idle,
  discovering,
  awaitingApproval,
  transferring,
  completed,
  rejected,
  cancelled,
  failed,
}

class DiscoveredPeerDevice {
  final String deviceId;
  final String deviceName;
  final String platform;
  final String hostAddress;
  final int httpPort;
  final DateTime lastSeen;

  const DiscoveredPeerDevice({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.hostAddress,
    required this.httpPort,
    required this.lastSeen,
  });

  DiscoveredPeerDevice copyWith({
    String? deviceName,
    String? platform,
    String? hostAddress,
    int? httpPort,
    DateTime? lastSeen,
  }) {
    return DiscoveredPeerDevice(
      deviceId: deviceId,
      deviceName: deviceName ?? this.deviceName,
      platform: platform ?? this.platform,
      hostAddress: hostAddress ?? this.hostAddress,
      httpPort: httpPort ?? this.httpPort,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}

class TransferFileOffer {
  final String fileId;
  final String fileName;
  final int sizeBytes;
  final String title;
  final String artist;
  final String album;
  final int durationMs;

  const TransferFileOffer({
    required this.fileId,
    required this.fileName,
    required this.sizeBytes,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
  });

  Map<String, dynamic> toJson() => {
    'fileId': fileId,
    'fileName': fileName,
    'sizeBytes': sizeBytes,
    'title': title,
    'artist': artist,
    'album': album,
    'durationMs': durationMs,
  };

  factory TransferFileOffer.fromJson(Map<String, dynamic> json) {
    return TransferFileOffer(
      fileId: (json['fileId'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      artist: (json['artist'] ?? '').toString(),
      album: (json['album'] ?? '').toString(),
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class IncomingTransferOffer {
  final String sessionId;
  final String senderDeviceId;
  final String senderName;
  final String senderPlatform;
  final String remoteAddress;
  final List<TransferFileOffer> files;

  const IncomingTransferOffer({
    required this.sessionId,
    required this.senderDeviceId,
    required this.senderName,
    required this.senderPlatform,
    required this.remoteAddress,
    required this.files,
  });

  int get totalBytes => files.fold(0, (sum, f) => sum + f.sizeBytes);
}

class TransferProgressSnapshot {
  final TransferPhase phase;
  final TransferDirection direction;
  final String peerName;
  final String currentFileName;
  final int currentFileIndex;
  final int totalFiles;
  final int bytesTransferred;
  final int totalBytes;
  final double speedBytesPerSec;
  final String? errorMessage;
  final int importedCount;

  const TransferProgressSnapshot({
    this.phase = TransferPhase.idle,
    this.direction = TransferDirection.idle,
    this.peerName = '',
    this.currentFileName = '',
    this.currentFileIndex = 0,
    this.totalFiles = 0,
    this.bytesTransferred = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec = 0,
    this.errorMessage,
    this.importedCount = 0,
  });

  double get progressFraction {
    if (totalBytes <= 0) return 0.0;
    return (bytesTransferred / totalBytes).clamp(0.0, 1.0);
  }

  TransferProgressSnapshot copyWith({
    TransferPhase? phase,
    TransferDirection? direction,
    String? peerName,
    String? currentFileName,
    int? currentFileIndex,
    int? totalFiles,
    int? bytesTransferred,
    int? totalBytes,
    double? speedBytesPerSec,
    String? errorMessage,
    bool clearError = false,
    int? importedCount,
  }) {
    return TransferProgressSnapshot(
      phase: phase ?? this.phase,
      direction: direction ?? this.direction,
      peerName: peerName ?? this.peerName,
      currentFileName: currentFileName ?? this.currentFileName,
      currentFileIndex: currentFileIndex ?? this.currentFileIndex,
      totalFiles: totalFiles ?? this.totalFiles,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      totalBytes: totalBytes ?? this.totalBytes,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      importedCount: importedCount ?? this.importedCount,
    );
  }
}

class _ApprovedSession {
  final IncomingTransferOffer offer;
  final String transferToken;
  final Map<String, TransferFileOffer> filesById;
  int completedFiles = 0;
  int totalReceivedBytes = 0;
  bool cancelled = false;
  final DateTime createdAt;

  _ApprovedSession({required this.offer, required this.transferToken})
    : filesById = {for (final f in offer.files) f.fileId: f},
      createdAt = DateTime.now();
}

/// Direct Wi-Fi / LAN device discovery and peer-to-peer HTTP/TCP music transfer.
///
/// Security & reliability guarantees:
/// - Opt-in hosting/discovery only; never runs beacons silently in background.
/// - Requires explicit receiver approval before any audio bytes are saved.
/// - Rejects path traversal (`..`, path separators) and unsupported file types.
/// - Stages uploads to temporary `.part` files and deletes them immediately on
///   cancel, timeout, byte mismatch, or connection drop.
/// - Resolves duplicate filenames cleanly without overwriting existing songs.
class LocalTransferService {
  static const String _beaconMagic = 'spotyfa_transfer';
  static const int defaultDiscoveryPort = 45871;
  static const String multicastGroupIp = '224.0.0.251';
  static const int maxSingleFileBytes = 500 * 1024 * 1024;
  static const int maxTotalSessionBytes = 4 * 1024 * 1024 * 1024;
  static const int maxOfferBodyBytes = 256 * 1024;
  static const int maxFilesPerSession = 200;
  static const Duration deviceExpiry = Duration(seconds: 9);
  static const Duration sessionExpiry = Duration(hours: 2);

  final MusicRepositoryImpl _repository;
  final int discoveryPort;
  final String deviceId;

  String _deviceName = 'SpotyFa Device';
  HttpServer? _server;
  RawDatagramSocket? _udpSocket;
  Timer? _beaconTimer;
  Timer? _cleanupTimer;

  bool _isHosting = false;
  bool _isDiscovering = false;
  bool _isDisposed = false;
  bool _sendCancelRequested = false;
  HttpClient? _activeClient;
  Future<void> _commitChain = Future<void>.value();

  final Map<String, DiscoveredPeerDevice> _peers = {};
  final Map<String, _ApprovedSession> _approvedSessions = {};
  final Map<String, Completer<bool>> _pendingApprovals = {};
  final Set<File> _activeTempPartFiles = {};

  final StreamController<List<DiscoveredPeerDevice>> _peersController =
      StreamController<List<DiscoveredPeerDevice>>.broadcast();
  final StreamController<TransferProgressSnapshot> _progressController =
      StreamController<TransferProgressSnapshot>.broadcast();
  final StreamController<IncomingTransferOffer> _incomingOfferController =
      StreamController<IncomingTransferOffer>.broadcast();
  final StreamController<SongModel> _songImportedController =
      StreamController<SongModel>.broadcast();

  /// Optional programmatic approval handler (used in tests or custom handlers).
  Future<bool> Function(IncomingTransferOffer offer)? onApprovalRequested;

  /// Optional callback invoked when sender needs a readable file copy for
  /// non-file Android content URIs.
  Future<File?> Function(SongModel song)? localFileResolver;

  TransferProgressSnapshot _progress = const TransferProgressSnapshot();

  LocalTransferService({
    required MusicRepositoryImpl repository,
    this.discoveryPort = defaultDiscoveryPort,
    String? customDeviceId,
  }) : _repository = repository,
       deviceId = customDeviceId ?? _generateRandomHex(8);

  bool get isHosting => _isHosting;
  bool get isDiscovering => _isDiscovering;
  int? get listeningPort => _server?.port;
  String get deviceName => _deviceName;
  TransferProgressSnapshot get currentProgress => _progress;
  List<DiscoveredPeerDevice> get discoveredDevices =>
      List.unmodifiable(_peers.values);

  Stream<List<DiscoveredPeerDevice>> get peersStream => _peersController.stream;
  Stream<TransferProgressSnapshot> get progressStream =>
      _progressController.stream;
  Stream<IncomingTransferOffer> get incomingOfferStream =>
      _incomingOfferController.stream;
  Stream<SongModel> get songImportedStream => _songImportedController.stream;

  static String get currentPlatformLabel {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    return 'Device';
  }

  /// Only private, link-local, or loopback addresses are accepted by the
  /// transfer service. Public addresses are always rejected even if a port is
  /// reachable through a router or firewall rule.
  static bool isLocalNetworkAddress(InternetAddress address) {
    if (address.isLoopback) return true;
    if (address.type == InternetAddressType.IPv4) {
      final parts = address.address.split('.');
      if (parts.length != 4) return false;
      final octets = <int>[];
      for (final part in parts) {
        final value = int.tryParse(part);
        if (value == null || value < 0 || value > 255) return false;
        octets.add(value);
      }
      if (octets[0] == 10) return true;
      if (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) return true;
      if (octets[0] == 192 && octets[1] == 168) return true;
      if (octets[0] == 169 && octets[1] == 254) return true;
      return false;
    }
    if (address.type == InternetAddressType.IPv6) {
      final lower = address.address.toLowerCase();
      return lower == '::1' ||
          lower.startsWith('fe80:') ||
          lower.startsWith('fc') ||
          lower.startsWith('fd');
    }
    return false;
  }

  Future<T> _withCommitLock<T>(Future<T> Function() action) async {
    final previous = _commitChain;
    final gate = Completer<void>();
    _commitChain = gate.future;
    await previous;
    try {
      return await action();
    } finally {
      if (!gate.isCompleted) gate.complete();
    }
  }

  /// Strictly sanitizes a sender-provided filename to prevent path traversal,
  /// invalid characters, or disallowed extensions.
  static String sanitizeAudioFileName(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Empty filename is not allowed.');
    }

    // Reject path traversal patterns explicitly
    if (trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\')) {
      throw FormatException('Invalid path characters in filename: $rawName');
    }

    final base = p.basename(trimmed);
    final sanitized = base
        .replaceAll(RegExp(r'[\x00-\x1F\x7F<>:"|?*]'), '_')
        .replaceAll(RegExp(r'^\.+'), '');

    if (sanitized.isEmpty) {
      throw const FormatException('Invalid empty filename after sanitization.');
    }

    final ext = p.extension(sanitized).toLowerCase().replaceFirst('.', '');
    if (!AppConstants.supportedExtensions.contains(ext)) {
      throw FormatException('Unsupported audio extension: .$ext');
    }

    return sanitized;
  }

  /// Allocates a collision-free destination file inside [importDir] so incoming
  /// tracks never overwrite existing music files.
  static File resolveUniqueDestination(
    Directory importDir,
    String sanitizedFileName,
  ) {
    final base = p.basenameWithoutExtension(sanitizedFileName);
    final ext = p.extension(sanitizedFileName);
    final normalizedImportDir = p.normalize(importDir.path);

    var candidateName = sanitizedFileName;
    var counter = 2;
    while (true) {
      final candidatePath = p.normalize(
        p.join(normalizedImportDir, candidateName),
      );
      if (!p.isWithin(normalizedImportDir, candidatePath)) {
        throw StateError('Resolved path escapes managed import directory.');
      }
      final file = File(candidatePath);
      if (!file.existsSync()) {
        return file;
      }
      candidateName = '$base ($counter)$ext';
      counter++;
    }
  }

  static String _generateRandomHex(int bytesLen) {
    final rng = Random.secure();
    final bytes = List<int>.generate(bytesLen, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  void updateDeviceName(String name) {
    final trimmed = name.trim();
    _deviceName = trimmed.isNotEmpty
        ? trimmed
        : 'SpotyFa $currentPlatformLabel';
  }

  void _emitProgress(TransferProgressSnapshot next) {
    _progress = next;
    if (!_progressController.isClosed) {
      _progressController.add(next);
    }
  }

  void _emitPeers() {
    if (!_peersController.isClosed) {
      final sorted = _peers.values.toList()
        ..sort((a, b) => a.deviceName.compareTo(b.deviceName));
      _peersController.add(sorted);
    }
  }

  /// Starts local HTTP server and makes this device discoverable over LAN.
  Future<int> startHosting({
    String? deviceName,
    InternetAddress? bindAddress,
    int bindPort = 0,
    bool enableUdpDiscovery = true,
  }) async {
    if (_isDisposed) throw StateError('LocalTransferService is disposed.');
    if (deviceName != null) {
      updateDeviceName(deviceName);
    }

    if (_server == null) {
      final addr = bindAddress ?? InternetAddress.anyIPv4;
      _server = await HttpServer.bind(addr, bindPort, shared: false);
      _server!.listen(_handleHttpRequest, onError: (_) {});
    }
    _isHosting = true;

    if (enableUdpDiscovery) {
      await _ensureDiscoverySocket();
      await _broadcastPresenceBeacon(isProbe: false);
    }

    return _server!.port;
  }

  Future<void> stopHosting() async {
    _isHosting = false;
    _cancelPendingApprovals();
    _cancelApprovedSessions();
    if (!_isDiscovering) {
      await _stopUdpAndTimers();
      await _server?.close(force: true);
      _server = null;
    }
  }

  void _cancelApprovedSessions() {
    for (final session in _approvedSessions.values) {
      session.cancelled = true;
    }
    _approvedSessions.clear();
  }

  /// Starts active LAN peer discovery (`Find Devices`).
  Future<void> startDiscovery({String? deviceName}) async {
    if (_isDisposed) return;
    if (deviceName != null) updateDeviceName(deviceName);
    _isDiscovering = true;

    try {
      if (_server == null) {
        await startHosting(deviceName: _deviceName, enableUdpDiscovery: true);
      } else {
        await _ensureDiscoverySocket();
      }
      await refreshDiscovery();
    } catch (_) {
      _isDiscovering = false;
      if (!_isHosting) {
        await _stopUdpAndTimers();
        await _server?.close(force: true);
        _server = null;
      }
      rethrow;
    }
  }

  Future<void> refreshDiscovery() async {
    if (_isDisposed) return;
    _pruneStalePeers();
    await _broadcastPresenceBeacon(isProbe: true);
    await _broadcastPresenceBeacon(isProbe: false);
  }

  Future<void> stopDiscovery() async {
    _isDiscovering = false;
    _peers.clear();
    _emitPeers();
    if (!_isHosting) {
      await _stopUdpAndTimers();
      await _server?.close(force: true);
      _server = null;
    }
  }

  Future<void> stopAll() async {
    _isHosting = false;
    _isDiscovering = false;
    cancelActiveTransfer();
    _cancelPendingApprovals();
    _cancelApprovedSessions();
    _peers.clear();
    _emitPeers();
    await _stopUdpAndTimers();
    await _server?.close(force: true);
    _server = null;
    await _cleanupAllPartFiles();
    _emitProgress(const TransferProgressSnapshot());
  }

  Future<void> _ensureDiscoverySocket() async {
    if (_udpSocket == null) {
      try {
        final socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        );
        socket.broadcastEnabled = true;
        try {
          socket.joinMulticast(InternetAddress(multicastGroupIp));
        } catch (_) {}

        socket.listen(
          (event) {
            if (event == RawSocketEvent.read) {
              final dg = socket.receive();
              if (dg != null) {
                _handleUdpDatagram(dg);
              }
            }
          },
          onDone: () {
            if (identical(_udpSocket, socket)) {
              _udpSocket = null;
            }
          },
          onError: (_) {
            if (identical(_udpSocket, socket)) {
              _udpSocket = null;
            }
          },
          cancelOnError: false,
        );
        _udpSocket = socket;
      } catch (_) {
        // Fallback: bind ephemeral UDP port so we can still send probes if
        // another process or test holds discoveryPort.
        try {
          final socket = await RawDatagramSocket.bind(
            InternetAddress.anyIPv4,
            0,
            reuseAddress: true,
          );
          socket.broadcastEnabled = true;
          socket.listen(
            (event) {
              if (event == RawSocketEvent.read) {
                final dg = socket.receive();
                if (dg != null) {
                  _handleUdpDatagram(dg);
                }
              }
            },
            onDone: () {
              if (identical(_udpSocket, socket)) {
                _udpSocket = null;
              }
            },
            onError: (_) {
              if (identical(_udpSocket, socket)) {
                _udpSocket = null;
              }
            },
            cancelOnError: false,
          );
          _udpSocket = socket;
        } catch (_) {}
      }
    }

    _beaconTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (_isHosting || _isDiscovering) {
        final socket = _udpSocket;
        if (socket == null) {
          unawaited(
            _ensureDiscoverySocket().then((_) {
              if (_isHosting || _isDiscovering) {
                unawaited(_broadcastPresenceBeacon(isProbe: false));
              }
            }),
          );
        } else {
          unawaited(_broadcastPresenceBeacon(isProbe: false));
        }
      }
    });

    _cleanupTimer ??= Timer.periodic(const Duration(seconds: 3), (_) {
      _pruneStalePeers();
      _pruneExpiredSessions();
    });
  }

  void _pruneExpiredSessions() {
    final now = DateTime.now();
    final expiredIds = <String>{};
    _approvedSessions.removeWhere((sessionId, session) {
      final expired = now.difference(session.createdAt) > sessionExpiry;
      if (expired) expiredIds.add(sessionId);
      return expired;
    });
    if (expiredIds.isEmpty) return;
    final partFiles = List<File>.from(_activeTempPartFiles);
    for (final part in partFiles) {
      final name = p.basename(part.path);
      if (expiredIds.any((id) => name.startsWith('.incoming_${id}_'))) {
        _activeTempPartFiles.remove(part);
        unawaited(_deleteFileQuietly(part));
      }
    }
  }

  Future<void> _stopUdpAndTimers() async {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
  }

  void _pruneStalePeers() {
    final now = DateTime.now();
    final before = _peers.length;
    _peers.removeWhere(
      (_, peer) => now.difference(peer.lastSeen) > deviceExpiry,
    );
    if (_peers.length != before) {
      _emitPeers();
    }
  }

  Future<void> _broadcastPresenceBeacon({required bool isProbe}) async {
    final socket = _udpSocket;
    final port = _server?.port ?? 0;
    if (socket == null || port <= 0) return;

    final payload = jsonEncode({
      'app': _beaconMagic,
      'v': 1,
      'type': isProbe ? 'probe' : 'announce',
      'id': deviceId,
      'name': _deviceName,
      'platform': currentPlatformLabel,
      'port': port,
    });
    final data = utf8.encode(payload);

    final targets = <InternetAddress>{
      InternetAddress(multicastGroupIp),
      InternetAddress('255.255.255.255'),
    };

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final octets = addr.address.split('.');
          if (octets.length == 4) {
            targets.add(
              InternetAddress('${octets[0]}.${octets[1]}.${octets[2]}.255'),
            );
          }
        }
      }
    } catch (_) {}

    var sentAny = false;
    for (final target in targets) {
      try {
        if (socket.send(data, target, discoveryPort) > 0) {
          sentAny = true;
        }
      } catch (_) {}
    }
    if (!sentAny &&
        identical(_udpSocket, socket) &&
        (_isHosting || _isDiscovering)) {
      // The active network interface may have changed or gone away. Recreate
      // the UDP socket on the next beacon tick.
      socket.close();
      _udpSocket = null;
    }
  }

  void _handleUdpDatagram(Datagram dg) {
    try {
      if (!isLocalNetworkAddress(dg.address)) return;
      final decoded = jsonDecode(utf8.decode(dg.data));
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['app'] != _beaconMagic) return;

      final peerId = (decoded['id'] ?? '').toString();
      if (peerId.isEmpty || peerId == deviceId) return;

      final peerName = (decoded['name'] ?? 'SpotyFa').toString();
      final platform = (decoded['platform'] ?? 'Device').toString();
      final port = (decoded['port'] as num?)?.toInt() ?? 0;
      if (port <= 0 || port > 65535) return;

      final host = dg.address.address;
      _peers[peerId] = DiscoveredPeerDevice(
        deviceId: peerId,
        deviceName: peerName,
        platform: platform,
        hostAddress: host,
        httpPort: port,
        lastSeen: DateTime.now(),
      );
      _emitPeers();

      if (decoded['type'] == 'probe' && _isHosting && _server != null) {
        final reply = utf8.encode(
          jsonEncode({
            'app': _beaconMagic,
            'v': 1,
            'type': 'announce',
            'id': deviceId,
            'name': _deviceName,
            'platform': currentPlatformLabel,
            'port': _server!.port,
          }),
        );
        try {
          _udpSocket?.send(reply, dg.address, dg.port);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Resolves an explicit receiver decision for an incoming transfer request.
  void respondToOffer(String sessionId, {required bool accept}) {
    final completer = _pendingApprovals.remove(sessionId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(accept);
    }
  }

  void _cancelPendingApprovals() {
    for (final completer in _pendingApprovals.values) {
      if (!completer.isCompleted) {
        completer.complete(false);
      }
    }
    _pendingApprovals.clear();
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    try {
      final remoteAddress = request.connectionInfo?.remoteAddress;
      if (remoteAddress == null ||
          !isLocalNetworkAddress(remoteAddress)) {
        _writeJson(request.response, HttpStatus.forbidden, {
          'error': 'Only local-network connections are allowed.',
        });
        return;
      }
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/ping') {
        _writeJson(request.response, HttpStatus.ok, {
          'app': _beaconMagic,
          'id': deviceId,
          'name': _deviceName,
          'platform': currentPlatformLabel,
          'port': _server?.port ?? 0,
        });
        return;
      }

      if (request.method == 'POST' && path == '/transfer/offer') {
        await _handleOfferRequest(request);
        return;
      }

      if (request.method == 'POST' && path == '/transfer/upload') {
        await _handleUploadRequest(request);
        return;
      }

      if (request.method == 'POST' && path == '/transfer/cancel') {
        final sid = request.headers.value('x-session-id') ?? '';
        final session = _approvedSessions[sid];
        if (session != null) {
          session.cancelled = true;
        }
        _writeJson(request.response, HttpStatus.ok, {'cancelled': true});
        return;
      }

      _writeJson(request.response, HttpStatus.notFound, {'error': 'Not found'});
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _handleOfferRequest(HttpRequest request) async {
    if (!_isHosting) {
      _writeJson(request.response, HttpStatus.serviceUnavailable, {
        'accepted': false,
        'error': 'Receiver is not accepting transfers.',
      });
      return;
    }

    final bodyBytes = <int>[];
    await for (final chunk in request) {
      if (bodyBytes.length + chunk.length > maxOfferBodyBytes) {
        _writeJson(request.response, HttpStatus.requestEntityTooLarge, {
          'accepted': false,
          'error': 'Offer payload is too large.',
        });
        return;
      }
      bodyBytes.addAll(chunk);
    }
    final jsonMap = jsonDecode(utf8.decode(bodyBytes));
    if (jsonMap is! Map<String, dynamic>) {
      _writeJson(request.response, HttpStatus.badRequest, {
        'accepted': false,
        'error': 'Invalid offer payload.',
      });
      return;
    }

    final sessionId = (jsonMap['sessionId'] ?? '').toString().trim();
    final senderId = (jsonMap['senderId'] ?? '').toString().trim();
    final senderName = (jsonMap['senderName'] ?? 'Unknown Device').toString();
    final senderPlatform = (jsonMap['senderPlatform'] ?? 'Device').toString();
    final rawFiles = jsonMap['files'];

    if (sessionId.isEmpty ||
        senderId.isEmpty ||
        rawFiles is! List ||
        rawFiles.isEmpty ||
        rawFiles.length > maxFilesPerSession) {
      _writeJson(request.response, HttpStatus.badRequest, {
        'accepted': false,
        'error': 'Offer must contain between 1 and $maxFilesPerSession files.',
      });
      return;
    }

    final files = <TransferFileOffer>[];
    final fileIds = <String>{};
    var totalOfferBytes = 0;
    for (final item in rawFiles) {
      if (item is! Map<String, dynamic>) {
        _writeJson(request.response, HttpStatus.badRequest, {
          'accepted': false,
          'error': 'Malformed file descriptor.',
        });
        return;
      }
      final offer = TransferFileOffer.fromJson(item);
      if (offer.fileId.isEmpty ||
          !fileIds.add(offer.fileId) ||
          offer.sizeBytes <= 0 ||
          offer.sizeBytes > maxSingleFileBytes) {
        _writeJson(request.response, HttpStatus.badRequest, {
          'accepted': false,
          'error': 'Invalid or duplicate file descriptor.',
        });
        return;
      }
      try {
        sanitizeAudioFileName(offer.fileName);
      } on FormatException catch (e) {
        _writeJson(request.response, HttpStatus.badRequest, {
          'accepted': false,
          'error': e.message,
        });
        return;
      }
      totalOfferBytes += offer.sizeBytes;
      if (totalOfferBytes > maxTotalSessionBytes) {
        _writeJson(request.response, HttpStatus.requestEntityTooLarge, {
          'accepted': false,
          'error': 'Total transfer exceeds safety cap.',
        });
        return;
      }
      files.add(offer);
    }

    final incoming = IncomingTransferOffer(
      sessionId: sessionId,
      senderDeviceId: senderId,
      senderName: senderName,
      senderPlatform: senderPlatform,
      remoteAddress: request.connectionInfo?.remoteAddress.address ?? '',
      files: files,
    );

    bool approved = false;
    if (onApprovalRequested != null) {
      approved = await onApprovalRequested!(incoming);
    } else {
      final completer = Completer<bool>();
      _pendingApprovals[sessionId] = completer;
      if (!_incomingOfferController.isClosed) {
        _incomingOfferController.add(incoming);
      }
      approved = await completer.future.timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          _pendingApprovals.remove(sessionId);
          return false;
        },
      );
    }

    if (!approved) {
      _writeJson(request.response, HttpStatus.forbidden, {
        'accepted': false,
        'error': 'Transfer declined by receiver.',
      });
      return;
    }

    final token = _generateRandomHex(16);
    _approvedSessions[sessionId] = _ApprovedSession(
      offer: incoming,
      transferToken: token,
    );

    _emitProgress(
      TransferProgressSnapshot(
        phase: TransferPhase.transferring,
        direction: TransferDirection.receiving,
        peerName: incoming.senderName,
        totalFiles: incoming.files.length,
        totalBytes: incoming.totalBytes,
        importedCount: 0,
      ),
    );

    _writeJson(request.response, HttpStatus.ok, {
      'accepted': true,
      'transferToken': token,
    });
  }

  Future<void> _handleUploadRequest(HttpRequest request) async {
    final sessionId = request.headers.value('x-session-id') ?? '';
    final token = request.headers.value('x-transfer-token') ?? '';
    final fileId = request.headers.value('x-file-id') ?? '';
    final rawFileName = Uri.decodeComponent(
      request.headers.value('x-file-name') ?? '',
    );

    final session = _approvedSessions[sessionId];
    if (session == null ||
        session.cancelled ||
        session.transferToken != token) {
      _writeJson(request.response, HttpStatus.unauthorized, {
        'error': 'Unauthorized or expired transfer session.',
      });
      return;
    }

    final fileOffer = session.filesById[fileId];
    if (fileOffer == null) {
      _writeJson(request.response, HttpStatus.badRequest, {
        'error': 'File not part of approved transfer.',
      });
      return;
    }

    final String safeName;
    try {
      safeName = sanitizeAudioFileName(
        rawFileName.isNotEmpty ? rawFileName : fileOffer.fileName,
      );
    } on FormatException catch (e) {
      _writeJson(request.response, HttpStatus.badRequest, {'error': e.message});
      return;
    }

    if (request.contentLength >= 0 &&
        request.contentLength != fileOffer.sizeBytes) {
      _writeJson(request.response, HttpStatus.badRequest, {
        'error': 'Upload size does not match approved file metadata.',
      });
      return;
    }

    final Directory importDir;
    try {
      importDir = await _repository.getTransferDestinationDirectory();
    } catch (e) {
      _emitProgress(
        TransferProgressSnapshot(
          phase: TransferPhase.failed,
          direction: TransferDirection.receiving,
          peerName: session.offer.senderName,
          currentFileName: safeName,
          currentFileIndex: session.completedFiles + 1,
          totalFiles: session.offer.files.length,
          bytesTransferred: session.totalReceivedBytes,
          totalBytes: session.offer.totalBytes,
          errorMessage: e.toString(),
          importedCount: session.completedFiles,
        ),
      );
      _writeJson(request.response, HttpStatus.internalServerError, {
        'saved': false,
        'error': e.toString(),
      });
      return;
    }
    final partFile = File(
      p.join(importDir.path, '.incoming_${sessionId}_${fileOffer.fileId}.part'),
    );
    _activeTempPartFiles.add(partFile);

    IOSink? sink;
    var receivedForFile = 0;
    final sw = Stopwatch()..start();

    try {
      sink = partFile.openWrite(mode: FileMode.writeOnly);
      await for (final chunk in request) {
        if (session.cancelled) {
          throw StateError('Transfer cancelled.');
        }
        receivedForFile += chunk.length;
        if (receivedForFile > fileOffer.sizeBytes ||
            receivedForFile > maxSingleFileBytes) {
          throw StateError('Received payload exceeded declared file size.');
        }
        sink.add(chunk);

        final overallReceived = session.totalReceivedBytes + receivedForFile;
        final elapsedSec = sw.elapsedMilliseconds / 1000.0;
        final speed = elapsedSec > 0.05 ? receivedForFile / elapsedSec : 0.0;

        _emitProgress(
          TransferProgressSnapshot(
            phase: TransferPhase.transferring,
            direction: TransferDirection.receiving,
            peerName: session.offer.senderName,
            currentFileName: safeName,
            currentFileIndex: session.completedFiles + 1,
            totalFiles: session.offer.files.length,
            bytesTransferred: overallReceived,
            totalBytes: session.offer.totalBytes,
            speedBytesPerSec: speed,
            importedCount: session.completedFiles,
          ),
        );
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (session.cancelled) {
        throw StateError('Transfer cancelled.');
      }

      if (receivedForFile != fileOffer.sizeBytes) {
        throw StateError(
          'Incomplete file transfer ($receivedForFile/${fileOffer.sizeBytes} bytes).',
        );
      }

      final savedSong = await _withCommitLock(() async {
        final destFile = resolveUniqueDestination(importDir, safeName);
        final committed = await partFile.rename(destFile.path);
        _activeTempPartFiles.remove(partFile);
        try {
          return await _repository.registerTransferredAudioFile(
            file: committed,
            originalFileName: safeName,
            title: fileOffer.title,
            artist: fileOffer.artist,
            album: fileOffer.album,
            durationMs: fileOffer.durationMs,
          );
        } catch (_) {
          await _deleteFileQuietly(committed);
          rethrow;
        }
      });

      session.completedFiles += 1;
      session.totalReceivedBytes += receivedForFile;

      if (!_songImportedController.isClosed) {
        _songImportedController.add(savedSong);
      }

      final allDone = session.completedFiles >= session.offer.files.length;
      if (allDone) {
        _approvedSessions.remove(sessionId);
      }

      _emitProgress(
        TransferProgressSnapshot(
          phase: allDone ? TransferPhase.completed : TransferPhase.transferring,
          direction: TransferDirection.receiving,
          peerName: session.offer.senderName,
          currentFileName: safeName,
          currentFileIndex: session.completedFiles,
          totalFiles: session.offer.files.length,
          bytesTransferred: session.totalReceivedBytes,
          totalBytes: session.offer.totalBytes,
          speedBytesPerSec: sw.elapsedMilliseconds > 0
              ? receivedForFile / (sw.elapsedMilliseconds / 1000.0)
              : 0,
          importedCount: session.completedFiles,
        ),
      );

      _writeJson(request.response, HttpStatus.ok, {
        'saved': true,
        'audioId': savedSong.audioId,
      });
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      await _deleteFileQuietly(partFile);
      _activeTempPartFiles.remove(partFile);

      final cancelled = session.cancelled;
      if (cancelled) {
        _approvedSessions.remove(sessionId);
      }
      _emitProgress(
        TransferProgressSnapshot(
          phase: cancelled ? TransferPhase.cancelled : TransferPhase.failed,
          direction: TransferDirection.receiving,
          peerName: session.offer.senderName,
          currentFileName: safeName,
          currentFileIndex: session.completedFiles + 1,
          totalFiles: session.offer.files.length,
          bytesTransferred: session.totalReceivedBytes,
          totalBytes: session.offer.totalBytes,
          errorMessage: cancelled ? null : e.toString(),
          importedCount: session.completedFiles,
        ),
      );

      _writeJson(
        request.response,
        cancelled ? HttpStatus.clientClosedRequest : HttpStatus.badRequest,
        {'saved': false, 'error': e.toString()},
      );
    }
  }

  /// Sends [songs] directly over local Wi-Fi HTTP/TCP to [target].
  Future<bool> sendSongs({
    required DiscoveredPeerDevice target,
    required List<SongModel> songs,
    String? senderDisplayName,
  }) async {
    if (_isDisposed) return false;
    if (songs.isEmpty) return false;
    if (senderDisplayName != null) {
      updateDeviceName(senderDisplayName);
    }
    if (songs.length > maxFilesPerSession) {
      _emitProgress(
        TransferProgressSnapshot(
          phase: TransferPhase.failed,
          direction: TransferDirection.sending,
          peerName: target.deviceName,
          errorMessage:
              'A transfer cannot contain more than $maxFilesPerSession files.',
        ),
      );
      return false;
    }

    _sendCancelRequested = false;

    final prepared = <_PreparedSendFile>[];
    var totalBytes = 0;

    try {
      for (var i = 0; i < songs.length; i++) {
        final song = songs[i];
        File? file = _resolveLocalFile(song.uri);
        if ((file == null || !file.existsSync()) &&
            localFileResolver != null) {
          file = await localFileResolver!(song);
        }
        if (file == null || !file.existsSync()) {
          _emitProgress(
            TransferProgressSnapshot(
              phase: TransferPhase.failed,
              direction: TransferDirection.sending,
              peerName: target.deviceName,
              errorMessage: 'Audio file "${song.title}" could not be read.',
            ),
          );
          return false;
        }

        final stat = await file.stat();
        if (stat.size <= 0 || stat.size > maxSingleFileBytes) {
          _emitProgress(
            TransferProgressSnapshot(
              phase: TransferPhase.failed,
              direction: TransferDirection.sending,
              peerName: target.deviceName,
              errorMessage: 'Invalid file size for "${song.title}".',
            ),
          );
          return false;
        }

        final candidateName = song.displayName.trim().isNotEmpty
            ? song.displayName.trim()
            : p.basename(file.path);
        final safeName = sanitizeAudioFileName(candidateName);

        totalBytes += stat.size;
        prepared.add(
          _PreparedSendFile(
            offer: TransferFileOffer(
              fileId: 'f_${i}_${_generateRandomHex(4)}',
              fileName: safeName,
              sizeBytes: stat.size,
              title: song.title,
              artist: song.artist,
              album: song.album,
              durationMs: song.duration,
            ),
            file: file,
          ),
        );
      }
    } catch (e) {
      _emitProgress(
        TransferProgressSnapshot(
          phase: TransferPhase.failed,
          direction: TransferDirection.sending,
          peerName: target.deviceName,
          errorMessage: e.toString(),
        ),
      );
      return false;
    }

    final sessionId = _generateRandomHex(8);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    _activeClient = client;

    try {
      _emitProgress(
        TransferProgressSnapshot(
          phase: TransferPhase.awaitingApproval,
          direction: TransferDirection.sending,
          peerName: target.deviceName,
          totalFiles: prepared.length,
          totalBytes: totalBytes,
        ),
      );

      final offerUri = Uri(
        scheme: 'http',
        host: target.hostAddress,
        port: target.httpPort,
        path: '/transfer/offer',
      );
      final offerReq = await client.postUrl(offerUri);
      offerReq.headers.contentType = ContentType.json;
      offerReq.write(
        jsonEncode({
          'sessionId': sessionId,
          'senderId': deviceId,
          'senderName': _deviceName,
          'senderPlatform': currentPlatformLabel,
          'files': prepared.map((e) => e.offer.toJson()).toList(),
        }),
      );
      final offerResp = await offerReq.close();
      final offerBody = await utf8.decoder.bind(offerResp).join();
      final offerJson = jsonDecode(offerBody) as Map<String, dynamic>;

      if (_sendCancelRequested) {
        _emitProgress(
          TransferProgressSnapshot(
            phase: TransferPhase.cancelled,
            direction: TransferDirection.sending,
            peerName: target.deviceName,
            totalFiles: prepared.length,
            totalBytes: totalBytes,
          ),
        );
        return false;
      }

      if (offerResp.statusCode != HttpStatus.ok ||
          offerJson['accepted'] != true) {
        final rejected = offerResp.statusCode == HttpStatus.forbidden;
        _emitProgress(
          TransferProgressSnapshot(
            phase: rejected ? TransferPhase.rejected : TransferPhase.failed,
            direction: TransferDirection.sending,
            peerName: target.deviceName,
            totalFiles: prepared.length,
            totalBytes: totalBytes,
            errorMessage: offerJson['error']?.toString(),
          ),
        );
        return false;
      }

      final transferToken = (offerJson['transferToken'] ?? '').toString();
      var cumulativeSent = 0;
      final sw = Stopwatch()..start();

      for (var i = 0; i < prepared.length; i++) {
        if (_sendCancelRequested) {
          await _notifyRemoteCancel(target, sessionId);
          _emitProgress(
            TransferProgressSnapshot(
              phase: TransferPhase.cancelled,
              direction: TransferDirection.sending,
              peerName: target.deviceName,
              currentFileIndex: i + 1,
              totalFiles: prepared.length,
              bytesTransferred: cumulativeSent,
              totalBytes: totalBytes,
            ),
          );
          return false;
        }

        final entry = prepared[i];
        final uploadUri = Uri(
          scheme: 'http',
          host: target.hostAddress,
          port: target.httpPort,
          path: '/transfer/upload',
        );
        final uploadReq = await client.postUrl(uploadUri);
        uploadReq.contentLength = entry.offer.sizeBytes;
        uploadReq.headers.set('x-session-id', sessionId);
        uploadReq.headers.set('x-transfer-token', transferToken);
        uploadReq.headers.set('x-file-id', entry.offer.fileId);
        uploadReq.headers.set(
          'x-file-name',
          Uri.encodeComponent(entry.offer.fileName),
        );

        await for (final chunk in entry.file.openRead()) {
          if (_sendCancelRequested) {
            uploadReq.abort();
            await _notifyRemoteCancel(target, sessionId);
            _emitProgress(
              TransferProgressSnapshot(
                phase: TransferPhase.cancelled,
                direction: TransferDirection.sending,
                peerName: target.deviceName,
                currentFileName: entry.offer.fileName,
                currentFileIndex: i + 1,
                totalFiles: prepared.length,
                bytesTransferred: cumulativeSent,
                totalBytes: totalBytes,
              ),
            );
            return false;
          }

          uploadReq.add(chunk);
          cumulativeSent += chunk.length;
          final elapsedSec = sw.elapsedMilliseconds / 1000.0;
          final speed = elapsedSec > 0.05 ? cumulativeSent / elapsedSec : 0.0;

          _emitProgress(
            TransferProgressSnapshot(
              phase: TransferPhase.transferring,
              direction: TransferDirection.sending,
              peerName: target.deviceName,
              currentFileName: entry.offer.fileName,
              currentFileIndex: i + 1,
              totalFiles: prepared.length,
              bytesTransferred: cumulativeSent,
              totalBytes: totalBytes,
              speedBytesPerSec: speed,
            ),
          );
        }

        if (_sendCancelRequested) {
          uploadReq.abort();
          await _notifyRemoteCancel(target, sessionId);
          _emitProgress(
            TransferProgressSnapshot(
              phase: TransferPhase.cancelled,
              direction: TransferDirection.sending,
              peerName: target.deviceName,
              currentFileName: entry.offer.fileName,
              currentFileIndex: i + 1,
              totalFiles: prepared.length,
              bytesTransferred: cumulativeSent,
              totalBytes: totalBytes,
            ),
          );
          return false;
        }

        final uploadResp = await uploadReq.close();
        final uploadBody = await utf8.decoder.bind(uploadResp).join();
        if (uploadResp.statusCode != HttpStatus.ok) {
          String? remoteError;
          try {
            final decoded = jsonDecode(uploadBody);
            if (decoded is Map<String, dynamic>) {
              remoteError = decoded['error']?.toString();
            }
          } catch (_) {}
          throw StateError(
            remoteError ??
                'Upload rejected for ${entry.offer.fileName} (HTTP ${uploadResp.statusCode}).',
          );
        }
      }

      _emitProgress(
        TransferProgressSnapshot(
          phase: TransferPhase.completed,
          direction: TransferDirection.sending,
          peerName: target.deviceName,
          currentFileName: prepared.last.offer.fileName,
          currentFileIndex: prepared.length,
          totalFiles: prepared.length,
          bytesTransferred: totalBytes,
          totalBytes: totalBytes,
          importedCount: prepared.length,
        ),
      );
      return true;
    } catch (e) {
      if (_sendCancelRequested) {
        await _notifyRemoteCancel(target, sessionId);
        _emitProgress(
          TransferProgressSnapshot(
            phase: TransferPhase.cancelled,
            direction: TransferDirection.sending,
            peerName: target.deviceName,
            totalFiles: prepared.length,
            totalBytes: totalBytes,
          ),
        );
      } else {
        final message = e is SocketException
            ? 'Could not connect to ${target.deviceName}. Make sure both devices are on the same local Wi-Fi and allow SpotyFa through the firewall if prompted.'
            : e.toString();
        _emitProgress(
          TransferProgressSnapshot(
            phase: TransferPhase.failed,
            direction: TransferDirection.sending,
            peerName: target.deviceName,
            totalFiles: prepared.length,
            totalBytes: totalBytes,
            errorMessage: message,
          ),
        );
      }
      return false;
    } finally {
      if (_activeClient == client) {
        _activeClient = null;
      }
      client.close(force: false);
    }
  }

  Future<void> _notifyRemoteCancel(
    DiscoveredPeerDevice target,
    String sessionId,
  ) async {
    final cancelClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2);
    try {
      final cancelUri = Uri(
        scheme: 'http',
        host: target.hostAddress,
        port: target.httpPort,
        path: '/transfer/cancel',
      );
      final req = await cancelClient.postUrl(cancelUri);
      req.headers.set('x-session-id', sessionId);
      final resp = await req.close();
      await resp.drain<void>();
    } catch (_) {
    } finally {
      cancelClient.close(force: true);
    }
  }

  void cancelActiveTransfer() {
    _sendCancelRequested = true;
    for (final s in _approvedSessions.values) {
      s.cancelled = true;
    }
    try {
      _activeClient?.close(force: true);
    } catch (_) {}
    _activeClient = null;
  }

  void resetProgress() {
    if (_progress.phase != TransferPhase.transferring &&
        _progress.phase != TransferPhase.awaitingApproval) {
      _emitProgress(const TransferProgressSnapshot());
    }
  }

  File? _resolveLocalFile(String rawUri) {
    if (rawUri.trim().isEmpty) return null;
    try {
      final parsed = Uri.tryParse(rawUri);
      if (parsed != null && parsed.scheme == 'file') {
        return File.fromUri(parsed);
      }
      if (parsed == null || parsed.scheme.isEmpty) {
        return File(rawUri);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _cleanupAllPartFiles() async {
    for (final part in List<File>.from(_activeTempPartFiles)) {
      await _deleteFileQuietly(part);
    }
    _activeTempPartFiles.clear();
  }

  Future<void> _deleteFileQuietly(File file) async {
    try {
      if (file.existsSync()) {
        await file.delete();
      }
    } catch (_) {}
  }

  void _writeJson(
    HttpResponse response,
    int status,
    Map<String, dynamic> body,
  ) {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    response.close();
  }

  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    await stopAll();
    await _peersController.close();
    await _progressController.close();
    await _incomingOfferController.close();
    await _songImportedController.close();
  }
}

class _PreparedSendFile {
  final TransferFileOffer offer;
  final File file;

  const _PreparedSendFile({required this.offer, required this.file});
}
