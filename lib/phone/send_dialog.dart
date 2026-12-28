import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import '../core/texts.dart';

/// The name of the user, and what to do with the list.
typedef SendChoice = ({String name, bool share});

/// Asks who sends the list. Starts with [name], which is empty only the first
/// time. Null if the user goes back.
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
        final name = value.text.trim();
        final ready = name.isNotEmpty;
        void Function()? choose({required bool share}) => ready
            ? () => Navigator.pop(context, (name: name, share: share))
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.name.isEmpty,
              textCapitalization: TextCapitalization.words,
              autocorrect: false,
              style: const TextStyle(fontSize: 22),
              decoration: const InputDecoration(
                labelText: Texts.yourName,
                helperText: Texts.yourNameHelp,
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
