import 'package:flutter/material.dart';

import 'api.dart';
import 'motion.dart';

/// One grid cell: the photo, its video/live pill, favourite heart and selection check.
class Thumb extends StatelessWidget {
  const Thumb({
    super.key,
    required this.asset,
    this.selected = false,
    this.selecting = false,
    this.small = false,
    this.onTap,
    this.onLongPressStart,
    this.onLongPressMove,
  });
  final Asset asset;
  final bool selected, selecting, small;
  final VoidCallback? onTap;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final api = Api.current!;
    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        onLongPressStart: onLongPressStart,
        onLongPressMoveUpdate: onLongPressMove,
        child: AnimatedContainer(
          duration: durShort,
          curve: emphasized,
          color: selected ? scheme.primaryContainer : scheme.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedPadding(
                duration: durShort,
                curve: emphasized,
                padding: EdgeInsets.all(selected ? 8 : 0),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: selected ? 12 : 0),
                  duration: durShort,
                  curve: emphasized,
                  builder: (context, r, child) => ClipRRect(borderRadius: BorderRadius.circular(r), child: child),
                  child: Hero(
                    tag: asset.id,
                    child: Image.network(
                      api.thumb(asset.id),
                      headers: api.headers,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      frameBuilder: (context, child, frame, sync) => sync
                          ? child
                          : AnimatedOpacity(
                              opacity: frame == null ? 0 : 1,
                              duration: durMedium,
                              curve: emphasized,
                              child: child,
                            ),
                      errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: scheme.outline),
                    ),
                  ),
                ),
              ),
              if (!small && (asset.isVideo || asset.live != null))
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: asset.isVideo
                          ? Text(
                              formatDuration(asset.duration ?? 0),
                              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                color: Colors.white,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            )
                          : const Icon(Icons.motion_photos_on_outlined, size: 16, color: Colors.white),
                    ),
                  ),
                ),
              if (!small)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: AnimatedScale(
                    scale: asset.favorite ? 1 : 0,
                    duration: durShort,
                    curve: Curves.easeOutBack,
                    child: const Icon(Icons.favorite, size: 16, color: Colors.white, shadows: [Shadow(blurRadius: 4)]),
                  ),
                ),
              Positioned(
                left: 6,
                top: 6,
                child: AnimatedScale(
                  scale: selecting ? 1 : 0,
                  duration: durShort,
                  curve: emphasized,
                  child: AnimatedSwitcher(
                    duration: durShort,
                    transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                    child: DecoratedBox(
                      key: ValueKey(selected),
                      decoration: BoxDecoration(color: selected ? Colors.white : null, shape: BoxShape.circle),
                      child: Icon(
                        selected ? Icons.check_circle : Icons.radio_button_unchecked,
                        size: 22,
                        color: selected ? scheme.primary : Colors.white,
                        shadows: selected ? null : const [Shadow(blurRadius: 4)],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
