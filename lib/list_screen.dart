import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'camera.dart';
import 'dialogs.dart';
import 'flag_screen.dart';
import 'gps.dart';
import 'spot.dart';
import 'spot_store.dart';
import 'spots_csv.dart';

/// Lets the user choose a file. Gives null if they change their mind.
Future<Uint8List?> pickFileBytes() async {
  // Android doesn't always recognise .csv files, so we show every file.
  final file = await FilePicker.pickFile();
  return file?.readAsBytes();
}

/// The first screen: the flags in the saved list, or a button to open one.
class ListScreen extends StatefulWidget {
  const ListScreen({
    super.key,
    required this.store,
    this.gps = const Gps(),
    this.camera = const Camera(),
    this.pickFile = pickFileBytes,
  });

  final SpotStore store;
  final Gps gps;
  final Camera camera;

  /// Tests replace this, because they can't use the phone's file window.
  final Future<Uint8List?> Function() pickFile;

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  /// Every saved spot. Null until we have read them from the database.
  List<Spot>? _spots;

  /// True if the database could not be read.
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
    _saveLostPhoto();
  }

  /// Android may close Lampion while the camera is open. The photo is then
  /// waiting for us at the next start.
  Future<void> _saveLostPhoto() async {
    try {
      final id = await widget.store.startedPhoto();
      if (id == null) return;
      final photo = await widget.camera.lostPhoto();
      if (photo == null) {
        await widget.store.cancelPhoto();
        return;
      }
      await widget.store.savePhoto(id, photo);
      final spots = await widget.store.load();
      final name = spots.firstWhere((s) => s.id == id).name;
      await _showMessage('Photo saved', 'Your photo of $name is saved.');
    } catch (e) {
      debugPrint('Could not save the lost photo: $e');
      await _showMessage('A photo was NOT saved', '$e');
    }
  }

  Future<void> _openFlag(Spot flag) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FlagScreen(
          flag: flag,
          store: widget.store,
          gps: widget.gps,
          camera: widget.camera,
        ),
      ),
    );
    await _loadSaved();
  }

  /// Shows what is in the database, so every flag on the screen is saved.
  Future<void> _loadSaved() async {
    try {
      final spots = await widget.store.load();
      if (mounted) setState(() => _spots = spots);
    } catch (e) {
      debugPrint('Could not read the saved list: $e');
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _openList() async {
    try {
      final bytes = await widget.pickFile();
      if (bytes == null) return;

      final file = readSpots(bytes);
      await widget.store.saveNewList(file.spots);
      await _loadSaved();

      if (file.newIds > 0) {
        await _showMessage(
          'New ids',
          '${file.newIds} spots had no id, so this phone made new ones. '
              'If several phones will use this list, add the ids on the '
              'laptop first.',
        );
      }
    } on SpotsFileException catch (e) {
      await _showMessage('This list has a problem', e.message);
    } on ListExistsException {
      await _loadSaved();
      await _showMessage(
        'There is already a list',
        'The saved list was not changed.',
      );
    } on Exception catch (e) {
      await _showMessage('The list could not be opened and saved', '$e');
    }
  }

  Future<void> _showMessage(String title, String text) async {
    if (mounted) await showMessage(context, title, text);
  }

  @override
  Widget build(BuildContext context) {
    final spots = _spots;
    final flags = [
      for (final spot in spots ?? <Spot>[])
        if (spot.kind == Kind.flag) spot,
    ];

    final Widget body;
    if (_loadFailed) {
      // No "Open list" here: there may be a saved list that we can't see.
      body = const _LoadProblem();
    } else if (spots == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (spots.isEmpty) {
      body = _OpenButton(onPressed: _openList);
    } else {
      body = ListView.separated(
        itemCount: flags.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) =>
            _FlagRow(flags[i], onTap: () => _openFlag(flags[i])),
      );
    }

    final hung = flags.where((f) => f.status != Status.planned).length;
    final hasList = spots != null && spots.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(hasList ? 'Hung: $hung of ${flags.length}' : 'Lampion'),
      ),
      body: SafeArea(child: body),
    );
  }
}

class _LoadProblem extends StatelessWidget {
  const _LoadProblem();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'The saved list could not be read. Nothing was deleted. '
          'Close the app and open it again.',
          style: TextStyle(fontSize: 22),
        ),
      ),
    );
  }
}

class _OpenButton extends StatelessWidget {
  const _OpenButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(88),
            textStyle: const TextStyle(fontSize: 24),
          ),
          child: const Text('Open list'),
        ),
      ),
    );
  }
}

/// One flag: its name, code and person, with the note below.
class _FlagRow extends StatelessWidget {
  const _FlagRow(this.flag, {required this.onTap});

  final Spot flag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontSize: 22, fontWeight: FontWeight.bold);
    const normal = TextStyle(fontSize: 18);
    final hung = flag.status != Status.planned;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(
              hung ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 32,
              color: hung ? Colors.green : null,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(flag.name, style: bold),
                      const SizedBox(width: 16),
                      Expanded(child: Text(flag.code, style: bold)),
                      Flexible(child: Text(flag.person, style: normal)),
                    ],
                  ),
                  if (flag.note.isNotEmpty) Text(flag.note, style: normal),
                  if (hung && flag.hungLat == null)
                    const Text('No position', style: normal),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
