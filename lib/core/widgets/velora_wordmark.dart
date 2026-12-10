import 'package:flutter/material.dart';

/// The client's Velora wordmark (design guide §2): emerald on light screens,
/// white on emerald ones (splash, alarm, hero). Never recoloured, stretched
/// or given effects: only its height is set, and the width follows.
class VeloraWordmark extends StatelessWidget {
  const VeloraWordmark({super.key, this.height = 40, this.light = false});

  final double height;

  /// The white version, for emerald backgrounds.
  final bool light;

  static const _primary = 'assets/images/velora_wordmark.png';
  static const _white = 'assets/images/velora_wordmark_white.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      light ? _white : _primary,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Velora',
    );
  }
}
