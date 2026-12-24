// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:whatsapp_clone/common/widgets/loader.dart';

/// Plays a video message. Uses Flutter's official video_player
/// (the old cached_video_player package was abandoned and no longer builds).
class CachedVideo extends StatefulWidget {
  final String videoUrl;
  const CachedVideo({
    Key? key,
    required this.videoUrl,
  }) : super(key: key);

  @override
  State<CachedVideo> createState() => _CachedVideoState();
}

class _CachedVideoState extends State<CachedVideo> {
  late VideoPlayerController _videoController;

  @override
  void initState() {
    super.initState();
    _videoController = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl))
      ..initialize().then((value) {
        if (mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _videoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final ready = _videoController.value.isInitialized;
      return AspectRatio(
        aspectRatio: ready ? _videoController.value.aspectRatio : 16 / 9,
        child: Stack(
          children: [
            ready ? VideoPlayer(_videoController) : const Loader(),
            Center(
              child: IconButton(
                iconSize: constraints.maxWidth / 7,
                onPressed: () {
                  setState(() {
                    _videoController.value.isPlaying
                        ? _videoController.pause()
                        : _videoController.play();
                  });
                },
                icon: _videoController.value.isPlaying
                    ? const Icon(Icons.pause_circle)
                    : const Icon(Icons.play_circle),
              ),
            ),
          ],
        ),
      );
    });
  }
}
