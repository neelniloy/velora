import 'package:flutter/widgets.dart';

/// 4-point grid (design guide §6). Use only these steps.
abstract final class Space {
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x8 = 32.0;
  static const x12 = 48.0;

  /// Screen side padding.
  static const screen = EdgeInsets.symmetric(horizontal: x4);
}

abstract final class Radii {
  static const chip = 8.0;
  static const control = 10.0; // buttons, inputs
  static const card = 12.0;
  static const sheet = 16.0; // bottom sheets (top corners), dialogs
  static const panel = 20.0; // Management Home panels only
  static const tile = 18.0; // stat tiles and panels inside a card
  static const cardLg = 24.0; // soft cards (reference UI)
  static const pill = 999.0;
}

/// The one shadow soft cards use: wide and faint, warm-tinted.
abstract final class Shadows {
  static const card = [
    BoxShadow(color: Color(0x0D3B2F17), blurRadius: 24, offset: Offset(0, 8)),
  ];
  static const nav = [
    BoxShadow(color: Color(0x33022A20), blurRadius: 24, offset: Offset(0, 10)),
  ];
}

abstract final class Sizes {
  static const touchTarget = 48.0;
  static const circleButton = 48.0;
  static const navBar = 64.0;
  static const navGap = 12.0; // floating bar above the safe area
  static const buttonLg = 52.0;
  static const buttonMd = 44.0;
  static const buttonSm = 36.0;
  static const input = 52.0;
  static const iconBar = 24.0; // tab bar, app bar
  static const icon = 20.0; // list rows, buttons
  static const iconSm = 16.0; // inline with text
}
