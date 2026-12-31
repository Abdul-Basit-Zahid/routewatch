import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Plays the intro video on a loop, without sound. If it cannot play, [fallback] is shown.
class IntroVideo extends StatefulWidget {
  final Widget fallback;
  const IntroVideo({super.key, required this.fallback});

  @override
  State<IntroVideo> createState() => _IntroVideoState();
}

class _IntroVideoState extends State<IntroVideo> {
  VideoPlayerController? video;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final player = VideoPlayerController.asset('assets/video/intro.mp4');
      await player.initialize();
      await player.setVolume(0);
      await player.setLooping(true);
      await player.play();
      if (!mounted) return await player.dispose();
      setState(() => video = player);
    } catch (_) {
      // A video that will not play is not worth stopping for.
    }
  }

  @override
  void dispose() {
    video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = video;
    if (player == null) return widget.fallback;
    return SizedBox(
      height: 180,
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player)),
        ),
      ),
    );
  }
}
