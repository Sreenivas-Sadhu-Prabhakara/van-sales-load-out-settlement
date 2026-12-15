import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `lib/domain/` is the whole of the book and both reconciliations, and must
/// stay runnable without a device, so this test fails the build if a Flutter
/// import ever creeps into it.
///
/// The other tests here are the ones that matter to a salesman whose pay
/// depends on this book: nothing anywhere in the app opens a socket, and
/// nothing anywhere in it can edit or delete a row.
void main() {
  final domain = Directory('lib/domain');

  test('the domain directory exists and holds the rules', () {
    expect(domain.existsSync(), isTrue);
    final files = domain
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(6));
  });

  test('no file in lib/domain imports Flutter or anything platform-bound', () {
    const banned = <String>[
      'package:flutter/',
      'package:flutter_test/',
      'dart:ui',
      'dart:io',
      'package:shared_preferences/',
    ];

    final offences = <String>[];
    for (final file in domain.listSync().whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        for (final needle in banned) {
          if (trimmed.contains(needle)) offences.add('${file.path}: $trimmed');
        }
      }
    }

    expect(offences, isEmpty);
  });

  test('no file anywhere in lib makes a network call', () {
    const banned = <String>[
      'package:http/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
      'package:url_launcher/',
    ];

    final offences = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${entity.path}: $needle');
      }
    }

    expect(offences, isEmpty);
  });

  test('nothing in lib offers to edit or delete a book row', () {
    // The book is append-only. These names are how a delete path would
    // arrive, so the absence of them is worth asserting rather than trusting.
    const banned = <String>[
      'deleteEntry',
      'removeEntry',
      'withoutEntry',
      'editEntry',
      'updateEntry',
      'deleteRow',
      'removeRow',
      'deleteSale',
      'cancelSale',
    ];
    final offences = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${entity.path}: $needle');
      }
    }
    expect(offences, isEmpty);
  });

  test('money is never put through a binary float', () {
    // A `double` in the same file as an amount is how paise go missing. The
    // only numbers in this app that may be fractional are layout sizes, which
    // live in lib/ui.
    final offences = <String>[];
    for (final entity in Directory('lib/domain').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final needle in <String>['double ', 'toDouble', '.0;']) {
        if (source.contains(needle)) offences.add('${entity.path}: $needle');
      }
    }
    expect(offences, isEmpty);
  });
}
