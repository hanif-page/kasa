import 'package:flutter/widgets.dart';

/// Kasa 4/8px spacing grid tokens.
abstract final class KasaSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  static const double sidebarWidth = 248;
}

/// Kasa corner radius scale.
abstract final class KasaRadii {
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double pill = 999;

  static final BorderRadius smAll = BorderRadius.circular(sm);
  static final BorderRadius mdAll = BorderRadius.circular(md);
  static final BorderRadius lgAll = BorderRadius.circular(lg);
  static final BorderRadius pillAll = BorderRadius.circular(pill);
}

/// Responsive layout breakpoints matching Figma Phone / Tablet / Desktop Web.
abstract final class KasaBreakpoints {
  static const double phoneMax = 767;
  static const double tabletMax = 1199;

  static bool isPhone(double width) => width <= phoneMax;
  static bool isTablet(double width) => width > phoneMax && width <= tabletMax;
  static bool isDesktop(double width) => width > tabletMax;
}
