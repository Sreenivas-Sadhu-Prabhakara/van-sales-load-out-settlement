/// The two reconciliations, and why both of them have to close.
///
/// A van run settles only when **both** of these hold:
///
/// * **Stock.** loaded - sold - free goods - returned - broken = the physical
///   count at the back of the van, per SKU.
/// * **Money.** billed value = cash taken + credit extended, per invoice; and
///   the cash the salesman has in hand = the cash he handed to the cashier.
///
/// A tool that closes one and leaves the other alone hides exactly the
/// shortage this is for: stock can tie to the piece while the cash is three
/// thousand short, and a day of credit sales can look like a day of takings.
/// So both are computed, both are shown side by side, and [RunSettlement.canSettle]
/// is false while either has a gap **or anything was not counted at all**.
///
/// Nothing here is stored. Every figure is replayed from the book each time it
/// is asked for, from the rows that still stand - a corrected row is replaced
/// by its correction, and both stay in the book.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'money.dart';
import 'quantity.dart';
import 'register.dart';

/// Where an SKU's stock stands at the end of the run.
enum StockStatus {
  /// **Nobody counted it.** Not the same as no variance, and the reason a day
  /// cannot settle clean. This is the default, never "tallied".
  uncounted('Not counted'),

  /// Counted, and the count is what the book expects.
  tallied('Tallied'),

  /// Counted, and less is on the van than the book expects. Missing stock.
  short('Short'),

  /// Counted, and more is on the van than the book expects. A sale or a
  /// breakage that was never written up, or a load that was.
  over('Over');

  const StockStatus(this.headline);

  /// What the chip on the settlement sheet says.
  final String headline;
}

/// One SKU's stock reconciliation for a run.
class StockLine {
  const StockLine({
    required this.sku,
    required this.unit,
    required this.loadedQty,
    required this.soldQty,
    required this.freeQty,
    required this.returnedQty,
    required this.brokenQty,
    required this.countedQty,
    required this.countedAt,
    required this.countStale,
  });

  final String sku;
  final QtyUnit unit;

  /// Loaded onto the van at the depot.
  final int loadedQty;

  /// Billed to outlets on priced lines.
  final int soldQty;

  /// Given away on free-goods lines. Counted apart from sales on purpose: free
  /// goods empty the van without billing anything.
  final int freeQty;

  /// Handed back to the depot unsold.
  final int returnedQty;

  /// Written off on the van.
  final int brokenQty;

  /// The physical count, or `null` when **nobody counted this SKU**.
  final int? countedQty;

  /// When the count was recorded, from the device clock.
  final DateTime? countedAt;

  /// A stock row for this SKU was written **after** the count was taken, so
  /// the count no longer answers the expectation. Treated as a gap.
  final bool countStale;

  /// What the book says should still be on the van.
  int get expectedQty =>
      loadedQty - soldQty - freeQty - returnedQty - brokenQty;

  /// Counted less expected, or `null` when not counted. Negative is short.
  int? get varianceQty {
    final counted = countedQty;
    return counted == null ? null : counted - expectedQty;
  }

  StockStatus get status {
    final variance = varianceQty;
    if (variance == null) return StockStatus.uncounted;
    if (variance == 0) return StockStatus.tallied;
    return variance < 0 ? StockStatus.short : StockStatus.over;
  }

  /// Whether this line is settled: counted, on time, and tying exactly.
  bool get isClean => status == StockStatus.tallied && !countStale;

  /// How the expectation was arrived at, in full, so the salesman can check it
  /// against his own book - this figure may come out of his pay.
  ///
  /// Reads, for example: `loaded 120 case - sold 86 - free 4 - returned 24 -
  /// broken 2 = 4 case expected; counted 2 case; short 2 case`.
  String get derivation {
    final buffer = StringBuffer()
      ..write('loaded $loadedQty ${unit.code}')
      ..write(' - sold $soldQty')
      ..write(' - free $freeQty')
      ..write(' - returned $returnedQty')
      ..write(' - broken $brokenQty')
      ..write(' = $expectedQty ${unit.code} expected');
    final counted = countedQty;
    if (counted == null) {
      buffer.write('; NOT COUNTED, so no variance can be worked out');
      return buffer.toString();
    }
    buffer.write('; counted $counted ${unit.code}');
    final variance = varianceQty!;
    if (variance == 0) {
      buffer.write('; tallies');
    } else if (variance < 0) {
      buffer.write('; short ${-variance} ${unit.code}');
    } else {
      buffer.write('; over $variance ${unit.code}');
    }
    if (countStale) {
      buffer.write(
        '; the count was taken before a later stock row was '
        'written, so count again or correct it',
      );
    }
    return buffer.toString();
  }
}

