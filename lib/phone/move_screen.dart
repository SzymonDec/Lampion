import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'dialogs.dart';
import '../core/event_map.dart';
import 'map_view.dart';
import 'my_position.dart';
import '../core/spot.dart';
import 'spot_store.dart';
import '../core/texts.dart';

/// Moves one flag: the user moves the map until the cross is right.
///
/// Closes with true if the flag was moved.
class MoveScreen extends StatefulWidget {
  const MoveScreen({
    super.key,
    required this.flag,
    required this.others,
    required this.store,
    required this.map,
    required this.me,
    required this.start,
  });

  final Spot flag;

  /// The other flags, which are shown on the map too.
  final List<Spot> others;

  final SpotStore store;
  final SavedMap map;

  /// Belongs to the map screen, which starts and stops it.
  final MyPosition me;

  /// Where the cross is at first.
  final MapMiddle start;

  @override
  State<MoveScreen> createState() => _MoveScreenState();
}

class _MoveScreenState extends State<MoveScreen> {
  final _mapView = GlobalKey<MapViewState>();

  /// The place under the cross.
  late final _cross = ValueNotifier<Place>(widget.start.place);

  /// False until the user has moved the cross. Then there is nothing to save.
  bool _changed = false;
  bool _saving = false;

  @override
  void dispose() {
    _cross.dispose();
    super.dispose();
  }

  void _useMyPosition() {
    final fix = widget.me.best;
    if (fix == null) {
      _showShortly(Texts.looking);
    } else if (!widget.map.map.contains(fix.lat, fix.lon)) {
      _showShortly(Texts.outside);
    } else {
      _changed = true;
      _mapView.currentState?.centre(fix.lat, fix.lon);
    }
  }

  Future<void> _setHere() async {
    if (_saving) return;
    if (!_changed) return Navigator.pop(context, false);
    final place = _cross.value;
    if (!widget.map.map.contains(place.lat, place.lon)) {
      _showShortly(Texts.crossOutside);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.store.update(widget.flag.id, (s) => s.movedTo(place));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      await showMessage(context, Texts.flagNotSaved, Texts.tryAgain(e));
    }
  }

  void _showShortly(String text) => showShortly(context, text);

  @override
  Widget build(BuildContext context) {
    final flag = widget.flag;
    return Scaffold(
      appBar: AppBar(title: Text(Texts.moving(flag.label))),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: ValueListenableBuilder(
                valueListenable: _cross,
                builder: (_, cross, _) => Text(
                  Texts.fromPlan(
                    metresBetween(flag.lat, flag.lon, cross.lat, cross.lon),
                  ),
                  style: const TextStyle(fontSize: 22),
                ),
              ),
            ),
            Expanded(
              child: ClipRect(
                child: ColoredBox(
                  color: Colors.white,
                  child: MapView(
                    key: _mapView,
                    saved: widget.map,
                    flags: widget.others,
                    me: widget.me,
                    start: widget.start,
                    startClose: true,
                    cross: flag.label,
                    oldPlace: (lat: flag.lat, lon: flag.lon),
                    onMiddle: (place) => _cross.value = place,
                    onMovedByHand: () => _changed = true,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      // Short messages appear above this bar, not on top of the buttons.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              SmallButton(
                text: Texts.useMyPosition,
                onPressed: _saving ? null : _useMyPosition,
              ),
              BigButton(
                text: Texts.setHere,
                onPressed: _saving ? null : _setHere,
                height: 72,
              ),
              SmallButton(
                text: Texts.cancel,
                onPressed: _saving ? null : () => Navigator.pop(context, false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
