import 'package:flutter_test/flutter_test.dart';
import 'package:van_settle/domain/book.dart';
import 'package:van_settle/domain/export.dart';
import 'package:van_settle/domain/register.dart';

import 'fixtures.dart';

/// What leaves the app has to carry enough for somebody else to re-check it:
/// every hash, and both reconciliations with their derivations.
void main() {
  BookBuilder openDay() => BookBuilder()
    ..openRun()
    ..load('BIS', 100)
    ..sell('Sri Lakshmi, Stores', 'B-1', <SaleLine>[
      line('BIS', 40),
      freeLine('BIS', 2),
    ], cashMinor: 40000)
    ..sell(
      'Ganesh Kirana',
      'B-2',
      <SaleLine>[line('BIS', 50)],
      cashMinor: 30000,
      creditMinor: 10000,
    )
    ..count('BIS', 8) // stock ties; the cash does not
    ..handover(65000);

  test('the CSV carries the chain, so it can be re-walked elsewhere', () {
    final book = openDay().book;
    final csv = registerCsv(book);
    final lines = csv.trim().split('\n');
    expect(lines.first, registerCsvHeader);
    expect(lines.length, book.register.length + 1);
    for (final row in book.register) {
      expect(csv, contains(row.hash));
      expect(csv, contains(row.prevHash));
    }
    expect(csv, contains(entryCanonicalV1));
    expect(csv, contains('BIS 40 pcs @1000; BIS 2 pcs FREE'));
    // An outlet name with a comma in it must not shift the columns.
    expect(csv, contains('"Sri Lakshmi, Stores"'));
  });

  test(
    'the sheet shows both reconciliations and refuses to close on a gap',
    () {
      final book = openDay().book;
      final sheet = settlementSheet(book, 'run-1');
      expect(sheet, contains('1. STOCK'));
      expect(sheet, contains('2. MONEY'));
      expect(sheet, contains('3. CAN THIS DAY BE SETTLED?'));
      expect(sheet, contains('NO.'));
      // Stock ties here; the money does not, and the sheet says which.
      expect(sheet, contains('Tallied'));
      expect(sheet, contains('loaded 100 pcs - sold 90 - free 2'));
      expect(sheet, contains('Credit extended:   INR 100.00  (not cash)'));
      expect(sheet, contains('Free goods issued: 2 units (never billed)'));
      expect(sheet, contains('short 50.00'));
      expect(sheet, contains('Chain check: intact'));
      expect(sheet, contains(book.seal));
      expect(
        sheet,
        contains('not a prescribed form'),
        reason: 'the layout is this tool\'s own and has to say so',
      );
    },
  );

  test('a day that closes says so, and only then', () {
    final b = openDay()..handover(0); // nothing more to hand over
    // Still short: the first handover was 650 against 700 in hand.
    expect(settlementSheet(b.book, 'run-1'), contains('NO.'));

    final clean = BookBuilder()
      ..openRun()
      ..load('BIS', 10)
      ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 10)], cashMinor: 10000)
      ..count('BIS', 0)
      ..handover(10000);
    final sheet = settlementSheet(clean.book, 'run-1');
    expect(sheet, contains('Yes. Stock ties'));
    expect(sheet, isNot(contains('NO.')));
  });

  test('the sheet names an uncounted SKU instead of implying it tallied', () {
    final b = BookBuilder()
      ..openRun()
      ..load('BIS', 10)
      ..load('COLA', 5)
      ..count('BIS', 10)
      ..handover(0);
    final sheet = settlementSheet(b.book, 'run-1');
    expect(sheet, contains('COLA [Not counted]'));
    expect(sheet, contains('NOT COUNTED, so no variance can be worked out'));
    expect(sheet, contains('never counted'));
  });

  test('a tampered book is reported on the sheet, not quietly totalled', () {
    final b = BookBuilder()
      ..openRun()
      ..load('BIS', 10)
      ..count('BIS', 10)
      ..handover(0);
    // Swap two rows: the chain no longer holds.
    final rows = List<RegisterEntry>.of(b.rows);
    final swapped = <RegisterEntry>[rows[0], rows[2], rows[1], rows[3]];
    final sheet = settlementSheet(
      Book(register: swapped, settings: b.settings),
      'run-1',
    );
    expect(sheet, contains('CHAIN CHECK FAILED'));
  });
}
