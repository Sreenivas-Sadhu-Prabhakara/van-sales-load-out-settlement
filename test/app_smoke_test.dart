import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:van_settle/data/book_repository.dart';
import 'package:van_settle/data/book_store.dart';
import 'package:van_settle/domain/quantity.dart';
import 'package:van_settle/domain/register.dart';
import 'package:van_settle/main.dart';

/// The screens, driven the way a salesman drives them. These are here to catch
/// the kind of break a unit test cannot see: a screen that renders a gap as a
/// tick, or one that throws on an empty book.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A tall window, so that a screen built as one scrolling list is all
  /// present in the tree. The app is laid out for a phone; this only makes
  /// the test able to see the whole of it at once.
  void tallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<BookStore> storeWith({bool count = true, bool handover = true}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = BookStore(
      BookRepository(await SharedPreferences.getInstance()),
    );
    await store.addSku(
      code: 'BIS',
      name: 'Glucose biscuit',
      unit: QtyUnit.pcs,
      priceMinor: 1000,
    );
    await store.openRun(van: 'KA-01-AB-1234', salesman: 'Ramesh');
    final runId = store.book.runs.single.id;
    await store.recordLoad(
      runId: runId,
      sku: 'BIS',
      unit: QtyUnit.pcs,
      qty: 100,
    );
    await store.recordSale(
      runId: runId,
      outlet: 'Sri Lakshmi Stores',
      invoiceNo: 'B-1',
      lines: const <SaleLine>[
        SaleLine(sku: 'BIS', unit: QtyUnit.pcs, qty: 40, unitPriceMinor: 1000),
      ],
      cashMinor: 40000,
      creditMinor: 0,
    );
    if (count) {
      await store.recordCount(
        runId: runId,
        sku: 'BIS',
        unit: QtyUnit.pcs,
        qty: 60,
      );
    }
    if (handover) {
      await store.recordHandover(
        runId: runId,
        receivedBy: 'Depot cashier',
        cashMinor: 40000,
      );
    }
    return store;
  }

  testWidgets('an empty book opens on the home screen and asks for the price '
      'list', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = BookStore(
      BookRepository(await SharedPreferences.getInstance()),
    );
    tallPhone(tester);
    await tester.pumpWidget(VanSettleApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('Van settlement'), findsOneWidget);
    expect(find.text('Start with the price list'), findsOneWidget);
    expect(find.text('Open a run'), findsOneWidget);
    expect(find.textContaining('No runs yet'), findsOneWidget);
  });

  testWidgets('a run that ties on both sides reads as settled', (tester) async {
    final store = await storeWith();
    tallPhone(tester);
    await tester.pumpWidget(VanSettleApp(store: store));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Settled: stock and money both tie'),
      findsOneWidget,
    );

    await tester.tap(find.textContaining('KA-01-AB-1234'));
    await tester.pumpAndSettle();
    expect(find.text('Load stock'), findsOneWidget);
    expect(find.text('Count the van'), findsOneWidget);

    await tester.tap(find.text('Settlement sheet'));
    await tester.pumpAndSettle();
    expect(find.text('This day can be settled'), findsOneWidget);
    expect(find.text('1. Stock'), findsOneWidget);
    expect(find.text('2. Money'), findsOneWidget);
    expect(find.text('Tallied'), findsOneWidget);
  });

  testWidgets('an uncounted van never reads as settled', (tester) async {
    final store = await storeWith(count: false);
    tallPhone(tester);
    await tester.pumpWidget(VanSettleApp(store: store));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('not everything has been counted'),
      findsOneWidget,
    );

    await tester.tap(find.textContaining('KA-01-AB-1234'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settlement sheet'));
    await tester.pumpAndSettle();

    expect(find.text('This day is NOT settled'), findsOneWidget);
    expect(find.text('Not counted'), findsWidgets);
    expect(find.textContaining('never counted'), findsOneWidget);
    expect(find.text('Count this SKU'), findsOneWidget);
  });

  testWidgets('cash that was never handed over leaves the money side open', (
    tester,
  ) async {
    final store = await storeWith(handover: false);
    tallPhone(tester);
    await tester.pumpWidget(VanSettleApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('KA-01-AB-1234'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settlement sheet'));
    await tester.pumpAndSettle();

    expect(find.text('This day is NOT settled'), findsOneWidget);
    expect(find.text('not recorded'), findsOneWidget);
    expect(find.text('Record the handover'), findsOneWidget);
    expect(
      find.textContaining('No cash handover was recorded'),
      findsOneWidget,
    );
  });

  testWidgets('a bill can be written from the sale sheet', (tester) async {
    final store = await storeWith();
    tallPhone(tester);
    await tester.pumpWidget(VanSettleApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('KA-01-AB-1234'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bill an outlet'));
    await tester.pumpAndSettle();
    expect(find.text('Bill an outlet'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(TextField, 'Outlet'),
      'Ganesh Kirana',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Bill number left with the outlet'),
      'B-2',
    );
    // The SKU has to be chosen: the picker starts empty on purpose, so that
    // nothing can be billed against an SKU nobody picked.
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Glucose biscuit').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Quantity'), '10');
    await tester.tap(find.text('Add line'));
    await tester.pumpAndSettle();
    expect(find.textContaining('BIS 10 pcs'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Cash taken (INR)'),
      '100',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write this bill'));
    await tester.pumpAndSettle();

    final runId = store.book.runs.single.id;
    final settlement = store.settle(runId);
    expect(settlement.money.invoices.length, 2);
    expect(settlement.money.invoices.last.invoiceNo, 'B-2');
    expect(settlement.money.invoices.last.cashMinor, 10000);
    expect(store.book.chain.isIntact, isTrue);
  });

  testWidgets('the price list screen opens and adds an SKU', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = BookStore(
      BookRepository(await SharedPreferences.getInstance()),
    );
    tallPhone(tester);
    await tester.pumpWidget(VanSettleApp(store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Price list and settings'), findsOneWidget);

    await tester.tap(find.text('Add an SKU'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'SKU code'), 'cola');
    await tester.enterText(
      find.widgetWithText(TextField, 'What the shop calls it'),
      'Cola 1L',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Price for one pcs (INR)'),
      '65.50',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(store.book.settings.skus.single.code, 'COLA');
    expect(store.book.settings.skus.single.priceMinor, 6550);
  });
}
