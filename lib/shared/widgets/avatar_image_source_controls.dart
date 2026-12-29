import 'package:flutter/material.dart';

import '../theme/colmenis_icons.dart';
import 'ios_glass_navigation_button.dart';
import 'avatar_editor_options.dart';
import 'avatar_editor_option_button.dart';
import '../l10n/l10n.dart';

/// Camera and photo-library actions shared by avatar editors.
class AvatarImageSourceControls extends StatelessWidget {
  const AvatarImageSourceControls({
    super.key,
    required this.height,
    required this.isPicking,
    required this.onCamera,
    required this.onLibrary,
  });

  final double height;
  final bool isPicking;
  final VoidCallback onCamera;
  final VoidCallback onLibrary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          const Spacer(),
          AvatarEditorOptions(
            options: [
              _ImageSourceOption(
                key: const ValueKey('image-source-camera'),
                icon: ColmenisIcons.camera,
                iosIcon: IosGlassNavigationIcon.camera,
                label: l10n.commonCamera,
                onTap: isPicking ? null : onCamera,
                labelMaxWidth: 96,
              ),
              _ImageSourceOption(
                key: const ValueKey('image-source-library'),
                icon: ColmenisIcons.images,
                iosIcon: IosGlassNavigationIcon.photoLibrary,
                label: l10n.commonPhotoLibrary,
                onTap: isPicking ? null : onLibrary,
                labelMaxWidth: 104,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ImageSourceOption extends StatelessWidget {
  const _ImageSourceOption({
    super.key,
    required this.icon,
    required this.iosIcon,
    required this.label,
    required this.onTap,
    required this.labelMaxWidth,
  });

  final IconData icon;
  final IosGlassNavigationIcon iosIcon;
  final String label;
  final VoidCallback? onTap;
  final double labelMaxWidth;

  @override
  Widget build(BuildContext context) => AvatarEditorOptionButton(
    icon: icon,
    iosIcon: iosIcon,
    label: label,
    selected: false,
    onTap: onTap,
    labelMaxWidth: labelMaxWidth,
  );
}