/// One invoice's money reconciliation.
class InvoiceLine {
  const InvoiceLine({
    required this.entryId,
    required this.seq,
    required this.outlet,
    required this.invoiceNo,
    required this.billedMinor,
    required this.cashMinor,
    required this.creditMinor,
    required this.freeLineCount,
    required this.isLate,
    required this.isCorrection,
    required this.recordedAt,
    required this.eventAt,
  });

  final String entryId;
  final int seq;
  final String outlet;
  final String invoiceNo;

  /// The value of the priced lines. Free goods are not in it.
  final int billedMinor;

  /// Cash actually taken at the counter.
  final int cashMinor;

  /// Credit extended. **Not cash, anywhere, ever.**
  final int creditMinor;

  /// How many free-goods lines went out on this invoice.
  final int freeLineCount;

  final bool isLate;
  final bool isCorrection;
  final DateTime recordedAt;
  final DateTime? eventAt;

  /// Billed less cash less credit. Positive is money this invoice does not
  /// account for.
  int get gapMinor => billedMinor - cashMinor - creditMinor;

  bool get isClean => gapMinor == 0;

  /// How the gap was arrived at, for the salesman to check.
  String derivation(Currency currency) {
    final buffer = StringBuffer()
      ..write('billed ${formatMoney(billedMinor, currency)}')
      ..write(' - cash ${formatAmount(cashMinor, currency)}')
      ..write(' - credit ${formatAmount(creditMinor, currency)}')
      ..write(' = ${formatAmount(gapMinor, currency)}');
    if (gapMinor > 0) {
      buffer.write(' not accounted for');
    } else {
      buffer.write(', accounted for in full');
    }
    return buffer.toString();
  }
}

/// What one outlet owes, replayed over the whole book.
///
/// Credit runs across runs: a sale on Tuesday is collected on Friday, so this
/// is deliberately **not** limited to one run.
class OutletCredit {
  const OutletCredit({
    required this.outlet,
    required this.extendedMinor,
    required this.collectedMinor,
  });

  final String outlet;

  /// Credit extended to this outlet, all runs.
  final int extendedMinor;

  /// Cash collected from it against earlier bills, all runs.
  final int collectedMinor;

  /// What is still outstanding. Negative means the outlet has paid more than
  /// the credit this book records, which is shown and not hidden: it usually
  /// means a bill was never written up.
  int get balanceMinor => extendedMinor - collectedMinor;
}

/// The money side of one run's settlement.
class MoneySettlement {
  const MoneySettlement({
    required this.currency,
    required this.invoices,
    required this.collectionsMinor,
    required this.handedOverMinor,
    required this.handoverCount,
    required this.freeGoodsUnits,
  });

  final Currency currency;

  /// Every invoice billed on the run, in book order.
  final List<InvoiceLine> invoices;

  /// Cash taken against bills from earlier runs. In hand, but not a sale.
  final int collectionsMinor;

  /// Cash handed to the cashier, or `null` when **no handover was recorded**.
  final int? handedOverMinor;

  /// How many handover rows were written.
  final int handoverCount;

  /// Units given away as free goods on the run. Shown as units, not money:
  /// they were never billed, so they have no value in this reconciliation.
  final int freeGoodsUnits;

  /// Total value billed to outlets on the run.
  int get billedMinor {
    var total = 0;
    for (final i in invoices) {
      total += i.billedMinor;
    }
    return total;
  }

  /// Cash taken against the run's own invoices.
  int get cashFromSalesMinor {
    var total = 0;
    for (final i in invoices) {
      total += i.cashMinor;
    }
    return total;
  }

  /// Credit extended on the run. Kept apart from cash everywhere.
  int get creditExtendedMinor {
    var total = 0;
    for (final i in invoices) {
      total += i.creditMinor;
    }
    return total;
  }

  /// Billed value the invoices do not account for at all.
  int get unexplainedMinor {
    var total = 0;
    for (final i in invoices) {
      total += i.gapMinor;
    }
    return total;
  }

  /// Cash the salesman should be holding: cash from this run's bills plus what
  /// he collected against earlier bills.
  int get cashInHandMinor => cashFromSalesMinor + collectionsMinor;

  /// Whether anybody recorded handing the cash over.
  bool get handoverRecorded => handedOverMinor != null;

  /// Cash in hand less cash handed over, or `null` when no handover was
  /// recorded. Positive means cash is missing.
  int? get cashGapMinor {
    final handed = handedOverMinor;
    return handed == null ? null : cashInHandMinor - handed;
  }

