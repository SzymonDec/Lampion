import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'my_position.dart';
import '../core/spot.dart';
import 'spot_store.dart';
import '../core/texts.dart';

/// A finger is wide. A tap this close to a flag, in dp, means that flag.
/// Together it is a circle of 56 dp around each flag.
const touchRadius = 28.0;

/// People also tap the name beside the circle, which is about this wide.
const labelWidth = 32.0;

/// "Find me" and a tap in the list zoom in until about this many metres fit
/// on the screen. They never zoom out.
const closeMetres = 400.0;

/// The middle of the map on the screen, and how much the map is zoomed.
typedef MapMiddle = ({Place place, double zoom});

/// The map with the flags and the user on it. It can be moved and zoomed.
///
/// There are two ways to say where something is: in pixels of the picture,
/// and in dp on the screen. [TransformationController] turns the first into
/// the second. Only the picture is zoomed. Flags are drawn above it, so they
/// always have the same size.
class MapView extends StatefulWidget {
  const MapView({
    super.key,
    required this.saved,
    required this.flags,
    required this.me,
    this.onTap,
    this.chosenId,
    this.start,
    this.startClose = false,
    this.cross,
    this.oldPlace,
    this.onMiddle,
    this.onMovedByHand,
  });

  final SavedMap saved;
  final List<Spot> flags;
  final MyPosition me;

  /// Called with the flags under the finger, the nearest first. Often empty.
  final void Function(List<Spot> flags)? onTap;

  /// The flag that was chosen in the list. It gets a yellow ring.
  final String? chosenId;

  /// Where the map starts. Null shows all of it.
  final MapMiddle? start;

  /// Zooms in at the start as "Find me" does, if [start] shows more than that.
  final bool startClose;

  /// A cross in the middle of the screen, with this text beside it. It never
  /// moves: the user moves the map under it. Null means no cross.
  final String? cross;

  /// A pale circle, where the flag was planned that is being moved.
  final Place? oldPlace;

  /// Called with the place under the cross each time it changes.
  final void Function(Place middle)? onMiddle;

  /// Called when the user starts to move or zoom the map with their fingers.
  final VoidCallback? onMovedByHand;

  @override
  State<MapView> createState() => MapViewState();
}

class MapViewState extends State<MapView> {
  /// Where the map is now, and how much it is zoomed. Made when we know the
  /// size of the screen.
  _View? _view;
  Size _size = Size.zero;

