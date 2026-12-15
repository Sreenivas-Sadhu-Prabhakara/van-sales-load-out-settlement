import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:van_settle/data/book_repository.dart';
import 'package:van_settle/data/book_store.dart';
import 'package:van_settle/domain/money.dart';
import 'package:van_settle/domain/quantity.dart';
import 'package:van_settle/domain/register.dart';

/// The rules the store enforces on every write: no back-dating, no edit, no
/// delete, and no writing at all onto a book the app could not read.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<BookStore> freshStore() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    return BookStore(BookRepository(await SharedPreferences.getInstance()));
  }

  Future<BookStore> loadedStore() async {
    final store = await freshStore();
    await store.addSku(
      code: 'bis',
      name: 'Glucose biscuit',
      unit: QtyUnit.pcs,
      priceMinor: 1000,
    );
    await store.openRun(van: 'KA-01-AB-1234', salesman: 'Ramesh');
    return store;
  }

  test('a run opens, and everything written sits under it', () async {
    final store = await loadedStore();
    final runId = store.book.runs.single.id;
    expect(
      await store.recordLoad(
        runId: runId,
        sku: 'BIS',
        unit: QtyUnit.pcs,
        qty: 100,
      ),
      isNull,
    );
    expect(store.book.rowsOfRun(runId).length, 2);
    expect(store.book.chain.isIntact, isTrue);
    expect(store.settle(runId).stock.single.loadedQty, 100);
  });

  test('an SKU code is stored upper-cased, so rows always match', () async {
    final store = await loadedStore();
    expect(store.book.settings.skuByCode('bis')?.code, 'BIS');
  });

  group('nothing can be back-dated', () {
    test('a run cannot be opened for an earlier day', () async {
      final store = await freshStore();
      final problem = await store.openRun(
        van: 'V1',
        salesman: 'R',
        runDate: DateTime.now().subtract(const Duration(days: 1)),
      );
      expect(problem, contains('back-dated'));
      expect(store.book.runs, isEmpty);
    });

    test(
      'a sale cannot be asserted for another day or for the future',
      () async {
        final store = await loadedStore();
        final runId = store.book.runs.single.id;
        final lines = <SaleLine>[
          const SaleLine(
            sku: 'BIS',
            unit: QtyUnit.pcs,
            qty: 1,
            unitPriceMinor: 1000,
          ),
        ];
        expect(
          await store.recordSale(
            runId: runId,
            outlet: 'Shop',
            invoiceNo: 'B-1',
            lines: lines,
            cashMinor: 1000,
            creditMinor: 0,
            eventAt: DateTime.now().subtract(const Duration(days: 2)),
          ),
          contains('not on this run'),
        );
        expect(
          await store.recordSale(
            runId: runId,
            outlet: 'Shop',
            invoiceNo: 'B-1',
            lines: lines,
            cashMinor: 1000,
            creditMinor: 0,
            eventAt: DateTime.now().add(const Duration(hours: 2)),
          ),
          contains('has not happened yet'),
        );
        expect(store.settle(runId).money.invoices, isEmpty);
      },
    );

    test(
      'a row cannot be written against a run that is not in the book',
      () async {
        final store = await loadedStore();
        expect(
          await store.recordLoad(
            runId: 'run-does-not-exist',
            sku: 'BIS',
            unit: QtyUnit.pcs,
            qty: 1,
          ),
          contains('not in this book'),
        );
      },
    );
  });

  group('corrections', () {
    test(
      'a correction must name a row of the same kind in the same run',
      () async {
        final store = await loadedStore();
        final runId = store.book.runs.single.id;
        await store.recordLoad(
          runId: runId,
          sku: 'BIS',
          unit: QtyUnit.pcs,
          qty: 100,
        );
        final loadRow = store.book.rowsOfRun(runId).last;

        expect(
          await store.recordCount(
            runId: runId,
            sku: 'BIS',
            unit: QtyUnit.pcs,
            qty: 90,
            reason: 'wrong kind',
            supersedesId: loadRow.id,
          ),
          contains('cannot supersede'),
        );
        expect(
          await store.recordLoad(
            runId: runId,
            sku: 'BIS',
            unit: QtyUnit.pcs,
            qty: 90,
            reason: 'miscounted at the depot',
            supersedesId: 'nope',
          ),
          contains('not in this book'),
        );
        expect(
          await store.recordLoad(
            runId: runId,
            sku: 'BIS',
            unit: QtyUnit.pcs,
            qty: 90,
            reason: 'miscounted at the depot',
            supersedesId: loadRow.id,
          ),
          isNull,
        );
        expect(store.settle(runId).stock.single.loadedQty, 90);
        expect(
          store.book.rowsOfRun(runId).length,
          3,
          reason: 'the old row stays',
        );
      },
    );

    test(
      'a row that has already been corrected cannot be corrected again',
      () async {
        final store = await loadedStore();
        final runId = store.book.runs.single.id;
        await store.recordLoad(
          runId: runId,
          sku: 'BIS',
          unit: QtyUnit.pcs,
          qty: 100,
        );
        final first = store.book.rowsOfRun(runId).last;
        await store.recordLoad(
          runId: runId,
          sku: 'BIS',
          unit: QtyUnit.pcs,
          qty: 90,
          reason: 'miscounted',
          supersedesId: first.id,
        );
        expect(
          await store.recordLoad(
            runId: runId,
            sku: 'BIS',
            unit: QtyUnit.pcs,
            qty: 80,
            reason: 'miscounted again',
            supersedesId: first.id,
          ),
          contains('already been corrected'),
        );
      },
    );
  });

  group('the price list', () {
    test('an SKU unit is fixed once the SKU has been used', () async {
      final store = await loadedStore();
      final runId = store.book.runs.single.id;
      expect(
        await store.updateSku(
          code: 'BIS',
          name: 'Glucose biscuit 200g',
          unit: QtyUnit.cse,
          priceMinor: 1000,
        ),
        isNull,
        reason: 'before it is used, the unit can still be fixed',
      );
      await store.recordLoad(
        runId: runId,
        sku: 'BIS',
        unit: QtyUnit.cse,
        qty: 10,
      );
      expect(
        await store.updateSku(
          code: 'BIS',
          name: 'Glucose biscuit 200g',
          unit: QtyUnit.pcs,
          priceMinor: 1000,
        ),
        contains('never converts units'),
      );
    });

    test('a price change never moves a settled day', () async {
      final store = await loadedStore();
      final runId = store.book.runs.single.id;
      await store.recordLoad(
        runId: runId,
        sku: 'BIS',
        unit: QtyUnit.pcs,
        qty: 10,
      );
      await store.recordSale(
        runId: runId,
        outlet: 'Shop',
        invoiceNo: 'B-1',
        lines: const <SaleLine>[
          SaleLine(
            sku: 'BIS',
            unit: QtyUnit.pcs,
            qty: 10,
            unitPriceMinor: 1000,
          ),
        ],
        cashMinor: 10000,
        creditMinor: 0,
      );
      await store.updateSku(
        code: 'BIS',
        name: 'Glucose biscuit',
        unit: QtyUnit.pcs,
        priceMinor: 1200,
      );
      expect(store.settle(runId).money.billedMinor, 10000);
    });

    test('the currency is fixed once the book holds money', () async {
      final store = await loadedStore();
      final runId = store.book.runs.single.id;
      expect(await store.setCurrency(Currency.php), isNull);
      await store.recordLoad(
        runId: runId,
        sku: 'BIS',
        unit: QtyUnit.pcs,
        qty: 10,
      );
      await store.recordCollection(
        runId: runId,
        outlet: 'Shop',
        cashMinor: 5000,
      );
      expect(
        await store.setCurrency(Currency.inr),
        contains('restate every figure'),
      );
      expect(store.book.settings.currency, Currency.php);
    });
  });

  test('a book that could not be read is never written to', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      BookRepository.storageKey: 'this is not a book',
    });
    final store = BookStore(
      BookRepository(await SharedPreferences.getInstance()),
    );
    expect(store.loadFailure, isNotNull);
    expect(store.loadFailure, contains('could not be read'));
    expect(
      await store.openRun(van: 'V1', salesman: 'R'),
      store.loadFailure,
      reason: 'the refusal the UI shows is the load failure itself',
    );
    expect(store.book.register, isEmpty);
  });

  test(
    'a device that will not store the book says so instead of pretending',
    () async {
      final store = BookStore(BookRepository.unavailable());
      expect(store.isPersistent, isFalse);
      expect(await store.openRun(van: 'V1', salesman: 'R'), isNull);
      expect(store.book.runs.length, 1, reason: 'it still works in memory');
      expect(store.saveError, contains('NOT saved'));
    },
  );
}
