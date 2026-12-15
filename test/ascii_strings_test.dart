import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// **Why this test exists.**
///
/// Flutter on the web fetches a Noto fallback font from Google's CDN *per
/// character* for characters it decides the bundled font does not cover - an
/// em dash, a middle dot or a curly apostrophe is enough to trigger it, even
/// when the bundled font declares those glyphs. This app promises it makes no
/// network calls, so the UI text is held to plain ASCII and the promise is
/// kept by a test rather than by remembering.
///
/// The allow-list below is **empirical**, not a style rule: it is the set of
/// non-ASCII characters this app has established it can show without a font
/// being fetched. It is empty, because this app needs no currency sign and no
/// typographic punctuation - amounts are written `INR 1,234.50`.
/// **Re-verify it after any Flutter SDK upgrade.**
void main() {
  /// Non-ASCII characters allowed in `lib/`. Pinned, and empty on purpose.
  const Set<int> allowedNonAscii = <int>{};

  test('every source file under lib/ is plain ASCII', () {
    final offences = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final unit in lines[i].runes) {
          if (unit > 0x7F && !allowedNonAscii.contains(unit)) {
            offences.add(
              '${entity.path}:${i + 1}: U+'
              '${unit.toRadixString(16).toUpperCase().padLeft(4, '0')}',
            );
          }
        }
      }
    }
    expect(
      offences,
      isEmpty,
      reason:
          'Non-ASCII text in the UI makes Flutter web fetch a fallback font '
          'from a CDN, which breaks the no-network promise. Use "-" for a dash '
          'and a straight apostrophe, or add the character to allowedNonAscii '
          'after proving in a browser that no font is fetched.',
    );
  });

  test('the bundled font and its licence are both in the repository', () {
    for (final path in <String>[
      'assets/fonts/Roboto-Regular.ttf',
      'assets/fonts/Roboto-Medium.ttf',
      'assets/fonts/Roboto-Bold.ttf',
      'assets/fonts/Roboto_LICENSE.txt',
    ]) {
      expect(File(path).existsSync(), isTrue, reason: '$path is missing');
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    // Registered under the name the engine asks for: a family called anything
    // else leaves the engine fetching Roboto from the CDN anyway.
    expect(pubspec, contains('family: Roboto'));
    expect(pubspec, contains('assets/fonts/Roboto-Regular.ttf'));
    expect(
      File('lib/ui/theme.dart').readAsStringSync(),
      contains("fontFamily = 'Roboto'"),
    );
  });
}
