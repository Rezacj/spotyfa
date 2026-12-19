# SpotyFa Background Audio & Media Notifications - Implementation Plan

## Root Cause Analysis

Based on thorough codebase inspection, the following issues cause the Xiaomi crash:

### 1. CRITICAL: File URI Inaccessibility for MediaSession Artwork
- `ArtworkCache.getArtworkFileUri()` returns `file://` URIs to private app directory
- Android 10+ scoped storage prevents system processes (MediaSession, NotificationManager) from accessing these
- Crash occurs ~1 second after playback when notification tries to display artwork

### 2. CRITICAL: Vector Drawable Notification Icon
- `ic_stat_music_note.xml` is a VectorDrawable
- Xiaomi/MIUI/HyperOS has known issues rendering VectorDrawables in notification icons
- Causes `Resources$NotFoundException` or rendering crash

### 3. AndroidManifest Missing Configurations
- No `android:foregroundServiceType="mediaPlayback"` on service (already there but need to verify)
- Missing Android 13+ notification permission handling
- Missing Android 14+ FOREGROUND_SERVICE_MEDIA_PLAYBACK permission
- No explicit notification channel creation before service start

### 4. AudioService Configuration Gaps
- AudioServiceConfig uses notification channel ID but channel not explicitly created
- Missing proper artwork URI handling for MediaSession

## Implementation Plan

### Phase 1: Fix Artwork URI System (CRITICAL)
1. Create FileProvider for artwork content URIs
2. Modify `ArtworkCache.getArtworkFileUri()` to return `content://` URIs via FileProvider
3. Add FileProvider to AndroidManifest
4. Ensure artwork files are fully written before exposing URIs

### Phase 2: Fix Notification Icon (CRITICAL)
1. Create proper monochrome PNG notification icons for all densities
2. Replace VectorDrawable with PNG resources
3. Update AudioServiceConfig to use mipmap resource
4. Add R8/ProGuard rules to preserve notification icons

### Phase 3: AndroidManifest & Permissions
1. Verify and fix AndroidManifest.xml for all Android versions
2. Add required permissions for Android 13/14
3. Ensure proper service declaration with correct exported attributes
4. Add notification channel creation code

### Phase 4: AudioService & MediaSession Hardening
1. Add explicit notification channel creation
2. Improve MediaItem artwork handling with fallback
3. Add error boundaries around notification operations
4. Ensure single AudioService initialization

### Phase 5: Testing & Verification
1. Run flutter analyze
2. Build debug APK
3. Test on emulator and physical devices
4. Verify all scenarios in checklist

## Files to Modify

### Dart Files:
1. `lib/core/utils/artwork_cache.dart` - Fix artwork URI generation
2. `lib/data/datasources/local/audio_player_service.dart` - Add notification channel creation, improve error handling
3. `lib/main.dart` - Ensure proper initialization order

### Android Files:
1. `android/app/src/main/AndroidManifest.xml` - Add FileProvider, verify permissions
2. `android/app/src/main/res/mipmap-*/ic_stat_music_note.png` - Create PNG notification icons
3. `android/app/src/main/res/xml/file_paths.xml` - FileProvider paths
4. `android/app/proguard-rules.pro` - Preserve notification icons

### New Files:
1. `android/app/src/main/res/xml/file_paths.xml` - FileProvider configuration
2. PNG icon files for all densities

## Key Technical Decisions

1. **Use FileProvider for artwork** - Standard Android approach for sharing files with system components
2. **PNG notification icons** - Better compatibility than VectorDrawable across all manufacturers
3. **Preserve existing architecture** - No replacement with just_audio_background or Media3
4. **No manufacturer-specific code** - Follow standard Android APIs only