  /// The invoices with money unaccounted for.
  List<InvoiceLine> get invoicesWithGaps =>
      invoices.where((i) => !i.isClean).toList();

  /// True only when every invoice accounts for its bill **and** the cash was
  /// handed over and matched.
  bool get isReconciled =>
      unexplainedMinor == 0 && handoverRecorded && cashGapMinor == 0;

  /// How the cash figure was arrived at.
  String get cashDerivation {
    final buffer = StringBuffer()
      ..write('cash on bills ${formatMoney(cashFromSalesMinor, currency)}')
      ..write(
        ' + collected on earlier bills '
        '${formatAmount(collectionsMinor, currency)}',
      )
      ..write(' = ${formatAmount(cashInHandMinor, currency)} in hand');
    final handed = handedOverMinor;
    if (handed == null) {
      buffer.write(
        '; NO HANDOVER RECORDED, so nothing can be reconciled '
        'against it',
      );
      return buffer.toString();
    }
    buffer.write('; handed over ${formatAmount(handed, currency)}');
    final gap = cashGapMinor!;
    if (gap == 0) {
      buffer.write('; tallies');
    } else if (gap > 0) {
      buffer.write('; short ${formatAmount(gap, currency)}');
    } else {
      buffer.write('; over ${formatAmount(-gap, currency)}');
    }
    return buffer.toString();
  }
}

/// One run's settlement: both reconciliations, and whether the day can close.
class RunSettlement {
  const RunSettlement({
    required this.runId,
    required this.van,
    required this.salesman,
    required this.openedAt,
    required this.runDate,
    required this.stock,
    required this.money,
    required this.mixedUnitSkus,
    required this.lateRowCount,
    required this.correctionCount,
  });

  final String runId;
  final String van;
  final String salesman;

  /// When the run row was written, from the device clock.
  final DateTime openedAt;

  /// The day the salesman asserts the run is for.
  final DateTime? runDate;

  /// One line per SKU and unit the run touched, in SKU order.
  final List<StockLine> stock;

  final MoneySettlement money;

  /// SKUs that turn up under more than one unit in this run. The app never
  /// converts units, so these cannot be reconciled - they are a data fault and
  /// are reported as one.
  final List<String> mixedUnitSkus;

  /// Rows written well after the event they describe.
  final int lateRowCount;

  /// Corrections appended on this run.
  final int correctionCount;

  /// SKUs nobody counted. The most important list on the sheet.
  List<StockLine> get uncounted =>
      stock.where((l) => l.status == StockStatus.uncounted).toList();

  /// Counted SKUs whose count does not match, or whose count is stale.
  List<StockLine> get withVariance => stock
      .where(
        (l) => l.status == StockStatus.short || l.status == StockStatus.over,
      )
      .toList();

  List<StockLine> get staleCounts => stock.where((l) => l.countStale).toList();

  /// True only when every SKU the run touched was counted and every count
  /// ties. An uncounted SKU is never a pass.
  bool get stockReconciled =>
      stock.isNotEmpty &&
      mixedUnitSkus.isEmpty &&
      stock.every((l) => l.isClean);

  bool get moneyReconciled => money.isReconciled;

  /// The day closes only when both sides close.
  bool get canSettle => stockReconciled && moneyReconciled;

  /// Plain-English reasons the day cannot be settled, in the order a depot
  /// would work through them. Empty when [canSettle] is true.
  List<String> get blockers {
    final out = <String>[];
    if (stock.isEmpty) {
      out.add('Nothing was loaded on this run, so there is nothing to settle.');
    }
    for (final sku in mixedUnitSkus) {
      out.add(
        '$sku appears under more than one unit on this run. This app '
        'never converts units, so these rows cannot be reconciled against '
        'each other - correct the rows that use the wrong unit.',
      );
    }
    if (uncounted.isNotEmpty) {
      out.add(
        '${uncounted.length} SKU(s) on the van were never counted: '
        '${uncounted.map((l) => l.sku).join(', ')}. Not counted is not the '
        'same as nothing missing.',
      );
    }
    for (final line in withVariance) {
      out.add('${line.sku}: ${line.derivation}');
    }
    for (final line in staleCounts) {
      if (line.status != StockStatus.uncounted && line.varianceQty == 0) {
        out.add(
          '${line.sku} was counted before a later stock row was written, '
          'so the tally no longer proves anything. Count it again.',
        );
      }
    }
    for (final invoice in money.invoicesWithGaps) {
      out.add(
        'Bill ${invoice.invoiceNo} (${invoice.outlet}): '
        '${invoice.derivation(money.currency)}.',
      );
    }
    if (!money.handoverRecorded) {
      out.add(
        'No cash handover was recorded. The cash in hand has nothing to '
        'be reconciled against, so the money side is open, not clear.',
      );
    } else if (money.cashGapMinor != 0) {
      out.add('Cash: ${money.cashDerivation}.');
    }
    return out;
  }

