import 'package:material_ui/material_ui.dart';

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
