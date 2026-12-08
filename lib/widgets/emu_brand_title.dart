import 'package:flutter/material.dart';

class EmuBrandTitle extends StatelessWidget {
  const EmuBrandTitle({
    super.key,
    this.screenTitle,
    this.iconSize = 34,
    this.foregroundColor,
  });

  final String? screenTitle;
  final double iconSize;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final onSurface =
        foregroundColor ?? Theme.of(context).colorScheme.onSurface;
    final subtitle = screenTitle == null
        ? 'Feel the Music'
        : '${screenTitle!} · Feel the Music';

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.asset(
            'assets/app_icon.png',
            width: iconSize,
            height: iconSize,
            cacheWidth: (iconSize * 2).round(),
            cacheHeight: (iconSize * 2).round(),
            fit: BoxFit.cover,
            semanticLabel: 'Emu Player app icon',
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Emu Player',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: onSurface.withValues(alpha: .62),
                  fontSize: 10,
                  letterSpacing: .2,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
