import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/spot.dart';
import '../core/texts.dart';

/// Only the flags: start, finish and bends are not hung.
List<Spot> flagsOf(List<Spot> spots) => [
  for (final spot in spots)
    if (spot.kind == Kind.flag && !spot.isUnknown) spot,
];

/// Where the courses begin and end. They are shown, but never hung.
List<Spot> startsAndFinishes(List<Spot> spots) => [
  for (final spot in spots)
    if (spot.kind == Kind.start || spot.kind == Kind.finish) spot,
];

/// For example "Hung: 2 of 5".
String hungText(List<Spot> flags) => Texts.hung(
  flags.where((f) => f.status != Status.planned).length,
  flags.length,
);

/// All flags in a list, one tap away from the map. Start and finish come last.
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
      final rows = [...flags, ...startsAndFinishes(spots)];
      return Scaffold(
        appBar: AppBar(title: Text(hungText(flags))),
        body: SafeArea(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) =>
                FlagRow(rows[i], onTap: () => onTap(rows[i])),
          ),
        ),
      );
    },
  );
}

/// One flag: its code or name and the person, with the note below.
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
      // The first tap may have opened or closed a screen. A second one, just
      // after it, must not do that again.
      onTap: () {
        if (ModalRoute.of(context)?.isCurrent ?? true) onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(
              switch (flag.kind) {
                Kind.start => Icons.change_history,
                Kind.finish => Icons.adjust,
                _ when hung => Icons.check_circle,
                _ => Icons.radio_button_unchecked,
              },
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
                      Expanded(child: Text(flag.label, style: bold)),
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
