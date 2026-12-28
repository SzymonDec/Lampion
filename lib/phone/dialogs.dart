import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import '../core/spot.dart';
import '../core/texts.dart';

const _large = TextStyle(fontSize: 20);

/// Shows a message and waits for OK.
Future<void> showMessage(BuildContext context, String title, String text) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text, style: _large),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK', style: _large),
          ),
        ],
      ),
    );

/// Shows a message at the bottom that goes away by itself.
void showShortly(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text, style: _large)));

/// Asks a question. True only if the user taps [yes].
Future<bool> askUser(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
  required String no,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text, style: _large),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(no, style: _large),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(yes, style: _large),
        ),
      ],
    ),
  );
  return answer ?? false;
}

/// What the user chose: a planned flag to hang, or null for a new flag.
typedef FlagChoice = ({Spot? hang});

/// Asks if the new flag is really one of the planned flags [near] it. If
/// [warning] is given, it is shown above the question, so there is only one
/// window. Null if the user goes back to change something.
Future<FlagChoice?> askIfPlanned(
  BuildContext context, {
  required List<Spot> near,
  String? warning,
}) => showDialog<FlagChoice>(
  context: context,
  builder: (context) {
    void answer(FlagChoice? choice) => Navigator.pop(context, choice);
    return AlertDialog(
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (warning != null) Text(warning, style: _large),
          Text(
            near.length == 1 ? Texts.isThis(near.single) : Texts.isOneOfThese,
            style: const TextStyle(fontSize: 24),
          ),
          for (final flag in near) ...[
            if (near.length > 1 && flag.note.isNotEmpty)
              Text(flag.note, style: _large),
            BigButton(
              text: Texts.yesHang(flag.label),
              onPressed: () => answer((hang: flag)),
              height: 64,
            ),
          ],
          SmallButton(
            text: Texts.noNewFlag,
            onPressed: () => answer((hang: null)),
          ),
          if (warning != null)
            SmallButton(text: Texts.changeCode, onPressed: () => answer(null)),
        ],
      ),
    );
  },
);
