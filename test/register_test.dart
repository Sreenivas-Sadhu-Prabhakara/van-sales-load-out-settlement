import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:van_settle/domain/book.dart';
import 'package:van_settle/domain/quantity.dart';
import 'package:van_settle/domain/register.dart';

import 'fixtures.dart';

/// The book is the record a shortage dispute rests on, so these tests are
/// about what cannot happen to it: no edit, no delete, no reorder, and no
/// quiet change that still verifies.
void main() {
  group('the hash chain', () {
    test('every row chains to the one before it, from the genesis hash', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 10)], cashMinor: 10000);

      expect(b.rows.first.prevHash, genesisHash);
      expect(b.rows[1].prevHash, b.rows.first.hash);
      expect(b.rows[2].prevHash, b.rows[1].hash);
      expect(b.rows.map((e) => e.seq), <int>[1, 2, 3]);
      final check = verifyChain(b.rows);
      expect(check.isIntact, isTrue);
      expect(check.rowsChecked, 3);
      expect(check.brokenAtSeq, isNull);
    });

    test('every row stores the canonical version it was hashed under', () {
      final b = BookBuilder()..openRun();
      expect(b.rows.single.canonicalVersion, entryCanonicalV1);
      expect(knownCanonicalVersions, contains(entryCanonicalV1));
      // The tag is the first element of the hashed form, so a later version
      // can add a field without making old books read as tampered with.
      expect(b.rows.single.canonicalFields.first, 'vanbook-entry-v1');
      expect(b.rows.single.canonicalFields[1], genesisHash);
    });

    test('changing a stored quantity breaks the chain and names the row', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 10)], cashMinor: 10000)
        ..count('BIS', 90)
        ..handover(10000);

      final json =
          jsonDecode(jsonEncode(b.book.toJson())) as Map<String, Object?>;
      final rows = json['register']! as List<Object?>;
      // Somebody makes the count say 100 instead of 90 after the event.
      (rows[3]! as Map<String, Object?>)['qty'] = 100;

      final tampered = Book.fromJson(json);
      final check = tampered.chain;
      expect(check.isIntact, isFalse);
      expect(check.brokenAtSeq, 4);
      expect(check.problem, contains('changed since it was written'));
      // Everything before the break still verifies.
      expect(verifyChain(tampered.register.take(3).toList()).isIntact, isTrue);
    });

    test('changing an amount inside a sale line breaks the chain too', () {
      final b = BookBuilder()
        ..openRun()
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 10)], cashMinor: 10000);

      final json =
          jsonDecode(jsonEncode(b.book.toJson())) as Map<String, Object?>;
      final rows = json['register']! as List<Object?>;
      final sale = rows[1]! as Map<String, Object?>;
      ((sale['lines']! as List<Object?>).first!
              as Map<String, Object?>)['unitPriceMinor'] =
          1200;

      expect(Book.fromJson(json).chain.brokenAtSeq, 2);
    });

    test('a tampered row that no longer holds together is unreadable, not a '
        'crash', () {
      final b = BookBuilder()
        ..openRun()
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 10)], cashMinor: 10000);

      final json =
          jsonDecode(jsonEncode(b.book.toJson())) as Map<String, Object?>;
      final sale =
          (json['register']! as List<Object?>)[1]! as Map<String, Object?>;
      // Cash edited past what the bill can possibly support.
      ((sale['lines']! as List<Object?>).first!
              as Map<String, Object?>)['qty'] =
          1;

      expect(
        () => Book.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('does not hold together'),
          ),
        ),
      );
    });

    test('taking a row out of the middle breaks the chain', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        ..load('COLA', 24, minute: 15)
        ..handover(0);

      final json =
          jsonDecode(jsonEncode(b.book.toJson())) as Map<String, Object?>;
      (json['register']! as List<Object?>).removeAt(2);

      final check = Book.fromJson(json).chain;
      expect(check.isIntact, isFalse);
      expect(check.problem, contains('reordered or one is missing'));
    });

    test('a row hashed under an unknown canonical version is a failure', () {
      final b = BookBuilder()..openRun();
      final json =
          jsonDecode(jsonEncode(b.book.toJson())) as Map<String, Object?>;
      ((json['register']! as List<Object?>).first!
              as Map<String, Object?>)['canonicalVersion'] =
          'vanbook-entry-v9';
      expect(
        () => Book.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('does not know how to check'),
          ),
        ),
      );
    });
  });

  group('what a row refuses to be', () {
    test('a sale cannot account for more than it bills', () {
      expect(
        validateEntry(
          kind: EntryKind.sale,
          runId: 'r',
          outlet: 'Shop',
          invoiceNo: 'B-1',
          lines: <SaleLine>[line('BIS', 1)],
          cashMinor: 2000,
        ),
        contains('more than the bill'),
      );
    });

    test('a free line cannot carry a price', () {
      expect(
        SaleLine.problemWith(
          sku: 'BIS',
          qty: 1,
          unitPriceMinor: 100,
          isFree: true,
        ),
        contains('free-goods line'),
      );
    });

    test('a breakage has to say what happened', () {
      expect(
        validateEntry(
          kind: EntryKind.breakage,
          runId: 'r',
          sku: 'BIS',
          unit: QtyUnit.pcs,
          qty: 2,
        ),
        contains('Say what happened'),
      );
    });

    test('a correction has to say why', () {
      expect(
        validateEntry(
          kind: EntryKind.loadOut,
          runId: 'r',
          sku: 'BIS',
          unit: QtyUnit.pcs,
          qty: 2,
          supersedesId: 'load-1',
        ),
        contains('has to say why'),
      );
    });

    test('credit is never cash, and cash is never negative', () {
      expect(
        validateEntry(
          kind: EntryKind.creditCollection,
          runId: 'r',
          outlet: 'Shop',
          cashMinor: 100,
          creditMinor: 100,
        ),
        contains('cash coming in'),
      );
      expect(
        validateEntry(kind: EntryKind.runOpen, runId: 'r', cashMinor: -1),
        contains('never negative'),
      );
    });

    test('a handover nobody signed for is refused', () {
      expect(
        validateEntry(kind: EntryKind.cashHandover, runId: 'r', cashMinor: 500),
        contains('Who took the cash'),
      );
    });

    test('a nil handover is allowed, because it is a declaration', () {
      expect(
        validateEntry(
          kind: EntryKind.cashHandover,
          runId: 'r',
          person: 'Cashier',
          cashMinor: 0,
        ),
        isNull,
      );
    });

    test('a row that does not hold together never reaches storage', () {
      expect(
        () => RegisterEntry(
          seq: 1,
          id: 'x',
          kind: EntryKind.sale,
          runId: 'r',
          recordedAt: BookBuilder.day,
          prevHash: genesisHash,
          hash: 'whatever',
          outlet: 'Shop',
          invoiceNo: '',
          lines: <SaleLine>[line('BIS', 1)],
        ),
        throwsArgumentError,
      );
    });
  });

  group('round-tripping the book', () {
    test('a book survives being written and read back, hashes included', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 50)
        ..sell('Shop', 'B-1', <SaleLine>[
          line('BIS', 10),
          freeLine('BIS', 1),
        ], cashMinor: 10000)
        ..breakage('BIS', 1)
        ..count('BIS', 38)
        ..handover(10000);

      final reread = Book.fromJson(
        jsonDecode(jsonEncode(b.book.toJson())) as Object?,
      );
      expect(reread.chain.isIntact, isTrue);
      expect(reread.register.length, b.rows.length);
      expect(reread.seal, b.rows.last.hash);
      final before = b.book.settle('run-1');
      final after = reread.settle('run-1');
      expect(after.stock.single.expectedQty, before.stock.single.expectedQty);
      expect(after.money.cashInHandMinor, before.money.cashInHandMinor);
    });

    test('an unreadable row is reported, not guessed at', () {
      final b = BookBuilder()..openRun();
      final json =
          jsonDecode(jsonEncode(b.book.toJson())) as Map<String, Object?>;
      ((json['register']! as List<Object?>).first!
              as Map<String, Object?>)['kind'] =
          'teleport';
      expect(() => Book.fromJson(json), throwsFormatException);
    });
  });

  test('the book has no edit or delete path at all', () {
    final b = BookBuilder()
      ..openRun()
      ..load('BIS', 10);
    final book = b.book;
    // Every change goes through withEntry, which only ever appends.
    final next = book.withEntry(
      RegisterEntry.appendedTo(
        book.register,
        id: 'extra',
        kind: EntryKind.vanCount,
        runId: 'run-1',
        recordedAt: BookBuilder.day,
        sku: 'BIS',
        unit: QtyUnit.pcs,
        qty: 10,
      ),
    );
    expect(next.register.length, book.register.length + 1);
    expect(next.register.take(2), book.register);
    expect(next.chain.isIntact, isTrue);
  });
}
