import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/platform/platform_capabilities.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/data/datasources/local/local_transfer_service.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/transfer_providers.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class LocalTransferScreen extends ConsumerStatefulWidget {
  const LocalTransferScreen({super.key});

  @override
  ConsumerState<LocalTransferScreen> createState() =>
      _LocalTransferScreenState();
}

class _LocalTransferScreenState extends ConsumerState<LocalTransferScreen> {
  DiscoveredPeerDevice? _lastSendTarget;
  List<SongModel> _lastSendSongs = const [];

  Future<void> _sendToPeer(
    DiscoveredPeerDevice peer,
    List<SongModel> songs,
  ) async {
    if (!mounted) return;
    setState(() {
      _lastSendTarget = peer;
      _lastSendSongs = List<SongModel>.unmodifiable(songs);
    });
    await ref
        .read(localTransferNotifierProvider.notifier)
        .sendSongs(target: peer, songs: songs);
  }

  Future<void> _selectAndSendSongs(DiscoveredPeerDevice peer, bool isEn) async {
    final songs = ref.read(songsListProvider).valueOrNull ?? const [];
    if (songs.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Your music library is empty.'
                : 'کتابخانه موسیقی شما خالی است.',
          ),
        ),
      );
      return;
    }

    final selected = await showGlassModalBottomSheet<List<SongModel>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SongPickerSheet(
        songs: songs,
        targetName: peer.deviceName,
        isEn: isEn,
      ),
    );

    if (selected == null || selected.isEmpty || !mounted) return;
    unawaited(_sendToPeer(peer, selected));
  }

  @override
  Widget build(BuildContext context) {
    final transferState = ref.watch(localTransferNotifierProvider);
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final responsive = ResponsiveLayout.of(context);
    final progress = transferState.progress;
    final canRetry =
        progress.direction == TransferDirection.sending &&
        (progress.phase == TransferPhase.failed ||
            progress.phase == TransferPhase.rejected ||
            progress.phase == TransferPhase.cancelled) &&
        _lastSendTarget != null &&
        _lastSendSongs.isNotEmpty;
    final lastTarget = _lastSendTarget;
    final lastSongs = _lastSendSongs;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          isEn ? 'Local Music Transfer' : 'انتقال موسیقی در شبکه محلی',
          style: AppTextStyles.titleLarge,
        ),
        actions: [
          if (transferState.isDiscovering)
            IconButton(
              icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
              tooltip: isEn ? 'Refresh Devices' : 'جستجوی مجدد',
              onPressed: () => ref
                  .read(localTransferNotifierProvider.notifier)
                  .refreshDevices(),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: responsive.isDesktop ? 820 : 680,
            ),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                responsive.horizontalPadding,
                12,
                responsive.horizontalPadding,
                32,
              ),
              children: [
                // Receive Mode Card
                GlassContainer(
                  solidColor: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: Icon(
                          Icons.wifi_tethering_rounded,
                          color: transferState.isHosting
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        title: Text(
                          isEn
                              ? 'Receive Mode (Visible on Wi-Fi)'
                              : 'حالت دریافت (قابل مشاهده در وای‌فای)',
                          style: AppTextStyles.titleMedium,
                        ),
                        subtitle: Text(
                          transferState.isHosting
                              ? (isEn
                                    ? 'Ready for nearby SpotyFa devices on same Wi-Fi'
                                    : 'آماده دریافت آهنگ از دستگاه‌های اسپاتیفا در همین شبکه')
                              : (isEn
                                    ? 'Turn on so another device can discover & send songs'
                                    : 'برای یافته‌شدن توسط دستگاه دیگر روی همین وای‌فای روشن کنید'),
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        activeThumbColor: AppColors.primary,
                        value: transferState.isHosting,
                        onChanged: (val) => ref
                            .read(localTransferNotifierProvider.notifier)
                            .toggleHosting(val),
                      ),
                    ],
                  ),
                ),
                if (isWindowsDesktop) ...[
                  const SizedBox(height: 12),
                  GlassContainer(
                    solidColor: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(18),
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.shield_outlined,
                          color: AppColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isEn
                                ? 'If Windows Firewall prompts, allow SpotyFa on Private networks. Transfers stay entirely on your local Wi-Fi and do not require internet or administrator privileges.'
                                : 'در صورت نمایش پیام Windows Firewall، SpotyFa را برای شبکه‌های خصوصی (Private) مجاز کنید. انتقال فقط روی وای‌فای محلی انجام می‌شود و به اینترنت یا دسترسی مدیر نیاز ندارد.',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // Active / Recent Transfer Progress Card
                if (progress.phase != TransferPhase.idle &&
                    progress.phase != TransferPhase.discovering) ...[
                  _TransferProgressCard(
                    progress: progress,
                    isEn: isEn,
                    onCancel: () => ref
                        .read(localTransferNotifierProvider.notifier)
                        .cancelActiveTransfer(),
                    onDismiss: () => ref
                        .read(localTransferNotifierProvider.notifier)
                        .resetProgress(),
                    onRetry: canRetry && lastTarget != null
                        ? () => unawaited(_sendToPeer(lastTarget, lastSongs))
                        : null,
                  ),
                  const SizedBox(height: 16),
                ],

                // Find Devices Control Card
                GlassContainer(
                  solidColor: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.devices_rounded,
                            color: AppColors.primary,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isEn
                                  ? 'Nearby Devices on Same Wi-Fi'
                                  : 'دستگاه‌های نزدیک در شبکه محلی',
                              style: AppTextStyles.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isEn
                            ? 'Open Local Music Transfer on both devices connected to the same Wi-Fi or hotspot. No internet required.'
                            : 'در هر دو دستگاهِ متصل به یک وای‌فای یا هات‌اسپات وارد این بخش شوید. بدون نیاز به اینترنت.',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () => ref
                                .read(localTransferNotifierProvider.notifier)
                                .findDevices(),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                            ),
                            icon: Icon(
                              transferState.isDiscovering
                                  ? Icons.radar_rounded
                                  : Icons.search_rounded,
                              size: 18,
                            ),
                            label: Text(
                              transferState.isDiscovering
                                  ? (isEn
                                        ? 'Scanning Wi-Fi...'
                                        : 'در حال جستجو...')
                                  : (isEn ? 'Find Devices' : 'یافتن دستگاه‌ها'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (transferState.isDiscovering)
                            OutlinedButton.icon(
                              onPressed: () => ref
                                  .read(localTransferNotifierProvider.notifier)
                                  .stopDiscovery(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                                side: const BorderSide(color: AppColors.border),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                              icon: const Icon(Icons.stop_rounded, size: 18),
                              label: Text(isEn ? 'Stop' : 'توقف'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Discovered Devices List
                if (transferState.devices.isEmpty)
                  GlassContainer(
                    solidColor: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(18),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 28,
                    ),
                    child: Column(
                      children: [
                        Icon(
                          transferState.isDiscovering
                              ? Icons.wifi_find_rounded
                              : Icons.phonelink_setup_rounded,
                          size: 40,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          transferState.isDiscovering
                              ? (isEn
                                    ? 'Looking for nearby SpotyFa devices...'
                                    : 'در حال یافتن دستگاه‌های اسپاتیفا در شبکه محلی...')
                              : (isEn
                                    ? 'Tap "Find Devices" to discover another SpotyFa player on your Wi-Fi.'
                                    : 'برای پیدا کردن دستگاه دیگر، دکمه «یافتن دستگاه‌ها» را بزنید.'),
                          style: AppTextStyles.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                else
                  GlassContainer(
                    solidColor: AppColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    child: Column(
                      children: [
                        for (
                          var i = 0;
                          i < transferState.devices.length;
                          i++
                        ) ...[
                          if (i > 0) const Divider(height: 1),
                          _PeerDeviceTile(
                            peer: transferState.devices[i],
                            isEn: isEn,
                            busy:
                                progress.phase == TransferPhase.transferring ||
                                progress.phase ==
                                    TransferPhase.awaitingApproval,
                            onSendTap: () => _selectAndSendSongs(
                              transferState.devices[i],
                              isEn,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PeerDeviceTile extends StatelessWidget {
  final DiscoveredPeerDevice peer;
  final bool isEn;
  final bool busy;
  final VoidCallback onSendTap;

  const _PeerDeviceTile({
    required this.peer,
    required this.isEn,
    required this.busy,
    required this.onSendTap,
  });

  @override
  Widget build(BuildContext context) {
    final IconData icon;
    switch (peer.platform.toLowerCase()) {
      case 'android':
        icon = Icons.phone_android_rounded;
        break;
      case 'windows':
      case 'macos':
      case 'linux':
        icon = Icons.laptop_mac_rounded;
        break;
      default:
        icon = Icons.devices_other_rounded;
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: CircleAvatar(
        backgroundColor: AppColors.primary.withValues(alpha: 0.16),
        child: Icon(icon, color: AppColors.primary, size: 22),
      ),
      title: Text(peer.deviceName, style: AppTextStyles.titleMedium),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              '${peer.platform} • ${peer.hostAddress}',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            isEn ? 'Online • Ready to receive' : 'آنلاین • آماده دریافت',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.primary,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      trailing: ElevatedButton.icon(
        onPressed: busy ? null : onSendTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        icon: const Icon(Icons.upload_rounded, size: 16),
        label: Text(
          isEn ? 'Send' : 'ارسال',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
      ),
    );
  }
}

class _TransferProgressCard extends StatelessWidget {
  final TransferProgressSnapshot progress;
  final bool isEn;
  final VoidCallback onCancel;
  final VoidCallback onDismiss;
  final VoidCallback? onRetry;

  const _TransferProgressCard({
    required this.progress,
    required this.isEn,
    required this.onCancel,
    required this.onDismiss,
    this.onRetry,
  });

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final isRunning =
        progress.phase == TransferPhase.transferring ||
        progress.phase == TransferPhase.awaitingApproval;
    final pct = (progress.progressFraction * 100).round();

    String statusText;
    Color accent = AppColors.primary;
    switch (progress.phase) {
      case TransferPhase.awaitingApproval:
        statusText = isEn
            ? 'Waiting for ${progress.peerName} to accept...'
            : 'در انتظار تایید ${progress.peerName}...';
        break;
      case TransferPhase.transferring:
        statusText = progress.direction == TransferDirection.sending
            ? (isEn
                  ? 'Sending to ${progress.peerName}...'
                  : 'در حال ارسال به ${progress.peerName}...')
            : (isEn
                  ? 'Receiving from ${progress.peerName}...'
                  : 'در حال دریافت از ${progress.peerName}...');
        break;
      case TransferPhase.completed:
        statusText = isEn
            ? 'Transfer completed (${progress.importedCount} track(s))'
            : 'انتقال با موفقیت انجام شد (${progress.importedCount} آهنگ)';
        break;
      case TransferPhase.rejected:
        accent = AppColors.error;
        statusText = isEn
            ? 'Transfer declined by receiver.'
            : 'انتقال توسط دستگاه مقابل رد شد.';
        break;
      case TransferPhase.cancelled:
        accent = AppColors.textSecondary;
        statusText = isEn ? 'Transfer cancelled.' : 'انتقال لغو شد.';
        break;
      case TransferPhase.failed:
        accent = AppColors.error;
        statusText =
            progress.errorMessage ??
            (isEn ? 'Transfer failed.' : 'خطا در انتقال فایل.');
        break;
      default:
        statusText = '';
    }

    return GlassContainer(
      solidColor: AppColors.surfaceElevated,
      borderRadius: BorderRadius.circular(18),
      borderColor: accent.withValues(alpha: 0.45),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  statusText,
                  style: AppTextStyles.titleMedium.copyWith(color: accent),
                ),
              ),
              if (isRunning)
                TextButton(
                  onPressed: onCancel,
                  child: Text(
                    isEn ? 'Cancel' : 'لغو',
                    style: const TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else ...[
                if (onRetry != null)
                  TextButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(
                      isEn ? 'Retry' : 'تلاش مجدد',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  onPressed: onDismiss,
                ),
              ],
            ],
          ),
          if (progress.currentFileName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${progress.currentFileIndex}/${progress.totalFiles} • ${progress.currentFileName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ],
          if (progress.totalBytes > 0) ...[
            const SizedBox(height: 10),
            Directionality(
              textDirection: TextDirection.ltr,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress.phase == TransferPhase.awaitingApproval
                      ? null
                      : progress.progressFraction,
                  minHeight: 6,
                  backgroundColor: Colors.white12,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_formatBytes(progress.bytesTransferred)} / ${_formatBytes(progress.totalBytes)} ($pct%)',
                    style: AppTextStyles.caption,
                  ),
                  if (progress.speedBytesPerSec > 0 && isRunning)
                    Text(
                      '${_formatBytes(progress.speedBytesPerSec.round())}/s',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SongPickerSheet extends StatefulWidget {
  final List<SongModel> songs;
  final String targetName;
  final bool isEn;

  const _SongPickerSheet({
    required this.songs,
    required this.targetName,
    required this.isEn,
  });

  @override
  State<_SongPickerSheet> createState() => _SongPickerSheetState();
}

class _SongPickerSheetState extends State<_SongPickerSheet> {
  final Set<int> _selectedIds = {};

  @override
  Widget build(BuildContext context) {
    final selectedSongs = widget.songs
        .where((s) => _selectedIds.contains(s.audioId))
        .toList();

    return SafeArea(
      child: DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (context, scrollController) {
          return Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textMuted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        widget.isEn
                            ? 'Send to ${widget.targetName}'
                            : 'ارسال به ${widget.targetName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.titleLarge,
                      ),
                    ),
                    ElevatedButton(
                      onPressed: selectedSongs.isEmpty
                          ? null
                          : () => Navigator.of(context).pop(selectedSongs),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.black,
                      ),
                      child: Text(
                        widget.isEn
                            ? 'Send (${selectedSongs.length})'
                            : 'ارسال (${selectedSongs.length})',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemExtent: 68.0,
                  itemCount: widget.songs.length,
                  itemBuilder: (context, index) {
                    final song = widget.songs[index];
                    final checked = _selectedIds.contains(song.audioId);
                    return CheckboxListTile(
                      value: checked,
                      activeColor: AppColors.primary,
                      checkColor: Colors.black,
                      secondary: ArtworkCache.buildArtwork(
                        song.audioId,
                        uri: song.uri,
                        title: song.title,
                        artist: song.artist,
                        size: 42,
                        borderRadius: 8,
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyLarge,
                      ),
                      subtitle: Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption,
                      ),
                      onChanged: (val) {
                        setState(() {
                          if (val == true) {
                            _selectedIds.add(song.audioId);
                          } else {
                            _selectedIds.remove(song.audioId);
                          }
                        });
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Global explicit receiver approval modal prompt used when another device
/// initiates a transfer to this player.
class IncomingTransferApprovalDialog extends StatelessWidget {
  final IncomingTransferOffer offer;
  final bool isEn;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const IncomingTransferApprovalDialog({
    super.key,
    required this.offer,
    required this.isEn,
    required this.onAccept,
    required this.onDecline,
  });

  String _formatTotalMb(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return GlassDialog(
      title: Text(
        isEn ? 'Incoming Music Transfer' : 'درخواست دریافت موسیقی',
        style: AppTextStyles.titleLarge,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEn
                ? '${offer.senderName} (${offer.senderPlatform}) wants to send ${offer.files.length} track(s) (${_formatTotalMb(offer.totalBytes)}):'
                : '${offer.senderName} (${offer.senderPlatform}) می‌خواهد ${offer.files.length} آهنگ (${_formatTotalMb(offer.totalBytes)}) ارسال کند:',
            style: AppTextStyles.bodyMedium,
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 160),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: offer.files.length,
              itemBuilder: (_, idx) {
                final f = offer.files[idx];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    '• ${f.fileName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: onDecline,
          child: Text(
            isEn ? 'Decline' : 'رد کردن',
            style: const TextStyle(color: AppColors.error),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.black,
          ),
          onPressed: onAccept,
          child: Text(
            isEn ? 'Accept' : 'پذیرفتن',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
