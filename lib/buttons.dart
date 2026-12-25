import 'package:material_ui/material_ui.dart';

/// The most important button of a screen, large enough for cold hands.
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.height = 88,
  });

  final String text;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: Size.fromHeight(height),
      textStyle: const TextStyle(fontSize: 28),
    ),
    child: Text(text),
  );
}

/// Everything else the user can do on a screen.
class SmallButton extends StatelessWidget {
  const SmallButton({super.key, required this.text, required this.onPressed});

  final String text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(60),
      textStyle: const TextStyle(fontSize: 20),
    ),
    child: Text(text, textAlign: TextAlign.center),
  );
}
