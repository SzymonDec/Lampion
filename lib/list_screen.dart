import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'spot.dart';
import 'texts.dart';

/// Only the flags: start, finish and bends are not hung.
List<Spot> flagsOf(List<Spot> spots) => [
  for (final spot in spots)
    if (spot.kind == Kind.flag) spot,
];

/// For example "Hung: 2 of 5".
String hungText(List<Spot> flags) => Texts.hung(
  flags.where((f) => f.status != Status.planned).length,
  flags.length,
);

/// All flags in a list, one tap away from the map.
class ListScreen extends StatelessWidget {
  const ListScreen({super.key, required this.spots, required this.onTap});

  /// The saved spots. The screen changes when they do.
  final ValueListenable<List<Spot>> spots;

  final void Function(Spot flag) onTap;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: spots,
    builder: (context, spots, _) {
      final flags = flagsOf(spots);
      return Scaffold(
        appBar: AppBar(title: Text(hungText(flags))),
        body: SafeArea(
          child: ListView.separated(
            itemCount: flags.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) =>
                FlagRow(flags[i], onTap: () => onTap(flags[i])),
          ),
        ),
      );
    },
  );
}

/// One flag: its name, code and person, with the note below.
class FlagRow extends StatelessWidget {
  const FlagRow(this.flag, {super.key, required this.onTap});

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
                      Text(flag.label, style: bold),
                      const SizedBox(width: 16),
                      // A new flag shows its code instead of its name.
                      Expanded(
                        child: Text(
                          flag.label == flag.code ? '' : flag.code,
                          style: bold,
                        ),
                      ),
                      Flexible(child: Text(flag.person, style: normal)),
                    ],
                  ),
                  if (flag.note.isNotEmpty) Text(flag.note, style: normal),
                  if (hung && flag.hungLat == null)
                    const Text(Texts.noPosition, style: normal),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
