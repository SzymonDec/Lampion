import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'sender.dart';
import 'texts.dart';

/// The name of the file without ".csv", and what to do with it.
typedef SendChoice = ({String name, bool share});

/// Asks for the name of the file. Starts with [name]. Null if the user goes
/// back.
Future<SendChoice?> askHowToSend(BuildContext context, String name) =>
    showDialog<SendChoice>(context: context, builder: (_) => _SendDialog(name));

class _SendDialog extends StatefulWidget {
  const _SendDialog(this.name);

  final String name;

  @override
  State<_SendDialog> createState() => _SendDialogState();
}

class _SendDialogState extends State<_SendDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text(Texts.send),
    content: ValueListenableBuilder(
      valueListenable: _name,
      builder: (context, value, _) {
        final name = cleanFileName(value.text);
        // "jakuza-" still needs the name of a person.
        final ready = name.isNotEmpty && !name.endsWith('-');
        void Function()? choose({required bool share}) => ready
            ? () => Navigator.pop(context, (name: name, share: share))
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            TextField(
              controller: _name,
              autofocus: !ready,
              autocorrect: false,
              style: const TextStyle(fontSize: 22),
              decoration: const InputDecoration(
                labelText: Texts.fileName,
                suffixText: '.csv',
                helperText: Texts.fileNameHelp,
                helperMaxLines: 3,
                helperStyle: TextStyle(fontSize: 16),
              ),
            ),
            BigButton(
              text: Texts.share,
              onPressed: choose(share: true),
              height: 72,
            ),
            SmallButton(
              text: Texts.saveOnPhone,
              onPressed: choose(share: false),
            ),
          ],
        );
      },
    ),
  );
}
