import 'package:flutter_test/flutter_test.dart';
import 'package:van_settle/domain/money.dart';
import 'package:van_settle/domain/quantity.dart';
import 'package:van_settle/domain/register.dart';
import 'package:van_settle/domain/settlement.dart';

import 'fixtures.dart';

/// The whole point of the tool: **two** reconciliations, both of which must
/// close. These tests exist because a tool that closes one and leaves the
/// other alone hides exactly the shortage it was built to find.
void main() {
  group('stock reconciliation', () {
    test('loaded - sold - free - returned - broken = counted, and it ties', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 120)
        ..sell('Sri Lakshmi Stores', 'B-1', <SaleLine>[
          line('BIS', 86),
        ], cashMinor: 86000)
        ..sell('Ganesh Kirana', 'B-2', <SaleLine>[
          freeLine('BIS', 4),
        ], cashMinor: 0)
        ..returnToDepot('BIS', 24)
        ..breakage('BIS', 2)
        ..count('BIS', 4)
        ..handover(86000);

      final s = b.book.settle('run-1');
      final bis = s.stock.single;
      expect(bis.loadedQty, 120);
      expect(bis.soldQty, 86);
      expect(bis.freeQty, 4);
      expect(bis.returnedQty, 24);
      expect(bis.brokenQty, 2);
      expect(bis.expectedQty, 4);
      expect(bis.countedQty, 4);
      expect(bis.varianceQty, 0);
      expect(bis.status, StockStatus.tallied);
      expect(s.stockReconciled, isTrue);
      expect(s.moneyReconciled, isTrue);
      expect(s.canSettle, isTrue);
      expect(s.blockers, isEmpty);
    });

    test('a short count names the SKU, both figures and the derivation', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 60)], cashMinor: 60000)
        ..count('BIS', 32)
        ..handover(60000);

      final s = b.book.settle('run-1');
      final bis = s.stock.single;
      expect(bis.expectedQty, 40);
      expect(bis.varianceQty, -8);
      expect(bis.status, StockStatus.short);
      expect(s.stockReconciled, isFalse);
      expect(s.canSettle, isFalse);
      expect(
        bis.derivation,
        'loaded 100 pcs - sold 60 - free 0 - returned 0 - broken 0 = 40 pcs '
        'expected; counted 32 pcs; short 8 pcs',
      );
      expect(
        s.blockers.any((x) => x.startsWith('BIS: loaded 100 pcs')),
        isTrue,
      );
    });

    test(
      'more on the van than the book expects reads as over, not as fine',
      () {
        final b = BookBuilder()
          ..openRun()
          ..load('BIS', 50)
          ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 20)], cashMinor: 20000)
          ..count('BIS', 33)
          ..handover(20000);

        final s = b.book.settle('run-1');
        expect(s.stock.single.status, StockStatus.over);
        expect(s.stock.single.varianceQty, 3);
        expect(s.canSettle, isFalse);
      },
    );

    test('free goods empty the van without billing anything', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 20)
        ..sell('Shop', 'B-1', <SaleLine>[
          line('BIS', 10),
          freeLine('BIS', 2),
        ], cashMinor: 10000)
        ..count('BIS', 8)
        ..handover(10000);

      final s = b.book.settle('run-1');
      expect(s.stock.single.soldQty, 10);
      expect(s.stock.single.freeQty, 2);
      expect(s.stock.single.expectedQty, 8);
      expect(s.stock.single.status, StockStatus.tallied);
      // The free case is stock out of the van and nothing in the till.
      expect(s.money.billedMinor, 10000);
      expect(s.money.freeGoodsUnits, 2);
      expect(s.canSettle, isTrue);
    });
  });

  group('"not counted" is not "no variance"', () {
    test('a van nobody counted reads as uncounted and cannot settle', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 100)], cashMinor: 100000)
        ..handover(100000);

      final s = b.book.settle('run-1');
      final bis = s.stock.single;
      expect(bis.countedQty, isNull);
      expect(
        bis.varianceQty,
        isNull,
        reason: 'no count means no variance to state',
      );
      expect(bis.status, StockStatus.uncounted);
      expect(bis.isClean, isFalse);
      expect(s.stockReconciled, isFalse);
      expect(s.canSettle, isFalse);
      expect(bis.derivation, contains('NOT COUNTED'));
      expect(
        s.blockers.any((x) => x.contains('never counted')),
        isTrue,
        reason: 'the sheet has to say so out loud',
      );
    });

    test('one SKU missing from the count sheet keeps the day open', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 50)
        ..load('COLA', 24)
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 50)], cashMinor: 50000)
        ..count('BIS', 0) // counted, none left: a real count
        ..handover(50000);

      final s = b.book.settle('run-1');
      final bis = s.stock.firstWhere((l) => l.sku == 'BIS');
      final cola = s.stock.firstWhere((l) => l.sku == 'COLA');
      expect(bis.status, StockStatus.tallied, reason: 'zero is a real count');
      expect(cola.status, StockStatus.uncounted);
      expect(s.uncounted.map((l) => l.sku), <String>['COLA']);
      expect(s.stockReconciled, isFalse);
      expect(s.canSettle, isFalse);
      expect(s.blockers.any((x) => x.contains('COLA')), isTrue);
    });

    test('a count taken before a later stock row is stale, not a tally', () {
      // The dangerous case: the arithmetic ties, but only because the sale
      // written after the count moved the expectation to meet it.
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 20)
        ..count('BIS', 15, minute: 100)
        ..sell(
          'Shop',
          'B-1',
          <SaleLine>[line('BIS', 5)],
          cashMinor: 5000,
          minute: 140,
        )
        ..handover(5000);

      final s = b.book.settle('run-1');
      final bis = s.stock.single;
      expect(bis.varianceQty, 0);
      expect(bis.status, StockStatus.tallied);
      expect(bis.countStale, isTrue);
      expect(bis.isClean, isFalse, reason: 'a stale tally proves nothing');
      expect(s.stockReconciled, isFalse);
      expect(s.canSettle, isFalse);
      expect(
        s.blockers.any((x) => x.contains('before a later stock row')),
        isTrue,
      );
    });

    test('the last count of an SKU is the one that stands', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 10)
        ..count('BIS', 7, minute: 600)
        ..count('BIS', 10, minute: 610)
        ..handover(0);

      final s = b.book.settle('run-1');
      expect(s.stock.single.countedQty, 10);
      expect(s.stock.single.status, StockStatus.tallied);
      expect(b.book.register.length, 5, reason: 'both counts stay in the book');
    });
  });

  group('money reconciliation', () {
    test('stock can tie to the piece while the cash is short', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        ..sell('Shop A', 'B-1', <SaleLine>[line('BIS', 40)], cashMinor: 40000)
        ..sell('Shop B', 'B-2', <SaleLine>[line('BIS', 60)], cashMinor: 60000)
        ..count('BIS', 0)
        ..handover(72000); // INR 280 missing from the bag

      final s = b.book.settle('run-1');
      expect(s.stockReconciled, isTrue, reason: 'every piece is accounted for');
      expect(s.money.cashInHandMinor, 100000);
      expect(s.money.handedOverMinor, 72000);
      expect(s.money.cashGapMinor, 28000);
      expect(s.moneyReconciled, isFalse);
      expect(
        s.canSettle,
        isFalse,
        reason: 'one side closing is not the day closing',
      );
      expect(s.money.cashDerivation, contains('short 280.00'));
      expect(s.blockers.any((x) => x.contains('short 280.00')), isTrue);
    });

    test('a day of nothing but credit is not a day of takings', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 30)
        ..sell(
          'Shop A',
          'B-1',
          <SaleLine>[line('BIS', 10)],
          cashMinor: 0,
          creditMinor: 10000,
        )
        ..sell(
          'Shop B',
          'B-2',
          <SaleLine>[line('BIS', 20)],
          cashMinor: 0,
          creditMinor: 20000,
        )
        ..count('BIS', 0)
        ..handover(0); // nil handover, declared

      final s = b.book.settle('run-1');
      expect(s.money.billedMinor, 30000);
      expect(s.money.creditExtendedMinor, 30000);
      expect(
        s.money.cashFromSalesMinor,
        0,
        reason: 'credit extended must never flatter the cash tally',
      );
      expect(s.money.cashInHandMinor, 0);
      expect(
        s.money.unexplainedMinor,
        0,
        reason: 'the bills account for themselves',
      );
      expect(s.moneyReconciled, isTrue);
      expect(s.canSettle, isTrue);
      // And the outlets owe it.
      final credit = outletCreditIn(b.rows);
      expect(credit.map((c) => c.outlet), <String>['Shop A', 'Shop B']);
      expect(credit.first.balanceMinor, 10000);
    });

    test('a part-paid bill is accounted for, a short-paid one is not', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        // 500 billed: 300 cash now, 200 on credit. Fully accounted for.
        ..sell(
          'Shop A',
          'B-1',
          <SaleLine>[line('BIS', 50)],
          cashMinor: 30000,
          creditMinor: 20000,
        )
        // 500 billed, 300 taken, nothing written as credit: 200 unexplained.
        ..sell('Shop B', 'B-2', <SaleLine>[line('BIS', 50)], cashMinor: 30000)
        ..count('BIS', 0)
        ..handover(60000);

      final s = b.book.settle('run-1');
      final partPaid = s.money.invoices.first;
      final shortPaid = s.money.invoices.last;
      expect(partPaid.billedMinor, 50000);
      expect(partPaid.cashMinor, 30000);
      expect(partPaid.creditMinor, 20000);
      expect(partPaid.gapMinor, 0);
      expect(partPaid.isClean, isTrue);
      expect(shortPaid.gapMinor, 20000);
      expect(shortPaid.isClean, isFalse);
      expect(s.money.unexplainedMinor, 20000);
      expect(s.stockReconciled, isTrue);
      expect(s.moneyReconciled, isFalse);
      expect(s.canSettle, isFalse);
      expect(
        shortPaid.derivation(Currency.inr),
        'billed INR 500.00 - cash 300.00 - credit 0.00 = 200.00 not accounted for',
      );
    });

    test('no handover row leaves the money side open, never clear', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 10)
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 10)], cashMinor: 10000)
        ..count('BIS', 0);

      final s = b.book.settle('run-1');
      expect(s.money.handoverRecorded, isFalse);
      expect(s.money.cashGapMinor, isNull);
      expect(s.moneyReconciled, isFalse);
      expect(s.canSettle, isFalse);
      expect(s.money.cashDerivation, contains('NO HANDOVER RECORDED'));
      expect(s.blockers.any((x) => x.contains('No cash handover')), isTrue);
      expect(s.headline, contains('Open'));
    });

    test(
      'cash collected against an earlier bill is in hand but not a sale',
      () {
        final b = BookBuilder()
          ..openRun()
          ..load('BIS', 10)
          ..sell('Shop A', 'B-9', <SaleLine>[line('BIS', 10)], cashMinor: 10000)
          ..collect('Shop B', 45000, invoiceNo: 'B-3')
          ..count('BIS', 0)
          ..handover(55000);

        final s = b.book.settle('run-1');
        expect(
          s.money.billedMinor,
          10000,
          reason: 'a collection bills nothing',
        );
        expect(s.money.collectionsMinor, 45000);
        expect(s.money.cashInHandMinor, 55000);
        expect(s.money.cashGapMinor, 0);
        expect(s.canSettle, isTrue);
        final credit = outletCreditIn(b.rows);
        expect(credit.single.outlet, 'Shop B');
        expect(credit.single.collectedMinor, 45000);
        expect(
          credit.single.balanceMinor,
          -45000,
          reason:
              'paid against a bill this book never recorded; shown, not hidden',
        );
      },
    );
  });

  group('corrections and late rows', () {
    test('a correction supersedes the row it names and the sums follow it', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 100)
        ..sell('Shop', 'B-1', <SaleLine>[line('BIS', 60)], cashMinor: 60000);
      final wrongId = b.lastId;
      b
        ..sell(
          'Shop',
          'B-1',
          <SaleLine>[line('BIS', 40)],
          cashMinor: 40000,
          minute: 90,
          supersedesId: wrongId,
          reason: 'billed 60 by mistake, the shop took 40',
        )
        ..count('BIS', 60)
        ..handover(40000);

      final s = b.book.settle('run-1');
      expect(
        s.stock.single.soldQty,
        40,
        reason: 'the superseded row is not counted',
      );
      expect(s.money.invoices.length, 1);
      expect(s.money.billedMinor, 40000);
      expect(s.correctionCount, 1);
      expect(s.canSettle, isTrue);
      expect(
        b.book.register.length,
        6,
        reason: 'the wrong row stays in the book with its seal',
      );
    });

    test('a row written hours after the sale it describes is marked late', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 10)
        ..sell(
          'Shop',
          'B-1',
          <SaleLine>[line('BIS', 10)],
          cashMinor: 10000,
          minute: 600,
          eventAt: BookBuilder.day.add(const Duration(minutes: 70)),
        )
        ..count('BIS', 0)
        ..handover(10000);

      final s = b.book.settle('run-1');
      expect(s.money.invoices.single.isLate, isTrue);
      expect(s.lateRowCount, 1);
      expect(
        s.canSettle,
        isTrue,
        reason: 'late is a flag on the row, not a gap',
      );
    });
  });

  group('units are never converted', () {
    test('an SKU under two units is reported, not added up', () {
      final b = BookBuilder()
        ..openRun()
        ..load('BIS', 10)
        ..load('BIS', 5, unit: QtyUnit.cse, minute: 20)
        ..count('BIS', 10)
        ..handover(0);

      final s = b.book.settle('run-1');
      expect(s.mixedUnitSkus, <String>['BIS']);
      expect(s.stock.length, 2, reason: 'one line per SKU and unit');
      expect(s.stockReconciled, isFalse);
      expect(s.blockers.any((x) => x.contains('more than one unit')), isTrue);
    });
  });

  test('a run with nothing loaded cannot be settled', () {
    final b = BookBuilder()..openRun();
    final s = b.book.settle('run-1');
    expect(s.stock, isEmpty);
    expect(s.stockReconciled, isFalse);
    expect(s.canSettle, isFalse);
    expect(s.headline, 'Nothing loaded');
  });
}
