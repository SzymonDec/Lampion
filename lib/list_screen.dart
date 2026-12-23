import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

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
    this.pickFile = pickFileBytes,
  });

  final SpotStore store;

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
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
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
        itemBuilder: (_, i) => _FlagRow(flags[i]),
      );
    }

    final hasList = spots != null && spots.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(hasList ? 'Flags: ${flags.length}' : 'Lampion'),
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

/// One flag: its name and person, with the note below.
class _FlagRow extends StatelessWidget {
  const _FlagRow(this.flag);

  final Spot flag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  flag.name,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Flexible(
                child: Text(flag.person, style: const TextStyle(fontSize: 18)),
              ),
            ],
          ),
          if (flag.note.isNotEmpty)
            Text(flag.note, style: const TextStyle(fontSize: 18)),
        ],
      ),
    );
  }
}
