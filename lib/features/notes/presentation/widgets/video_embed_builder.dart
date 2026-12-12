import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../../../core/providers.dart';

class VideoEmbedBuilder extends EmbedBuilder {
  @override
  String get key => 'video';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final videoUrl = embedContext.node.value.data?.toString() ?? '';
    return _CachedVideoEmbedWidget(videoUrl: videoUrl);
  }
}

class _CachedVideoEmbedWidget extends ConsumerStatefulWidget {
  final String videoUrl;
  const _CachedVideoEmbedWidget({required this.videoUrl});

  @override
  ConsumerState<_CachedVideoEmbedWidget> createState() =>
      _CachedVideoEmbedWidgetState();
}

class _CachedVideoEmbedWidgetState
    extends ConsumerState<_CachedVideoEmbedWidget> {
  Future<File>? _fileFuture;

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void didUpdateWidget(covariant _CachedVideoEmbedWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      _loadFile();
    }
  }

  void _loadFile() {
    final mediaService = ref.read(mediaStorageServiceProvider);
    final key = ref.read(masterPasswordServiceProvider).activeKey;
    _fileFuture = () async {
      final rawFile = await mediaService.resolveMediaFile(widget.videoUrl);
      return await mediaService.getDecryptedFile(rawFile, key: key);
    }();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File>(
      future: _fileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData &&
            snapshot.data!.existsSync()) {
          return VideoPlayerWidget(file: snapshot.data!);
        }
        if (snapshot.hasError) {
          return const ListTile(
            leading: Icon(Icons.error_outline, color: Colors.red),
            title: Text("Failed to load video"),
          );
        }
        return const SizedBox(
          height: 120,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(height: 8),
                Text(
                  "Decrypting video...",
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class VideoPlayerWidget extends StatefulWidget {
  final File file;

  const VideoPlayerWidget({super.key, required this.file});

  @override
  State<VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<VideoPlayerWidget> {
  late VideoPlayerController _controller;
  bool _initialized = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _controller.dispose();
      _initialized = false;
      _hasError = false;
      _initPlayer();
    }
  }

  Future<void> _initPlayer() async {
    _controller = VideoPlayerController.file(widget.file);
    try {
      await _controller.initialize();
      if (mounted) {
        setState(() {
          _initialized = true;
        });
      }
    } catch (e) {
      debugPrint("Error initializing video player: $e");
      if (mounted) {
        setState(() {
          _hasError = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _shareVideo(BuildContext context) async {
    try {
      if (!await widget.file.exists()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Video file is not available. Please re-open the note.',
              ),
            ),
          );
        }
        return;
      }
      if (!context.mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final origin = (box != null && box.hasSize && !box.size.isEmpty)
          ? box.localToGlobal(Offset.zero) & box.size
          : (MediaQuery.maybeOf(context) != null
              ? Rect.fromLTWH(
                  MediaQuery.of(context).size.width / 2,
                  MediaQuery.of(context).size.height / 2,
                  1,
                  1,
                )
              : const Rect.fromLTWH(0, 0, 100, 100));
      await Share.shareXFiles(
        [XFile(widget.file.path)],
        text: p.basename(widget.file.path),
        sharePositionOrigin: origin,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to share video: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return Container(
        height: 120,
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black12,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.videocam_off_outlined, color: Colors.grey, size: 36),
              SizedBox(height: 8),
              Text(
                "Unable to preview video",
                style: TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    if (!_initialized) {
      return Container(
        height: 200,
        color: Colors.black12,
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    final rawAspect = _controller.value.aspectRatio;
    final safeAspectRatio = (rawAspect > 0 && rawAspect.isFinite)
        ? rawAspect
        : (16 / 9);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: AspectRatio(
              aspectRatio: safeAspectRatio,
              child: VideoPlayer(_controller),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: IconButton(
                icon: const Icon(Icons.share, color: Colors.white, size: 20),
                tooltip: 'Share Video',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(8),
                onPressed: () => _shareVideo(context),
              ),
            ),
          ),
          Positioned(
            bottom: 8,
            right: 8,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(
                    _controller.value.isPlaying
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_filled,
                    color: Colors.white,
                    size: 32,
                  ),
                  onPressed: () {
                    setState(() {
                      if (_controller.value.isPlaying) {
                        _controller.pause();
                      } else {
                        _controller.play();
                      }
                    });
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
