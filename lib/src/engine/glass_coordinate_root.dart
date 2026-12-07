import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Makes the glass below measure its shader, pass and clip coordinates from
/// this widget instead of the screen while [enabled].
///
/// Enable it while an ancestor rasterizes this subtree offscreen with its
/// origin at this widget, as `SnapshotWidget` does during a route transition.
/// The offscreen image then holds glass that refracts the content painted
/// before it inside this subtree, as the live glass would at that position,
/// and any ancestor transform can move the image without repainting the
/// glass. It is treated like the unscaled subpass of a filtered
/// `RenderTransform`.
///
/// While disabled it is a plain proxy. Do not enable it for a subtree that is
/// composited live: the glass would read the wrong part of the backdrop.
class GlassCoordinateRoot extends SingleChildRenderObjectWidget {
  /// Creates a coordinate root around [child].
  const GlassCoordinateRoot({
    required this.enabled,
    required super.child,
    super.key,
  });

  /// Whether the glass below measures from this widget.
  final bool enabled;

  @override
  RenderGlassCoordinateRoot createRenderObject(BuildContext context) =>
      RenderGlassCoordinateRoot(enabled: enabled);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGlassCoordinateRoot renderObject,
  ) {
    renderObject.enabled = enabled;
  }
}

/// Render object for [GlassCoordinateRoot].
class RenderGlassCoordinateRoot extends RenderProxyBox {
  /// Creates the coordinate root render object.
  RenderGlassCoordinateRoot({required bool enabled}) : _enabled = enabled;

  bool _enabled;

  /// See [GlassCoordinateRoot.enabled].
  bool get enabled => _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    // Every glass below measured against the other origin. Repaint it all in
    // the frame that switches, before an ancestor rasterizes this subtree.
    void visit(RenderObject child) {
      child
        ..markNeedsPaint()
        ..visitChildren(visit);
    }

    visitChildren(visit);
    markNeedsPaint();
  }

  /// Nearest enabled coordinate root above [node], or `null`.
  static RenderGlassCoordinateRoot? enclosing(RenderObject node) {
    for (var n = node.parent; n != null; n = n.parent) {
      if (n is RenderGlassCoordinateRoot && n.enabled) return n;
    }
    return null;
  }
}
