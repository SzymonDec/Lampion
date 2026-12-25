# Lampion

Plan orienteering courses on a computer, then hang the flags from the same list
on your phone.

Think of it as a CRM for controls: a Lampion Relationship Manager. 
(*Lampion* is Polish for the orange and white flag at each control.)

> Early version. First test: January 2027.

## Why

Control spots are marked on paper, drawn again on the map, then checked and
written down once more while hanging flags. It is slow, and a flag sometimes
gets forgotten. Lampion keeps one list from the first idea to the last flag
collected, and it works without internet.

## How it works

1. Mark the spots and plan a course for each category on the computer.
2. Take the plan into the terrain in OpenOrienteering Mapper or OCAD, and move flags while you update the map.
3. Read the flags back, then create a ready to print map.
4. Hang the flags with the phone and record the code on each one.
5. Back at base, print a map for each category with its PK, PS and PM.

One flag can be a correct control (PK) for one category, but an associated control (PS or PM) for another. You get a planner view for each category on the computer.

## What is in this repository

The phone app, for Android. It is written in Flutter. The computer app will be
added later.

| Folder | What is in it |
|---|---|
| `lib/` | the app |
| `test/` | the tests |
| `examples/` | a made-up event to try the app with |
| `private/` | your own lists and maps. Git ignores this folder |

## Build and test

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer
and an Android phone or emulator.

```
flutter pub get
flutter analyze
flutter test
flutter run
```

To try it, copy `examples/spots.csv` and `examples/phone-map.json` to the phone
and open both in the app.

`flutter build apk` makes a file you can install:
`build/app/outputs/flutter-apk/app-release.apk`. For now it is signed with a
test key from your own computer. To replace it with a build from another
computer you must uninstall the app first, and **that deletes the list on the
phone**. Send the list from the phone before you do it.

## Words used here

| Word | Meaning |
|---|---|
| PK | a real control |
| PS | a decoy near a real control |
| PM | a wrong control (punkt mylny) |
| code | the letters on a flag, such as AB |

## Contributing

Ideas and bug reports are welcome as GitHub issues, in Polish or English.
Please open an issue before you write a larger change.

**Never post real control lists, or maps and photos of an upcoming event.**

## License

MIT, see [LICENSE](LICENSE).
