import 'package:flutter/material.dart';

/// Desktop layout helpers.
///
/// One breakpoint for the whole app: [kDesktopBreakpoint]. The shell's
/// mobile/desktop switch (bottom NavigationBar vs NavigationRail), the
/// content grids and the centred two-column pages all read the same
/// value, so the navigation and the content flip at the same width.
/// The shell used to switch at 800 while content switched at 1024,
/// which left a 800–1024 band with a desktop rail around phone-style
/// single-column content — a half-desktop mode nobody asked for.

/// The single desktop breakpoint, in logical pixels.
const double kDesktopBreakpoint = 1024;

/// True on a desktop-sized window.
bool isDesktopLayout(BuildContext context) =>
    MediaQuery.of(context).size.width >= kDesktopBreakpoint;

/// Centres [child] with a max width on wide screens instead of letting
/// it stretch full-width; on phones it is a plain pass-through.
class CenteredContent extends StatelessWidget {
  const CenteredContent({super.key, required this.child, this.maxWidth = 1000});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < kDesktopBreakpoint) return child;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );
      },
    );
  }
}

/// Two side-by-side columns on wide screens, one stacked column on
/// phones. Used for the episode media-info sections and the download
/// detail info blocks.
class ResponsiveTwoColumn extends StatelessWidget {
  const ResponsiveTwoColumn({
    super.key,
    required this.first,
    required this.second,
    this.spacing = 16,
  });

  final Widget first;
  final Widget second;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < kDesktopBreakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              SizedBox(height: spacing),
              second,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            SizedBox(width: spacing),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

/// Grid column count that grows on wide screens: 2 on phones,
/// 4 on desktop. Mobile behaviour is unchanged.
int gridColumnsForWidth(double width) =>
    width >= kDesktopBreakpoint ? 4 : 2;