  @override
  void didUpdateWidget(MapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.saved.picture.path == widget.saved.picture.path) return;
    // This is another map: show all of it, and forget the old picture.
    final oldView = _view;
    _view = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => oldView?.dispose());
    FileImage(oldWidget.saved.picture).evict();
  }

  @override
  void dispose() {
    _view?.dispose();
    super.dispose();
  }

  /// The whole map fits on the screen.
  double get _minZoom => min(
    _size.width / widget.saved.map.width,
    _size.height / widget.saved.map.height,
  );

  double get _closeZoom =>
      _size.width * widget.saved.map.metresPerPixel / closeMetres;

  double get _maxZoom => max(5, max(_closeZoom, _minZoom) * 2);

  /// What is in the middle of the screen now. Null before the first drawing.
  MapMiddle? get middle {
    final view = _view;
    if (view == null) return null;
    final p = view.toScene(_size.center(Offset.zero));
    return (
      place: widget.saved.map.toPosition(p.dx, p.dy),
      zoom: view.value.getMaxScaleOnAxis(),
    );
  }

  void _onView() {
    if (middle case (:final place, zoom: _)) widget.onMiddle?.call(place);
  }

  /// The map gets smaller when the keyboard opens. The same place must stay in
  /// the middle, or the cross would suddenly point at another one.
  void _resize(Size size) {
    final view = _view;
    if (view == null) {
      _size = size;
      _view = _View(_firstView())..addListener(_onView);
    } else if (size != _size) {
      final point = view.toScene(_size.center(Offset.zero));
      _size = size;
      final zoom = max(view.value.getMaxScaleOnAxis(), _minZoom);
      view.changeQuietly(_lookAt(point, zoom));
    }
  }

  Matrix4 _firstView() {
    final map = widget.saved.map;
    final start = widget.start;
    if (start == null) {
      return _lookAt(Offset(map.width / 2, map.height / 2), _minZoom);
    }
    final close = widget.startClose ? _closeZoom : 0.0;
    final zoom = max(start.zoom, close).clamp(_minZoom, _maxZoom);
    return _lookAt(_onPicture(start.place.lat, start.place.lon), zoom);
  }

  Offset _onPicture(double lat, double lon) {
    final p = widget.saved.map.toPixel(lat, lon);
    return Offset(p.x, p.y);
  }

  /// Puts a position in the middle of the screen, once.
  void centre(double lat, double lon) {
    final view = _view;
    if (view == null) return;
    final zoom = max(view.value.getMaxScaleOnAxis(), _closeZoom);
    view.value = _lookAt(_onPicture(lat, lon), min(zoom, _maxZoom));
  }

  /// The view that has [point] of the picture in the middle of the screen.
  Matrix4 _lookAt(Offset point, double zoom) {
    final move = _size.center(Offset.zero) - point * zoom;
    return Matrix4.identity()
      ..translateByDouble(move.dx, move.dy, 0, 1)
      ..scaleByDouble(zoom, zoom, zoom, 1);
  }

  void _onTapUp(TapUpDetails details) {
    final onTap = widget.onTap;
    if (onTap == null) return;
    final near = <(double, Spot)>[];
    for (final flag in widget.flags) {
      if (flag.kind != Kind.flag) continue;
      final (:lat, :lon) = flag.place;
      final onScreen = MatrixUtils.transformPoint(
        _view!.value,
        _onPicture(lat, lon),
      );
      final off = details.localPosition - onScreen;
      // A tap on the name counts as a tap on the circle.
      final dx = off.dx > 0 ? max(0.0, off.dx - labelWidth) : off.dx;
      final distance = Offset(dx, off.dy).distance;
      if (distance <= touchRadius) near.add((distance, flag));
    }
    near.sort((a, b) => a.$1.compareTo(b.$1));
    onTap([for (final (_, flag) in near) flag]);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // No room at all, for example on a small phone held sideways.
        if (constraints.biggest.isEmpty) return const SizedBox.shrink();
        _resize(constraints.biggest);
        final view = _view!;
        final oldPlace = widget.oldPlace;
        final cross = widget.cross;
        return Stack(
          children: [
            GestureDetector(
              onTapUp: _onTapUp,
              child: InteractiveViewer(
                transformationController: view,
                constrained: false,
                minScale: _minZoom,
                maxScale: _maxZoom,
                // Enough room to put even a corner of the map in the middle.
                boundaryMargin: EdgeInsets.all(_size.longestSide / _minZoom),
                onInteractionStart: (_) => widget.onMovedByHand?.call(),
                child: _Picture(widget.saved),
              ),
            ),
            // Fingers go through these layers, to the map below them.
            if (oldPlace != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: OldPlacePainter(
                      view,
                      _onPicture(oldPlace.lat, oldPlace.lon),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: MePainter(view, widget.me, widget.saved),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Flow(
                  delegate: _FlagPlaces(view, [
                    for (final flag in widget.flags)
                      _onPicture(flag.place.lat, flag.place.lon),
                  ]),
                  children: [
                    for (final flag in widget.flags)
                      FlagMark(flag, chosen: flag.id == widget.chosenId),
                  ],
                ),
              ),
            ),
            if (cross != null)
              Positioned.fill(child: IgnorePointer(child: MapCross(cross))),
          ],
        );
      },
    );
  }
}

/// Like [TransformationController], but it can also change without telling
/// anyone. We need that while the screen is being built.
class _View extends TransformationController {
  _View(this._value) : super(_value);

  Matrix4 _value;

  @override
  Matrix4 get value => _value;

  @override
  set value(Matrix4 value) {
    if (value == _value) return;
    _value = value;
    notifyListeners();
  }

  void changeQuietly(Matrix4 value) => _value = value;
}

class _Picture extends StatelessWidget {
  const _Picture(this.saved);

  final SavedMap saved;

  @override
  Widget build(BuildContext context) => Image.file(
    saved.picture,
    width: saved.map.width.toDouble(),
    height: saved.map.height.toDouble(),
    fit: BoxFit.fill,
    // Keeps thin contours visible when the map is small on the screen.
    filterQuality: FilterQuality.medium,
    errorBuilder: (_, _, _) => const Center(
      child: Text(Texts.mapNotRead, style: TextStyle(fontSize: 20)),
    ),
  );
}

/// Puts each flag at its place on the screen, again and again while the map
/// moves. [Flow] can do that without building the flags again.
class _FlagPlaces extends FlowDelegate {
  _FlagPlaces(this.view, this.onPicture) : super(repaint: view);

