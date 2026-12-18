import 'package:flutter/widgets.dart';

/// Semantic viewport classes for responsive adaptation across compact phones
/// (`320x568`), standard phones (`360x800`, `390x844`), tablets (`768x1024`),
/// and desktop/laptop screens (`1024x768`, `1366x768`, `1920x1080`).
enum ScreenSizeClass { smallPhone, phone, tablet, desktop }

/// Centralized responsive breakpoint and sizing system for SpotyFa.
class ResponsiveLayout {
  final double width;
  final double height;
  final ScreenSizeClass sizeClass;

  const ResponsiveLayout._({
    required this.width,
    required this.height,
    required this.sizeClass,
  });

  static const double smallPhoneMaxWidth = 360.0;
  static const double tabletMinWidth = 600.0;
  static const double desktopMinWidth = 1024.0;

  static ResponsiveLayout fromConstraints(BoxConstraints constraints) {
    return fromSize(Size(constraints.maxWidth, constraints.maxHeight));
  }

  static ResponsiveLayout fromSize(Size size) {
    final w = size.width;
    final h = size.height;
    final ScreenSizeClass cls;
    if (w < smallPhoneMaxWidth) {
      cls = ScreenSizeClass.smallPhone;
    } else if (w < tabletMinWidth) {
      cls = ScreenSizeClass.phone;
    } else if (w < desktopMinWidth) {
      cls = ScreenSizeClass.tablet;
    } else {
      cls = ScreenSizeClass.desktop;
    }
    return ResponsiveLayout._(width: w, height: h, sizeClass: cls);
  }

  static ResponsiveLayout of(BuildContext context) {
    return fromSize(MediaQuery.sizeOf(context));
  }

  bool get isSmallPhone => sizeClass == ScreenSizeClass.smallPhone;
  bool get isPhone => sizeClass == ScreenSizeClass.phone;
  bool get isCompactPhone =>
      sizeClass == ScreenSizeClass.smallPhone ||
      sizeClass == ScreenSizeClass.phone;
  bool get isTablet => sizeClass == ScreenSizeClass.tablet;
  bool get isDesktop => sizeClass == ScreenSizeClass.desktop;
  bool get isLandscape => width > height * 1.05;

  /// Tablet screens use a compact NavigationRail; desktop screens show a full
  /// side navigation drawer/panel; phones use bottom navigation.
  bool get useNavigationRail => isTablet;
  bool get useDesktopSidebar => isDesktop;
  bool get useBottomNav => isCompactPhone;

  /// Splits Player / Story Share into side-by-side layout when wide enough.
  bool get useSplitDetailLayout =>
      isDesktop || (isTablet && (width >= 760 || isLandscape));

  double get horizontalPadding {
    switch (sizeClass) {
      case ScreenSizeClass.smallPhone:
        return 12.0;
      case ScreenSizeClass.phone:
        return 16.0;
      case ScreenSizeClass.tablet:
        return 24.0;
      case ScreenSizeClass.desktop:
        return 28.0;
    }
  }

  double get contentMaxWidth {
    switch (sizeClass) {
      case ScreenSizeClass.smallPhone:
      case ScreenSizeClass.phone:
        return double.infinity;
      case ScreenSizeClass.tablet:
        return 900.0;
      case ScreenSizeClass.desktop:
        return width >= 1560 ? 1280.0 : 1120.0;
    }
  }

  int get albumGridColumns {
    if (width >= 1440) return 5;
    if (width >= 1120) return 4;
    if (width >= 760) return 3;
    return 2;
  }

  int get songGridColumns {
    if (width >= 1200) return 2;
    return 1;
  }

  double get miniPlayerMaxWidth => isCompactPhone ? double.infinity : 760.0;

  double get bottomClearance => isCompactPhone ? 150.0 : 104.0;

  double scaleSpacing(double base) {
    if (isSmallPhone) return (base * 0.82).clamp(2.0, base);
    return base;
  }

  double scaleFont(double base) {
    if (isSmallPhone) return (base * 0.90).clamp(10.0, base);
    return base;
  }
}
