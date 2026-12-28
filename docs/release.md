# How to release a version

About ten minutes of work. Do it on the computer that has `private/signing/`.

1. Everything is merged into `master`, and the check on GitHub is green.
2. Raise the number in `pubspec.yaml`, such as `0.2.0+2` to `0.3.0+3`, and in
   `lib/core/version.dart`. The number after the plus must always grow, or Android refuses
   the update.
3. `flutter build apk --release` makes `build/app/outputs/flutter-apk/app-release.apk`.
4. Check that it has our own signature, not the test one:
   `apksigner verify --print-certs app-release.apk` must say `CN=Lampion`.
5. `python tools/build_windows.py` makes `dist/Lampion-Windows.zip`.
6. **Install the new app over the old one, on a phone that has flags in it.** The flags must
   still be there. Never skip this one.
7. Open `Lampion.exe` from the new zip and open a project.
8. Mark the commit: `git tag v0.3.0`, then `git push origin v0.3.0`.
9. On GitHub: Releases, "Draft a new release", choose the tag, drag in the two files.

**Never put `private/signing/` on GitHub.** It is our signature. If it is lost, nobody can
update the app without removing it first. So keep a copy in two other places.
