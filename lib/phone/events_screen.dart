import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'dialogs.dart';
import 'list_screen.dart';
import 'spot_store.dart';
import '../core/texts.dart';
import '../core/version.dart';

/// What a file has in it. One file can have both.
enum FileKind { map, flags }

/// What the user calls this event.
String nameOf(SavedEvent event) =>
    event.name.isEmpty ? Texts.noName : event.name;

/// Every event on this phone. A tap opens one and goes back to the map. The
/// buttons below load a file: the map screen gets a [FileKind] and does it.
class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key, required this.store});

  final SpotStore store;

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  List<SavedEvent> _events = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final events = await widget.store.events();
      if (mounted) setState(() => _events = events);
    } catch (e) {
      await _showProblem(Texts.eventsNotRead, e);
    }
  }

  Future<void> _showProblem(String title, Object error) async {
    if (mounted) await showMessage(context, title, Texts.tryAgain(error));
  }

  /// Back to the map. After a double tap this screen is closed already, and
  /// then the map must not close too.
  void _close([FileKind? load]) {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    Navigator.pop(context, load);
  }

  Future<void> _open(SavedEvent event) async {
    try {
      await widget.store.openEvent(event.id);
      _close();
    } catch (e) {
      await _showProblem(Texts.notOpened, e);
    }
  }

  Future<void> _delete(SavedEvent event) async {
    if (!await askUser(
      context,
      title: Texts.deleteTitle(nameOf(event)),
      text: Texts.deleteText,
      yes: Texts.delete,
      no: Texts.keep,
    )) {
      return;
    }
    // Something here is nowhere else, so we ask again, with other words.
    if (!event.isSent) {
      if (!mounted) return;
      final sure = await askUser(
        context,
        title: Texts.reallyDelete,
        text: Texts.reallyDeleteText(hungText(flagsOf(event.spots))),
        yes: Texts.deleteForever,
        no: Texts.keep,
      );
      if (!sure) return;
    }
    try {
      await widget.store.deleteEvent(event.id);
    } catch (e) {
      await _showProblem(Texts.notDeleted, e);
    }
    await _load();
  }

  Future<void> _newEvent() async {
    try {
      await widget.store.newEvent();
      _close();
    } catch (e) {
      await _showProblem(Texts.notStarted, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(Texts.events)),
    // Large already. Even larger would leave no room for the events.
    bottomNavigationBar: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: SafeArea(child: _loadFiles()),
    ),
    body: SafeArea(
      child: ListView.separated(
        itemCount: _events.length + 1,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          if (i == _events.length) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                Texts.version(version),
                style: const TextStyle(fontSize: 16),
              ),
            );
          }
          final event = _events[i];
          return ListTile(
            onTap: () => _open(event),
            minTileHeight: 96,
            title: Text(
              nameOf(event),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              [
                hungText(flagsOf(event.spots)),
                if (event.unreadable > 0) Texts.cantShow(event.unreadable),
                if (event.isOpen) Texts.open,
                if (!event.isSent) Texts.changesNotSent,
              ].join('\n'),
              style: const TextStyle(fontSize: 18),
            ),
            trailing: IconButton(
              onPressed: () => _delete(event),
              tooltip: Texts.delete,
              iconSize: 32,
              icon: const Icon(Icons.delete_outline),
            ),
          );
        },
      ),
    ),
  );

  Widget _loadFiles() {
    final open = _events.where((e) => e.isOpen).firstOrNull;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(
            Texts.loadFor(open == null ? Texts.newEvent : nameOf(open)),
            style: const TextStyle(fontSize: 20),
          ),
          Row(
            spacing: 8,
            children: [
              for (final (text, kind) in [
                (Texts.loadMap, FileKind.map),
                (Texts.loadFlags, FileKind.flags),
              ])
                WideButton(text, () => _close(kind)),
            ],
          ),
          if (open != null)
            SmallButton(text: Texts.startNewEvent, onPressed: _newEvent),
        ],
      ),
    );
  }
}
