import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:volume_controller/volume_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MediaGalleryApp());
}

class MediaGalleryApp extends StatelessWidget {
  const MediaGalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'معرض الوسائط',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0E0E12),
        colorScheme: const ColorScheme.dark(
          primary: Colors.redAccent,
          secondary: Colors.redAccent,
        ),
      ),
      home: const HomeShellScreen(),
    );
  }
}

String formatDuration(Duration duration) {
  final int totalSeconds = duration.inSeconds.clamp(0, 999999);
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:' '${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({super.key});

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  int _navIndex = 0;

  Set<String> _favVideos = {};
  Set<String> _favPhotos = {};
  Set<String> _favAudios = {};

  static const String _favVideosKey = 'fav_videos_v1';
  static const String _favPhotosKey = 'fav_photos_v1';
  static const String _favAudiosKey = 'fav_audios_v1';

  @override
  void initState() {
    super.initState();
    _loadAllFavorites();
  }

  Future<void> _loadAllFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _favVideos = (prefs.getStringList(_favVideosKey) ?? []).toSet();
      _favPhotos = (prefs.getStringList(_favPhotosKey) ?? []).toSet();
      _favAudios = (prefs.getStringList(_favAudiosKey) ?? []).toSet();
    });
  }

  Future<void> _toggleVideoFav(String id) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (_favVideos.contains(id)) {
        _favVideos.remove(id);
      } else {
        _favVideos.add(id);
      }
    });
    await prefs.setStringList(_favVideosKey, _favVideos.toList());
  }

  Future<void> _togglePhotoFav(String id) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (_favPhotos.contains(id)) {
        _favPhotos.remove(id);
      } else {
        _favPhotos.add(id);
      }
    });
    await prefs.setStringList(_favPhotosKey, _favPhotos.toList());
  }

  Future<void> _toggleAudioFav(String id) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (_favAudios.contains(id)) {
        _favAudios.remove(id);
      } else {
        _favAudios.add(id);
      }
    });
    await prefs.setStringList(_favAudiosKey, _favAudios.toList());
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      VideosTabScreen(
        isTabActive: _navIndex == 0,
        favoriteIds: _favVideos,
        onToggleFavorite: _toggleVideoFav,
      ),
      PhotosTabScreen(
        favoriteIds: _favPhotos,
        onToggleFavorite: _togglePhotoFav,
      ),
      AudiosTabScreen(
        favoriteIds: _favAudios,
        onToggleFavorite: _toggleAudioFav,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _navIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        backgroundColor: const Color(0xFF15151C),
        indicatorColor: Colors.redAccent.withOpacity(0.22),
        onDestinationSelected: (idx) {
          setState(() => _navIndex = idx);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library, color: Colors.redAccent),
            label: 'فيديوهات',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library, color: Colors.redAccent),
            label: 'صور',
          ),
          NavigationDestination(
            icon: Icon(Icons.headphones_outlined),
            selectedIcon: Icon(Icons.headphones, color: Colors.redAccent),
            label: 'أصوات',
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 1) قسم الفيديوهات: تصفح طولي + إيماءات + اسم ومدة + مفضلة منفصلة
// ============================================================================

class VideosTabScreen extends StatefulWidget {
  final bool isTabActive;
  final Set<String> favoriteIds;
  final ValueChanged<String> onToggleFavorite;

  const VideosTabScreen({
    super.key,
    required this.isTabActive,
    required this.favoriteIds,
    required this.onToggleFavorite,
  });

  @override
  State<VideosTabScreen> createState() => _VideosTabScreenState();
}

class _VideosTabScreenState extends State<VideosTabScreen> {
  final PageController _pageController = PageController();
  List<AssetEntity> _allVideos = [];
  bool _showOnlyFavorites = false;
  bool _isLoading = true;
  int _currentIndex = 0;

  List<AssetEntity> get _displayedVideos {
    if (_showOnlyFavorites) {
      return _allVideos.where((v) => widget.favoriteIds.contains(v.id)).toList();
    }
    return _allVideos;
  }

  @override
  void initState() {
    super.initState();
    _loadVideos();
  }

  Future<void> _loadVideos() async {
    final perm = await PhotoManager.requestPermissionExtend();
    if (!perm.isAuth && !perm.hasAccess) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      onlyAll: true,
    );
    if (paths.isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final count = await paths.first.assetCountAsync;
    final list = await paths.first.getAssetListRange(start: 0, end: count);
    if (mounted) {
      setState(() {
        _allVideos = list;
        _isLoading = false;
      });
    }
  }

