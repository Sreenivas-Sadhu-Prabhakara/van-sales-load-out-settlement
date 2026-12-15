import 'package:van_settle/domain/book.dart';
import 'package:van_settle/domain/catalog.dart';
import 'package:van_settle/domain/money.dart';
import 'package:van_settle/domain/quantity.dart';
import 'package:van_settle/domain/register.dart';

/// Builds a book row by row, the way the store does, with the recording time
/// handed in so that a test can place rows in a known order.
class BookBuilder {
  BookBuilder({this.runId = 'run-1', Currency currency = Currency.inr})
    : settings = BookSettings(
        currency: currency,
        depotName: 'Test depot',
        skus: const <Sku>[
          Sku(
            code: 'BIS',
            name: 'Glucose biscuit',
            unit: QtyUnit.pcs,
            priceMinor: 1000,
          ),
          Sku(
            code: 'COLA',
            name: 'Cola 1L',
            unit: QtyUnit.btl,
            priceMinor: 6500,
          ),
        ],
      );

  final String runId;
  BookSettings settings;
  final List<RegisterEntry> rows = <RegisterEntry>[];
  int _n = 0;

  /// 2026-06-01 06:00 local, plus whatever each row adds.
  static final DateTime day = DateTime(2026, 6, 1, 6);

  DateTime at(int minutes) => day.add(Duration(minutes: minutes));

  String _id(String prefix) => '$prefix-${++_n}';

  void openRun({String van = 'KA-01-AB-1234', String salesman = 'Ramesh'}) {
    _append(
      kind: EntryKind.runOpen,
      recordedAt: day,
      eventAt: day,
      van: van,
      person: salesman,
    );
  }

  void load(String sku, int qty, {int minute = 10, QtyUnit? unit}) => _append(
    kind: EntryKind.loadOut,
    recordedAt: at(minute),
    sku: sku,
    unit: unit ?? _unit(sku),
    qty: qty,
  );

  void sell(
    String outlet,
    String invoiceNo,
    List<SaleLine> lines, {
    required int cashMinor,
    int creditMinor = 0,
    int minute = 60,
    DateTime? eventAt,
    String? supersedesId,
    String reason = '',
  }) => _append(
    kind: EntryKind.sale,
    recordedAt: at(minute),
    eventAt: eventAt ?? at(minute),
    outlet: outlet,
    invoiceNo: invoiceNo,
    lines: lines,
    cashMinor: cashMinor,
    creditMinor: creditMinor,
    supersedesId: supersedesId,
    reason: reason,
  );

  void returnToDepot(String sku, int qty, {int minute = 600}) => _append(
    kind: EntryKind.returnIn,
    recordedAt: at(minute),
    sku: sku,
    unit: _unit(sku),
    qty: qty,
  );

  void breakage(
    String sku,
    int qty, {
    int minute = 300,
    String reason = 'crate dropped',
  }) => _append(
    kind: EntryKind.breakage,
    recordedAt: at(minute),
    sku: sku,
    unit: _unit(sku),
    qty: qty,
    reason: reason,
  );

  void count(String sku, int qty, {int minute = 620}) => _append(
    kind: EntryKind.vanCount,
    recordedAt: at(minute),
    eventAt: at(minute),
    sku: sku,
    unit: _unit(sku),
    qty: qty,
  );

  void collect(
    String outlet,
    int cashMinor, {
    int minute = 200,
    String invoiceNo = '',
  }) => _append(
    kind: EntryKind.creditCollection,
    recordedAt: at(minute),
    eventAt: at(minute),
    outlet: outlet,
    invoiceNo: invoiceNo,
    cashMinor: cashMinor,
  );

  void handover(
    int cashMinor, {
    int minute = 640,
    String person = 'Depot cashier',
  }) => _append(
    kind: EntryKind.cashHandover,
    recordedAt: at(minute),
    eventAt: at(minute),
    person: person,
    cashMinor: cashMinor,
  );

  /// The id of the row most recently appended, for a correction to name.
  String get lastId => rows.last.id;

  void _append({
    required EntryKind kind,
    required DateTime recordedAt,
    DateTime? eventAt,
    String van = '',
    String person = '',
    String sku = '',
    QtyUnit? unit,
    int qty = 0,
    String outlet = '',
    String invoiceNo = '',
    int cashMinor = 0,
    int creditMinor = 0,
    List<SaleLine> lines = const <SaleLine>[],
    String reason = '',
    String? supersedesId,
  }) {
    rows.add(
      RegisterEntry.appendedTo(
        rows,
        id: _id(kind.code),
        kind: kind,
        runId: runId,
        recordedAt: recordedAt,
        eventAt: eventAt,
        van: van,
        person: person,
        sku: sku,
        unit: unit,
        qty: qty,
        outlet: outlet,
        invoiceNo: invoiceNo,
        cashMinor: cashMinor,
        creditMinor: creditMinor,
        lines: lines,
        reason: reason,
        supersedesId: supersedesId,
      ),
    );
  }

  QtyUnit _unit(String sku) =>
      settings.skuByCode(sku)?.unit ??
      (throw ArgumentError('no such SKU $sku'));

  Book get book =>
      Book(register: List<RegisterEntry>.of(rows), settings: settings);
}

/// A priced line at the price list's price.
SaleLine line(
  String sku,
  int qty, {
  int priceMinor = 1000,
  QtyUnit unit = QtyUnit.pcs,
}) => SaleLine(sku: sku, unit: unit, qty: qty, unitPriceMinor: priceMinor);

/// A free-goods line: moves stock, bills nothing.
SaleLine freeLine(String sku, int qty, {QtyUnit unit = QtyUnit.pcs}) =>
    SaleLine(sku: sku, unit: unit, qty: qty, unitPriceMinor: 0, isFree: true);
