import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

// A page with premium glass is rasterized once by a SnapshotWidget (as a route
// transition does) and moved by an ancestor transform. With an enabled
// GlassCoordinateRoot the image must look like the live glass at the place it
// is shown, and moving it must not repaint the glass.
//
//   flutter test --enable-impeller test/renderer/snapshot_coordinate_root_test.dart

const _screenKey = ValueKey('screen');
const _size = Size(320, 240);

class _Stripes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const colors = [
      Color(0xFFE53935),
      Color(0xFF1E88E5),
      Color(0xFFFDD835),
      Color(0xFF43A047),
    ];
    for (var x = 0.0, i = 0; x < size.width; x += 12, i++) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, 12, size.height),
        Paint()..color = colors[i % colors.length],
      );
    }
  }

  @override
  bool shouldRepaint(_Stripes oldDelegate) => false;
}

Widget _glass({required bool seeded}) {
  const glass = AdaptiveGlass(
    shape: LiquidRoundedSuperellipse(borderRadius: 30),
    quality: GlassQuality.premium,
    useOwnLayer: true,
    allowElevation: false,
    clipBehavior: Clip.none,
    settings: LiquidGlassSettings(
      thickness: 30,
      blur: 0,
      lightIntensity: 0,
      shadowElevation: 0,
    ),
    child: SizedBox.expand(),
  );
  if (!seeded) return glass;
  // The application's Android surfaces seed a pass limited to the glass.
  return ClipRect(
    child: BackdropFilter(
      filter: const ColorFilter.matrix([
        1, 0, 0, 0, 0, //
        0, 1, 0, 0, 0, //
        0, 0, 1, 0, 0, //
        0, 0, 0, 1, 0, //
      ]),
      child: glass,
    ),
  );
}

Widget _page({required bool seeded}) => SizedBox.fromSize(
      size: _size,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _Stripes())),
          Positioned(
            left: 40,
            top: 60,
            width: 200,
            height: 80,
            child: _glass(seeded: seeded),
          ),
        ],
      ),
    );

Widget _screen({
  required double dx,
  required bool seeded,
  SnapshotController? controller,
}) {
  var page = _page(seeded: seeded);
  if (controller != null) {
    page = SnapshotWidget(
      controller: controller,
      mode: SnapshotMode.forced,
      child: GlassCoordinateRoot(
        enabled: controller.allowSnapshotting,
        child: page,
      ),
    );
  }
  return LiquidGlassWidgets.wrap(
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _screenKey,
          child: ColoredBox(
            color: const Color(0xFF202020),
            child: SizedBox.fromSize(
              size: _size,
              child: ClipRect(
                child: Transform.translate(offset: Offset(dx, 0), child: page),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<Uint8List> _pixels(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_screenKey),
  );
  final image = (await tester.runAsync(boundary.toImage))!;
  final rgba = (await tester.runAsync(image.toByteData))!;
  image.dispose();
  return rgba.buffer.asUint8List();
}

/// No channel may differ by more than [maxDiff]: a shifted matte or a pass
/// read from the wrong place moves whole regions by 100+ codes.
void _expectSameLook(Uint8List actual, Uint8List expected) {
  expect(actual.length, expected.length);
  var maxDiff = 0;
  var over = 0;
  for (var i = 0; i < expected.length; i++) {
    final d = (actual[i] - expected[i]).abs();
    if (d > maxDiff) maxDiff = d;
    if (d > 4) over++;
  }
  expect(maxDiff, lessThanOrEqualTo(4),
      reason: 'max channel diff $maxDiff, $over channels over 4');
}

void main() {
  final skip = !ui.ImageFilter.isShaderFilterSupported;

  Future<void> setUpGlass(WidgetTester tester) async {
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => LiquidGlassWidgets.initialize(
        enablePerformanceMonitor: false,
        warmUpMode: GlassWarmUpMode.always,
      ),
    );
  }

  Future<Uint8List> live(WidgetTester tester, double dx, bool seeded) async {
    await tester.pumpWidget(_screen(dx: dx, seeded: seeded));
    await tester.pumpAndSettle();
    return _pixels(tester);
  }

  testWidgets('the scene renders refracting glass', skip: skip,
      (tester) async {
    await setUpGlass(tester);
    final withGlass = await live(tester, 0, false);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: _screenKey,
            child: SizedBox.fromSize(
              size: _size,
              child: CustomPaint(painter: _Stripes()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final plain = await _pixels(tester);
    var changed = 0;
    for (var i = 0; i < plain.length; i++) {
      if ((plain[i] - withGlass[i]).abs() > 40) changed++;
    }
    expect(changed, greaterThan(2000));
  });

  for (final seeded in [false, true]) {
    for (final (start, end) in [
      (0.0, 0.0),
      (60.0, 60.0),
      (0.0, 90.0),
      (120.0, 30.0),
    ]) {
      testWidgets(
          '${seeded ? 'seeded ' : ''}snapshot taken at $start and shown at '
          '$end keeps the live look', skip: skip, (tester) async {
        await setUpGlass(tester);
        final reference = await live(tester, end, seeded);

        final controller = SnapshotController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _screen(dx: 0, seeded: seeded, controller: controller),
        );
        await tester.pumpAndSettle();
        controller.allowSnapshotting = true;
        await tester.pumpWidget(
          _screen(dx: start, seeded: seeded, controller: controller),
        );
        await tester.pump();
        await tester.pumpWidget(
          _screen(dx: end, seeded: seeded, controller: controller),
        );
        await tester.pump();
        // Moving the image must not dirty the glass inside it.
        expect(tester.binding.hasScheduledFrame, isFalse);
        final snapshot = await _pixels(tester);

        _expectSameLook(snapshot, reference);
      });
    }
  }
}