  void _switchMode(bool favoritesOnly) {
    setState(() {
      _showOnlyFavorites = favoritesOnly;
      _currentIndex = 0;
    });
    if (_pageController.hasClients && _displayedVideos.isNotEmpty) {
      _pageController.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final videos = _displayedVideos;

    if (_showOnlyFavorites && videos.isNotEmpty && _currentIndex >= videos.length) {
      _currentIndex = videos.length - 1;
    }

    return Stack(
      children: [
        if (_isLoading)
          const Center(child: CircularProgressIndicator(color: Colors.white))
        else if (videos.isEmpty)
          Center(
            child: Text(
              _showOnlyFavorites
                  ? 'لا توجد فيديوهات في المفضلة بعد'
                  : 'لا توجد فيديوهات على الهاتف',
              style: const TextStyle(color: Colors.white70, fontSize: 16),
            ),
          )
        else
          PageView.builder(
            controller: _pageController,
            scrollDirection: Axis.vertical,
            itemCount: videos.length,
            onPageChanged: (index) => setState(() => _currentIndex = index),
            itemBuilder: (context, index) {
              final asset = videos[index];
              final isFav = widget.favoriteIds.contains(asset.id);
              return VideoReelItem(
                key: ValueKey('${asset.id}_$_showOnlyFavorites'),
                asset: asset,
                isActive: widget.isTabActive && index == _currentIndex,
                isFavorite: isFav,
                onToggleFavorite: () => widget.onToggleFavorite(asset.id),
              );
            },
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _SubTabChip(
                  label: 'الكل (${_allVideos.length})',
                  selected: !_showOnlyFavorites,
                  onTap: () => _switchMode(false),
                ),
                const SizedBox(width: 20),
                _SubTabChip(
                  label: 'مفضلة الفيديو (${widget.favoriteIds.length})',
                  selected: _showOnlyFavorites,
                  onTap: () => _switchMode(true),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SubTabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SubTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.redAccent.withOpacity(0.85) : Colors.black54,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.white70,
            fontSize: 13,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

class VideoReelItem extends StatefulWidget {
  final AssetEntity asset;
  final bool isActive;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;

  const VideoReelItem({
    super.key,
    required this.asset,
    required this.isActive,
    required this.isFavorite,
    required this.onToggleFavorite,
  });

  @override
  State<VideoReelItem> createState() => _VideoReelItemState();
}

class _VideoReelItemState extends State<VideoReelItem> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _isFastForwarding = false;
  String? _hudText;
  Timer? _hudTimer;
  double? _lastDoubleTapX;

  double _brightness = 0.5;
  double _volume = 0.5;
  double? _dragStartY;
  double? _dragStartValue;
  bool _isAdjustingBrightness = false;
  bool _isAdjustingVolume = false;

  @override
  void initState() {
    super.initState();
    _initController();
    _initSystemLevels();
  }

  Future<void> _initSystemLevels() async {
    try {
      _brightness = await ScreenBrightness().application;
      _volume = await VolumeController().getVolume();
    } catch (_) {}
  }

  Future<void> _initController() async {
    final File? file = await widget.asset.file;
    if (file == null || !mounted) return;

    final controller = VideoPlayerController.file(file);
    await controller.initialize();
    await controller.setLooping(true);

    if (!mounted) {
      await controller.dispose();
      return;
    }

    setState(() {
      _controller = controller;
      _initialized = true;
    });

    if (widget.isActive) {
      await controller.play();
    }
  }

  @override
  void didUpdateWidget(covariant VideoReelItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller != null && _initialized) {
      if (widget.isActive && !oldWidget.isActive) {
        _controller!.play();
      } else if (!widget.isActive && oldWidget.isActive) {
        _controller!.pause();
        _controller!.setPlaybackSpeed(1.0);
        setState(() => _isFastForwarding = false);
      }
    }
  }

  void _showHud(String text) {
    _hudTimer?.cancel();
    setState(() => _hudText = text);
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hudText = null);
    });
  }

  Future<void> _seekBy(int seconds) async {
    if (_controller == null || !_initialized) return;
    final current = await _controller!.position ?? Duration.zero;
    final total = _controller!.value.duration;
    var target = current + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > total) target = total;
    await _controller!.seekTo(target);
    _showHud(seconds > 0 ? 'تقديم +${seconds}ث' : 'ترجيع ${seconds}ث');
  }

  void _handleDoubleTap(double screenWidth) {
    final dx = _lastDoubleTapX ?? (screenWidth * 0.5);
    if (dx > screenWidth * 0.55) {
      _seekBy(10);
    } else if (dx < screenWidth * 0.45) {
      _seekBy(-10);
    } else {
      _seekBy(10);
    }
  }

  void _startLongPressSpeed() {
    if (_controller == null || !_initialized) return;
    _controller!.setPlaybackSpeed(2.0);
    setState(() => _isFastForwarding = true);
  }

  void _endLongPressSpeed() {
    if (_controller == null || !_initialized) return;
    _controller!.setPlaybackSpeed(1.0);
    setState(() => _isFastForwarding = false);
  }

  void _onVerticalDragStart(DragStartDetails details, double screenWidth) {
    final x = details.globalPosition.dx;
    _dragStartY = details.globalPosition.dy;

    if (x < screenWidth * 0.4) {
      _isAdjustingBrightness = true;
      _isAdjustingVolume = false;
      _dragStartValue = _brightness;
    } else if (x > screenWidth * 0.6) {
      _isAdjustingVolume = true;
      _isAdjustingBrightness = false;
      _dragStartValue = _volume;
    } else {
      _isAdjustingBrightness = false;
      _isAdjustingVolume = false;
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double screenHeight) async {
    if (_dragStartY == null || _dragStartValue == null) return;
    final delta = (_dragStartY! - details.globalPosition.dy) / (screenHeight * 0.5);
    final nextVal = (_dragStartValue! + delta).clamp(0.0, 1.0);

    if (_isAdjustingBrightness) {
      _brightness = nextVal;
      try {
        await ScreenBrightness().setApplicationScreenBrightness(_brightness);
      } catch (_) {}
      _showHud('السطوع: ${(_brightness * 100).round()}%');
    } else if (_isAdjustingVolume) {
      _volume = nextVal;
      try {
        VolumeController().setVolume(_volume, showSystemUI: false);
      } catch (_) {}
      _showHud('الصوت: ${(_volume * 100).round()}%');
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    _dragStartY = null;
    _dragStartValue = null;
    _isAdjustingBrightness = false;
    _isAdjustingVolume = false;
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final fileName = widget.asset.title ?? 'فيديو';
    final durationText = formatDuration(widget.asset.videoDuration);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_controller == null || !_initialized) return;
        if (_controller!.value.isPlaying) {
          _controller!.pause();
          _showHud('إيقاف مؤقت');
        } else {
          _controller!.play();
          _showHud('تشغيل');
        }
      },
      onDoubleTapDown: (d) => _lastDoubleTapX = d.globalPosition.dx,
      onDoubleTap: () => _handleDoubleTap(size.width),
      onLongPressStart: (_) => _startLongPressSpeed(),
      onLongPressEnd: (_) => _endLongPressSpeed(),
      onVerticalDragStart: (d) => _onVerticalDragStart(d, size.width),
      onVerticalDragUpdate: (d) => _onVerticalDragUpdate(d, size.height),
      onVerticalDragEnd: _onVerticalDragEnd,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_initialized && _controller != null)
            Center(
              child: AspectRatio(
                aspectRatio: _controller!.value.aspectRatio,
                child: VideoPlayer(_controller!),
              ),
            )
          else
            const Center(
              child: CircularProgressIndicator(color: Colors.white54),
            ),
          if (_isFastForwarding)
            Positioned(
              top: 110,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.72),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fast_forward, color: Colors.amber, size: 20),
                      SizedBox(width: 6),
                      Text(
                        'تسريع 2x',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_hudText != null && !_isFastForwarding)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _hudText!,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
            ),
          Positioned(
            right: 14,
            bottom: 115,
            child: Column(
              children: [
                IconButton(
                  iconSize: 40,
                  onPressed: widget.onToggleFavorite,
                  icon: Icon(
                    widget.isFavorite ? Icons.favorite : Icons.favorite_border,
                    color: widget.isFavorite ? Colors.redAccent : Colors.white,
                  ),
                ),
                const Text('مفضلة', style: TextStyle(color: Colors.white, fontSize: 12)),
              ],
            ),
          ),
          Positioned(
            left: 14,
            right: 80,
            bottom: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'المدة: $durationText',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          if (_initialized && _controller != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: VideoProgressIndicator(
                _controller!,
                allowScrubbing: true,
                colors: const VideoProgressColors(
                  playedColor: Colors.redAccent,
                  bufferedColor: Colors.white30,
                  backgroundColor: Colors.white12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2) قسم الصور: عرض شبكة + معاينة + مفضلة منفصلة للصور
// ============================================================================

class PhotosTabScreen extends StatefulWidget {
  final Set<String> favoriteIds;
  final ValueChanged<String> onToggleFavorite;

  const PhotosTabScreen({
    super.key,
    required this.favoriteIds,
    required this.onToggleFavorite,
  });

  @override
  State<PhotosTabScreen> createState() => _PhotosTabScreenState();
}

class _PhotosTabScreenState extends State<PhotosTabScreen> {
  List<AssetEntity> _allPhotos = [];
  bool _showOnlyFavorites = false;
  bool _isLoading = true;

  List<AssetEntity> get _displayedPhotos {
    if (_showOnlyFavorites) {
      return _allPhotos.where((p) => widget.favoriteIds.contains(p.id)).toList();
    }
    return _allPhotos;
  }

  @override
  void initState() {
    super.initState();
    _loadPhotos();
  }

  Future<void> _loadPhotos() async {
    final perm = await PhotoManager.requestPermissionExtend();
    if (!perm.isAuth && !perm.hasAccess) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: true,
    );
    if (paths.isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final count = await paths.first.assetCountAsync;
    final list = await paths.first.getAssetListRange(start: 0, end: count);
    if (mounted) {
      setState(() {
        _allPhotos = list;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = _displayedPhotos;

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _SubTabChip(
                  label: 'كل الصور (${_allPhotos.length})',
                  selected: !_showOnlyFavorites,
                  onTap: () => setState(() => _showOnlyFavorites = false),
                ),
                const SizedBox(width: 16),
                _SubTabChip(
                  label: 'مفضلة الصور (${widget.favoriteIds.length})',
                  selected: _showOnlyFavorites,
                  onTap: () => setState(() => _showOnlyFavorites = true),
                ),
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Colors.white))
                : photos.isEmpty
                    ? Center(
                        child: Text(
                          _showOnlyFavorites
                              ? 'لا توجد صور في المفضلة بعد'
                              : 'لا توجد صور على الهاتف',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.all(6),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                        ),
                        itemCount: photos.length,
                        itemBuilder: (context, index) {
                          final asset = photos[index];
                          final isFav = widget.favoriteIds.contains(asset.id);
                          return GestureDetector(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => PhotoViewerScreen(
                                    asset: asset,
                                    isFavorite: isFav,
                                    onToggleFavorite: () => widget.onToggleFavorite(asset.id),
                                  ),
                                ),
                              );
                            },
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                AssetEntityImage(
                                  asset: asset,
                                  fit: BoxFit.cover,
                                ),
                                Positioned(
                                  right: 4,
                                  top: 4,
                                  child: GestureDetector(
                                    onTap: () => widget.onToggleFavorite(asset.id),
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Icon(
                                        isFav ? Icons.favorite : Icons.favorite_border,
                                        size: 18,
                                        color: isFav ? Colors.redAccent : Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class AssetEntityImage extends StatelessWidget {
  final AssetEntity asset;
  final BoxFit fit;

  const AssetEntityImage({
    super.key,
    required this.asset,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<dynamic>(
      future: asset.thumbnailDataWithSize(const ThumbnailSize(400, 400)),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.done && snap.data != null) {
          return Image.memory(snap.data!, fit: fit);
        }
        return Container(color: Colors.white10);
      },
    );
  }
}

class PhotoViewerScreen extends StatefulWidget {
  final AssetEntity asset;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;

  const PhotoViewerScreen({
    super.key,
    required this.asset,
    required this.isFavorite,
    required this.onToggleFavorite,
  });

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late bool _isFav;
  File? _file;

  @override
  void initState() {
    super.initState();
    _isFav = widget.isFavorite;
    _loadFile();
  }

  Future<void> _loadFile() async {
    final f = await widget.asset.file;
    if (mounted) setState(() => _file = f);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.asset.title ?? 'صورة';
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        title: Text(title, style: const TextStyle(fontSize: 15)),
        actions: [
          IconButton(
            onPressed: () {
              widget.onToggleFavorite();
              setState(() => _isFav = !_isFav);
            },
            icon: Icon(
              _isFav ? Icons.favorite : Icons.favorite_border,
              color: _isFav ? Colors.redAccent : Colors.white,
            ),
          ),
        ],
      ),
      body: Center(
        child: _file != null
            ? InteractiveViewer(child: Image.file(_file!))
            : const CircularProgressIndicator(color: Colors.white),
      ),
    );
  }
}

// ============================================================================
// 3) قسم الأصوات: بأسلوب Lark Player + اسم ومدة + مفضلة منفصلة للأصوات
// ============================================================================

class AudiosTabScreen extends StatefulWidget {
  final Set<String> favoriteIds;
  final ValueChanged<String> onToggleFavorite;

  const AudiosTabScreen({
    super.key,
    required this.favoriteIds,
    required this.onToggleFavorite,
  });

  @override
  State<AudiosTabScreen> createState() => _AudiosTabScreenState();
}

class _AudiosTabScreenState extends State<AudiosTabScreen> {
  final OnAudioQuery _audioQuery = OnAudioQuery();
  final AudioPlayer _player = AudioPlayer();

  List<SongModel> _allSongs = [];
  bool _showOnlyFavorites = false;
  bool _isLoading = true;
  SongModel? _currentSong;
  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _totalDuration = Duration.zero;

  List<SongModel> get _displayedSongs {
    if (_showOnlyFavorites) {
      return _allSongs.where((s) => widget.favoriteIds.contains(s.id.toString())).toList();
    }
    return _allSongs;
  }

  @override
  void initState() {
    super.initState();
    _initAudio();
  }

  Future<void> _initAudio() async {
    final hasPerm = await _audioQuery.permissionsStatus();
    if (!hasPerm) {
      await _audioQuery.permissionsRequest();
    }

    final songs = await _audioQuery.querySongs(
      sortType: SongSortType.DATE_ADDED,
      orderType: OrderType.DESC_OR_GREATER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );

    _player.playerStateStream.listen((state) {
      if (mounted) {
        setState(() {
          _isPlaying = state.playing;
        });
      }
    });

    _player.positionStream.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });

    _player.durationStream.listen((dur) {
      if (mounted && dur != null) setState(() => _totalDuration = dur);
    });

    if (mounted) {
      setState(() {
        _allSongs = songs;
        _isLoading = false;
      });
    }
  }

  Future<void> _playSong(SongModel song) async {
    try {
      setState(() {
        _currentSong = song;
        _totalDuration = Duration(milliseconds: song.duration ?? 0);
      });
      await _player.setAudioSource(AudioSource.uri(Uri.parse(song.uri ?? '')));
      await _player.play();
    } catch (_) {}
  }

  Future<void> _playNextOrPrev(int offset) async {
    final list = _displayedSongs;
    if (list.isEmpty || _currentSong == null) return;
    final idx = list.indexWhere((s) => s.id == _currentSong!.id);
    if (idx == -1) return;
    final nextIdx = (idx + offset).clamp(0, list.length - 1);
    await _playSong(list[nextIdx]);
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final songs = _displayedSongs;

    return SafeArea(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: Color(0xFF16161F),
              border: Border(bottom: BorderSide(color: Colors.white12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.music_note, color: Colors.redAccent),
                    SizedBox(width: 8),
                    Text(
                      'مشغل الصوتيات • Lark Style',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _SubTabChip(
                      label: 'كل المقاطع (${_allSongs.length})',
                      selected: !_showOnlyFavorites,
                      onTap: () => setState(() => _showOnlyFavorites = false),
                    ),
                    const SizedBox(width: 12),
                    _SubTabChip(
                      label: 'مفضلة الصوت (${widget.favoriteIds.length})',
                      selected: _showOnlyFavorites,
                      onTap: () => setState(() => _showOnlyFavorites = true),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Colors.white))
                : songs.isEmpty
                    ? Center(
                        child: Text(
                          _showOnlyFavorites
                              ? 'لا توجد مقاطع صوتية في المفضلة بعد'
                              : 'لا توجد ملفات صوتية على الهاتف',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      )
                    : ListView.separated(
                        itemCount: songs.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          color: Colors.white10,
                          indent: 64,
                        ),
                        itemBuilder: (context, index) {
                          final song = songs[index];
                          final idStr = song.id.toString();
                          final isFav = widget.favoriteIds.contains(idStr);
                          final isSelected = _currentSong?.id == song.id;
                          final durText = formatDuration(
                            Duration(milliseconds: song.duration ?? 0),
                          );

                          return ListTile(
                            onTap: () => _playSong(song),
                            leading: CircleAvatar(
                              backgroundColor: isSelected
                                  ? Colors.redAccent
                                  : Colors.white12,
                              child: Icon(
                                isSelected && _isPlaying
                                    ? Icons.graphic_eq
                                    : Icons.audiotrack,
                                color: Colors.white,
                              ),
                            ),
                            title: Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Text