  final TransformationController view;
  final List<Offset> onPicture;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    // A little larger than the screen, for flags that are partly on it.
    final visible = (Offset.zero & context.size).inflate(200);
    for (final (i, point) in onPicture.indexed) {
      final p = MatrixUtils.transformPoint(view.value, point);
      if (!visible.contains(p)) continue;
      // The middle of the circle must be exactly at the place of the flag.
      context.paintChild(
        i,
        transform: Matrix4.translationValues(
          p.dx - FlagMark.size / 2,
          p.dy - context.getChildSize(i)!.height / 2,
          0,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_FlagPlaces old) => true;
}

/// A flag on the map. Not hung: an empty circle with its name. Hung: a filled
/// circle with a tick and the code. A start is a triangle and a finish is two
/// circles, as on every orienteering map.
class FlagMark extends StatelessWidget {
  const FlagMark(this.flag, {super.key, this.chosen = false});

  static const size = 30.0;

  final Spot flag;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    const purple = Color(0xFFA000A0);
    const green = Color(0xFF00701A);
    final hung = flag.status != Status.planned;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          // The ring is outside the circle, so the circle stays the same size.
          foregroundDecoration: BoxDecoration(
            shape: BoxShape.circle,
            border: chosen
                ? Border.all(
                    color: Colors.yellow,
                    width: 7,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  )
                : null,
          ),
          decoration: flag.kind == Kind.start
              ? null
              : BoxDecoration(
                  shape: BoxShape.circle,
                  color: hung ? green : null,
                  border: Border.all(
                    color: hung ? Colors.white : purple,
                    width: 3,
                  ),
                ),
          child: switch (flag.kind) {
            Kind.start => const Icon(
              Icons.change_history,
              size: size,
              color: purple,
            ),
            Kind.finish => const Icon(
              Icons.circle_outlined,
              size: 20,
              color: purple,
            ),
            _ when hung => const Icon(
              Icons.check,
              size: 20,
              color: Colors.white,
            ),
            _ => null,
          },
        ),
        const SizedBox(width: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: chosen ? Colors.yellow : const Color(0xD9FFFFFF),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            flag.label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: hung ? green : purple,
            ),
          ),
        ),
      ],
    );
  }
}

/// Draws the user: a blue dot, with a circle as large as GPS may be wrong.
class MePainter extends CustomPainter {
  MePainter(this.view, this.me, this.saved)
    : super(repaint: Listenable.merge([view, me]));

  final TransformationController view;
  final MyPosition me;
  final SavedMap saved;

  /// Where the dot is on the screen, or null if we don't know.
  Offset? get dot {
    final fix = me.fix;
    if (fix == null) return null;
    final p = saved.map.toPixel(fix.lat, fix.lon);
    return MatrixUtils.transformPoint(view.value, Offset(p.x, p.y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final dot = this.dot;
    if (dot == null) return;
    canvas.clipRect(Offset.zero & size);
    final radius =
        me.fix!.accuracy /
        saved.map.metresPerPixel *
        view.value.getMaxScaleOnAxis();
    const blue = Color(0xFF1565C0);
    canvas
      ..drawCircle(dot, radius, Paint()..color = blue.withValues(alpha: 0.15))
      ..drawCircle(
        dot,
        radius,
        Paint()
          ..color = blue
          ..style = PaintingStyle.stroke,
      )
      ..drawCircle(dot, 11, Paint()..color = Colors.white)
      ..drawCircle(dot, 8, Paint()..color = blue);
  }

  @override
  bool shouldRepaint(MePainter old) => true;
}

/// The cross in the middle of the map, and the name of the flag beside it.
class MapCross extends StatelessWidget {
  const MapCross(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      const CustomPaint(size: Size.square(80), painter: _CrossPainter()),
      if (text.isNotEmpty)
        // The text is above the cross and to the right, not on top of it.
        FractionalTranslation(
          translation: const Offset(0.5, -0.5),
          child: Padding(
            padding: const EdgeInsets.only(left: 32, bottom: 32),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _CrossPainter extends CustomPainter {
  const _CrossPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    // White under black, so it can be seen on every colour of the map.
    for (final (color, extra) in [(Colors.white, 4.0), (Colors.black, 0.0)]) {
      final line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 + extra;
      canvas.drawCircle(middle, FlagMark.size / 2, line);
      for (final side in const [
        Offset(1, 0),
        Offset(-1, 0),
        Offset(0, 1),
        Offset(0, -1),
      ]) {
        canvas.drawLine(
          middle + side * (FlagMark.size / 2),
          middle + side * (size.width / 2),
          line,
        );
      }
      canvas.drawCircle(middle, 2 + extra / 2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_CrossPainter old) => false;
}

/// Draws a pale circle where the flag was planned.
class OldPlacePainter extends CustomPainter {
  OldPlacePainter(this.view, this.onPicture) : super(repaint: view);

  final TransformationController view;
  final Offset onPicture;

  Offset get onScreen => MatrixUtils.transformPoint(view.value, onPicture);

  @override
  void paint(Canvas canvas, Size size) {
    const purple = Color(0xFFA000A0);
    canvas
      ..clipRect(Offset.zero & size)
      ..drawCircle(
        onScreen,
        FlagMark.size / 2,
        Paint()..color = purple.withValues(alpha: 0.2),
      )
      ..drawCircle(
        onScreen,
        FlagMark.size / 2,
        Paint()
          ..color = purple.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(OldPlacePainter old) => true;
}