  /// A one-line headline for the run, for a list screen.
  String get headline {
    if (stock.isEmpty) return 'Nothing loaded';
    if (canSettle) return 'Settled: stock and money both tie';
    if (uncounted.isNotEmpty || !money.handoverRecorded) {
      return 'Open: not everything has been counted';
    }
    return 'Gaps: ${withVariance.length} stock, '
        '${money.invoicesWithGaps.length + (money.cashGapMinor == 0 ? 0 : 1)} money';
  }
}

/// A run as the book records it: the `run` row plus the rows that belong to it.
class VanRun {
  const VanRun({
    required this.id,
    required this.van,
    required this.salesman,
    required this.openedAt,
    required this.runDate,
  });

  final String id;
  final String van;
  final String salesman;
  final DateTime openedAt;
  final DateTime? runDate;
}

/// The runs in a book, newest first, from the rows that still stand.
List<VanRun> runsIn(List<RegisterEntry> log) {
  final runs = <VanRun>[
    for (final e in standingEntries(log))
      if (e.kind == EntryKind.runOpen)
        VanRun(
          id: e.runId,
          van: e.van,
          salesman: e.person,
          openedAt: e.recordedAt,
          runDate: e.eventAt,
        ),
  ];
  runs.sort((a, b) => b.openedAt.compareTo(a.openedAt));
  return runs;
}

/// Replays one run and returns both reconciliations.
///
/// [log] is the whole book; rows are filtered by [runId] here so that the
/// caller cannot accidentally reconcile against a pre-filtered list that has
/// lost a correction.
RunSettlement settleRun(
  List<RegisterEntry> log,
  String runId, {
  required Currency currency,
}) {
  final standing = standingEntries(log);
  final rows = standing.where((e) => e.runId == runId).toList();

  var van = '';
  var salesman = '';
  DateTime? openedAt;
  DateTime? runDate;
  for (final e in rows) {
    if (e.kind == EntryKind.runOpen) {
      van = e.van;
      salesman = e.person;
      openedAt = e.recordedAt;
      runDate = e.eventAt;
    }
  }

  // -------------------------------------------------------------- stock side
  // Grouped by SKU *and* unit: the app never converts, so an SKU that turns up
  // in two units is a fault to report, not a sum to take.
  final unitsBySku = <String, Set<QtyUnit>>{};
  final loaded = <String, int>{};
  final sold = <String, int>{};
  final free = <String, int>{};
  final returned = <String, int>{};
  final broken = <String, int>{};
  final counted = <String, int>{};
  final countedAt = <String, DateTime>{};
  final lastStockRowAt = <String, DateTime>{};
  final units = <String, QtyUnit>{};

  void touch(String sku, QtyUnit unit) {
    final key = '$sku|${unit.code}';
    units[key] = unit;
    (unitsBySku[sku] ??= <QtyUnit>{}).add(unit);
  }

  for (final e in rows) {
    switch (e.kind) {
      case EntryKind.loadOut:
        final key = '${e.sku}|${e.unit!.code}';
        touch(e.sku, e.unit!);
        loaded[key] = (loaded[key] ?? 0) + e.qty;
        lastStockRowAt[key] = e.recordedAt;
      case EntryKind.returnIn:
        final key = '${e.sku}|${e.unit!.code}';
        touch(e.sku, e.unit!);
        returned[key] = (returned[key] ?? 0) + e.qty;
        lastStockRowAt[key] = e.recordedAt;
      case EntryKind.breakage:
        final key = '${e.sku}|${e.unit!.code}';
        touch(e.sku, e.unit!);
        broken[key] = (broken[key] ?? 0) + e.qty;
        lastStockRowAt[key] = e.recordedAt;
      case EntryKind.vanCount:
        final key = '${e.sku}|${e.unit!.code}';
        touch(e.sku, e.unit!);
        // A second count of the same SKU replaces the first: the last count is
        // the one that was taken. Both rows stay in the book.
        counted[key] = e.qty;
        countedAt[key] = e.recordedAt;
      case EntryKind.sale:
        for (final line in e.lines) {
          final key = '${line.sku}|${line.unit.code}';
          touch(line.sku, line.unit);
          if (line.isFree) {
            free[key] = (free[key] ?? 0) + line.qty;
          } else {
            sold[key] = (sold[key] ?? 0) + line.qty;
          }
          lastStockRowAt[key] = e.recordedAt;
        }
      case EntryKind.runOpen:
      case EntryKind.creditCollection:
      case EntryKind.cashHandover:
        break;
    }
  }

  final keys = units.keys.toList()..sort();
  final stock = <StockLine>[
    for (final key in keys)
      StockLine(
        sku: key.split('|').first,
        unit: units[key]!,
        loadedQty: loaded[key] ?? 0,
        soldQty: sold[key] ?? 0,
        freeQty: free[key] ?? 0,
        returnedQty: returned[key] ?? 0,
        brokenQty: broken[key] ?? 0,
        countedQty: counted[key],
        countedAt: countedAt[key],
        countStale:
            countedAt[key] != null &&
            lastStockRowAt[key] != null &&
            lastStockRowAt[key]!.isAfter(countedAt[key]!),
      ),
  ];

  final mixedUnits = <String>[
    for (final entry in unitsBySku.entries)
      if (entry.value.length > 1) entry.key,
  ]..sort();

  // -------------------------------------------------------------- money side
  final invoices = <InvoiceLine>[];
  var collections = 0;
  var handedOver = 0;
  var handoverCount = 0;
  var freeUnits = 0;
  var lateRows = 0;
  var corrections = 0;

  for (final e in rows) {
    if (e.isLate) lateRows++;
    if (e.isCorrection) corrections++;
    switch (e.kind) {
      case EntryKind.sale:
        var freeLines = 0;
        for (final line in e.lines) {
          if (line.isFree) {
            freeLines++;
            freeUnits += line.qty;
          }
        }
        invoices.add(
          InvoiceLine(
            entryId: e.id,
            seq: e.seq,
            outlet: e.outlet,
            invoiceNo: e.invoiceNo,
            billedMinor: e.billedMinor,
            cashMinor: e.cashMinor,
            creditMinor: e.creditMinor,
            freeLineCount: freeLines,
            isLate: e.isLate,
            isCorrection: e.isCorrection,
            recordedAt: e.recordedAt,
            eventAt: e.eventAt,
          ),
        );
      case EntryKind.creditCollection:
        collections += e.cashMinor;
      case EntryKind.cashHandover:
        handedOver += e.cashMinor;
        handoverCount++;
      case EntryKind.runOpen:
      case EntryKind.loadOut:
      case EntryKind.returnIn:
      case EntryKind.breakage:
      case EntryKind.vanCount:
        break;
    }
  }

  return RunSettlement(
    runId: runId,
    van: van,
    salesman: salesman,
    openedAt: openedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    runDate: runDate,
    stock: stock,
    money: MoneySettlement(
      currency: currency,
      invoices: invoices,
      collectionsMinor: collections,
      handedOverMinor: handoverCount == 0 ? null : handedOver,
      handoverCount: handoverCount,
      freeGoodsUnits: freeUnits,
    ),
    mixedUnitSkus: mixedUnits,
    lateRowCount: lateRows,
    correctionCount: corrections,
  );
}

/// Every outlet's credit balance, replayed over the whole book.
///
/// Outlets with nothing outstanding and nothing collected are left out; an
/// outlet that has overpaid is kept, because a negative balance is usually a
/// bill that was never written up and the depot needs to see it.
List<OutletCredit> outletCreditIn(List<RegisterEntry> log) {
  final extended = <String, int>{};
  final collected = <String, int>{};
  for (final e in standingEntries(log)) {
    switch (e.kind) {
      case EntryKind.sale:
        if (e.creditMinor > 0) {
          extended[e.outlet] = (extended[e.outlet] ?? 0) + e.creditMinor;
        }
      case EntryKind.creditCollection:
        collected[e.outlet] = (collected[e.outlet] ?? 0) + e.cashMinor;
      case EntryKind.runOpen:
      case EntryKind.loadOut:
      case EntryKind.returnIn:
      case EntryKind.breakage:
      case EntryKind.vanCount:
      case EntryKind.cashHandover:
        break;
    }
  }
  final outlets = <String>{...extended.keys, ...collected.keys}.toList()
    ..sort();
  return <OutletCredit>[
    for (final outlet in outlets)
      OutletCredit(
        outlet: outlet,
        extendedMinor: extended[outlet] ?? 0,
        collectedMinor: collected[outlet] ?? 0,
      ),
  ];
}
