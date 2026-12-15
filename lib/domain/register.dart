/// The van book: the record a shortage dispute rests on.
///
/// Every movement of stock and every rupee or peso that changes hands on a run
/// is **appended** here and never changed. There is no edit path and no delete
/// path anywhere in this app. A mistake is fixed by appending a correction
/// that names the row it supersedes and says why; both rows stay in the book
/// and both are shown. Nothing can be back-dated: [RegisterEntry.recordedAt]
/// comes from the device clock at the moment of writing, while the time the
/// salesman asserts for the event is a separate, separately-labelled field, and
/// an entry written well after the event it describes is marked **late**.
///
/// The book is hash-chained with SHA-256. Each row's hash covers the previous
/// row's hash and the row's own canonical form, so changing, reordering or
/// removing any past row breaks every hash after it, and [verifyChain] names
/// the row where the break starts.
///
/// Loaded stock, van stock, cash in hand and every outlet's credit balance are
/// **never stored**. They are derived by replaying this book - see
/// `settlement.dart`.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'money.dart';
import 'quantity.dart';

/// The canonical form that a row's hash is computed over.
///
/// **Tagged on purpose.** Every row stores the version it was hashed under, so
/// adding a field later means adding `vanbook-entry-v2` and leaving old rows
/// hashing under v1 - an existing book keeps verifying instead of reading as
/// tampered with.
const String entryCanonicalV1 = 'vanbook-entry-v1';

/// Every canonical form this build can hash. A row stored under anything else
/// is a failure, not a silent pass.
const Set<String> knownCanonicalVersions = <String>{entryCanonicalV1};

/// The hash the first row chains from.
const String genesisHash =
    '0000000000000000000000000000000000000000000000000000000000000000';

/// How long after the event a row may be written before it is marked **late**.
///
/// Two hours: a salesman bills an outlet at the counter and writes it up at
/// the counter or in the next street. A row written at the depot at six in the
/// evening for a sale asserted at nine in the morning is not evidence of the
/// same quality, and the sheet says so rather than hiding it.
const Duration lateEntryGrace = Duration(hours: 2);

/// What a book row records.
enum EntryKind {
  /// The run itself: which van, which salesman, which day.
  runOpen('run', 'Run opened'),

  /// Stock loaded onto the van at the depot.
  loadOut('load', 'Loaded'),

  /// An outlet billed from van stock: lines, cash and credit.
  sale('sale', 'Sale'),

  /// Unsold stock handed back to the depot.
  returnIn('return', 'Returned to depot'),

  /// Stock written off on the van: broken, leaked, expired.
  breakage('breakage', 'Breakage'),

  /// A physical count of what is on the van, per SKU.
  vanCount('count', 'Van count'),

  /// Cash taken against an invoice billed on an earlier run.
  creditCollection('collect', 'Credit collected'),

  /// Cash handed to the cashier at the depot.
  cashHandover('handover', 'Cash handed over');

  const EntryKind(this.code, this.label);

  /// Stored in the book, in exports and in the hashed canonical form, so it
  /// must not change.
  final String code;

  /// What the row is called on screen.
  final String label;

  static EntryKind? fromCode(String? code) {
    for (final k in EntryKind.values) {
      if (k.code == code) return k;
    }
    return null;
  }
}

/// One billed line of a sale.
///
/// **Free goods are a line like any other, priced at nothing.** They move van
/// stock exactly as a sold line does, and they are never counted into the
/// billed value, so a scheme giving away a case cannot flatter the day's
/// takings while quietly emptying the van.
class SaleLine {
  const SaleLine({
    required this.sku,
    required this.unit,
    required this.qty,
    required this.unitPriceMinor,
    this.isFree = false,
  });

  /// The SKU code as it was on the price list when the sale was written.
  final String sku;

  /// The unit the SKU is counted in. Never converted.
  final QtyUnit unit;

  /// Whole units billed. Always greater than zero.
  final int qty;

  /// Price of one unit in minor units, copied from the price list when the
  /// sale was written. Zero on a free line.
  final int unitPriceMinor;

  /// A free-goods line: it moves stock, it bills nothing.
  final bool isFree;

  /// Billed value of this line, in minor units. Integer multiplication of two
  /// integers: exact, with nothing to round.
  int get valueMinor => isFree ? 0 : qty * unitPriceMinor;

  /// Why this line cannot be stored, or `null`.
  static String? problemWith({
    required String sku,
    required int qty,
    required int unitPriceMinor,
    required bool isFree,
  }) {
    if (sku.trim().isEmpty) return 'A sale line needs an SKU.';
    if (qty <= 0) return 'A sale line needs a quantity greater than zero.';
    if (qty > maxQty) return 'That quantity is larger than this book holds.';
    if (unitPriceMinor < 0) return 'A price cannot be negative.';
    if (unitPriceMinor > maxAmountMinor) return 'That price is too large.';
    if (isFree && unitPriceMinor != 0) {
      return 'A free-goods line is priced at zero. Bill it or give it away, '
          'not both.';
    }
    return null;
  }

  /// The fixed field order inside the hashed canonical form.
  List<Object?> get canonicalFields => <Object?>[
    sku,
    unit.code,
    qty,
    unitPriceMinor,
    isFree,
  ];

  Map<String, Object?> toJson() => <String, Object?>{
    'sku': sku,
    'unit': unit.code,
    'qty': qty,
    'unitPriceMinor': unitPriceMinor,
    'isFree': isFree,
  };

  factory SaleLine.fromJson(Object? raw) {
    if (raw is! Map) {
      throw const FormatException('a sale line is not an object');
    }
    final unit = QtyUnit.fromCode(raw['unit'] as String?);
    if (unit == null) {
      throw FormatException('unknown unit "${raw['unit']}" on a sale line');
    }
    final qty = raw['qty'];
    final price = raw['unitPriceMinor'];
    if (qty is! int || price is! int) {
      throw const FormatException(
        'a sale line holds a quantity or price that '
        'is not a whole number',
      );
    }
    return SaleLine(
      sku: raw['sku'] as String? ?? '',
      unit: unit,
      qty: qty,
      unitPriceMinor: price,
      isFree: raw['isFree'] == true,
    );
  }
}

/// One row of the van book.
class RegisterEntry {
  /// Builds a row directly. Callers that are appending should use
  /// [RegisterEntry.appendedTo], which fills in [seq], [prevHash] and [hash].
  ///
  /// Throws [ArgumentError] when the row does not hold together, because a row
  /// that does not add up must never reach storage.
  RegisterEntry({
    required this.seq,
    required this.id,
    required this.kind,
    required this.runId,
    required this.recordedAt,
    required this.prevHash,
    required this.hash,
    this.canonicalVersion = entryCanonicalV1,
    this.eventAt,
    this.van = '',
    this.person = '',
    this.sku = '',
    this.unit,
    this.qty = 0,
    this.outlet = '',
    this.invoiceNo = '',
    this.cashMinor = 0,
    this.creditMinor = 0,
    this.lines = const <SaleLine>[],
    this.reason = '',
    this.supersedesId,
  }) {
    final problem = validateEntry(
      kind: kind,
      runId: runId,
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
    );
    if (problem != null) throw ArgumentError(problem);
  }

  /// Appends a row to [log]: numbers it, chains it to the last hash and seals
  /// it. [log] must already be in book order.
  factory RegisterEntry.appendedTo(
    List<RegisterEntry> log, {
    required String id,
    required EntryKind kind,
    required String runId,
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
    final prev = log.isEmpty ? genesisHash : log.last.hash;
    final seq = log.length + 1;
    final fields = _canonicalFields(
      version: entryCanonicalV1,
      prevHash: prev,
      seq: seq,
      id: id,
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
    );
    return RegisterEntry(
      seq: seq,
      id: id,
      kind: kind,
      runId: runId,
      recordedAt: recordedAt,
      prevHash: prev,
      hash: hashOfCanonical(fields),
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
    );
  }

  /// 1-based position in the book. Part of the hashed form, so rows cannot be
  /// reordered.
  final int seq;

  /// Unique inside this book. Corrections refer to it.
  final String id;

  final EntryKind kind;

  /// The run this row belongs to. One book holds many runs; the settlement
  /// replays one run at a time, and the chain covers them all.
  final String runId;

  /// From the device clock, at the moment the row was written. Never typed by
  /// anybody and never changed.
  final DateTime recordedAt;

  /// Which canonical form this row was hashed under.
  final String canonicalVersion;

  /// What the salesman asserts: when the sale actually happened, when the van
  /// was counted. Separate from [recordedAt] on purpose, and marked late on
  /// screen when the two are far apart.
  final DateTime? eventAt;

  /// The vehicle, on a `run` row.
  final String van;

  /// On a `run` row the salesman; on a `handover` row whoever took the cash.
  final String person;

  /// The SKU this row moves, on a stock row.
  final String sku;

  /// The unit the quantity is in. Never converted.
  final QtyUnit? unit;

  /// Whole units. What was loaded, returned, broken or counted.
  final int qty;

  /// The outlet billed, on a `sale`, or paying, on a `collect`.
  final String outlet;

  /// The invoice or bill number the salesman wrote on the outlet's copy. On a
  /// `collect` row, the invoice the payment is against.
  final String invoiceNo;

  /// Cash actually taken, in minor units.
  final int cashMinor;

  /// Credit extended, in minor units. **Never cash.**
  final int creditMinor;

  /// The billed lines of a sale, in the order they were billed.
  final List<SaleLine> lines;

  /// A breakage reason, a correction reason, or a note.
  final String reason;

  /// The row this one corrects. Both rows stay in the book.
  final String? supersedesId;

  /// Billed value of this sale in minor units: the sum of its priced lines.
  /// Free goods contribute nothing.
  int get billedMinor {
    var total = 0;
    for (final line in lines) {
      total += line.valueMinor;
    }
    return total;
  }

  /// Cash plus credit as recorded on this sale. **Credit is not cash**; this
  /// is only how much of the bill the salesman accounted for at all.
  int get accountedMinor => cashMinor + creditMinor;

  /// What the bill does not explain: billed less cash less credit. Positive
  /// means money the salesman has not accounted for on this invoice.
  int get invoiceGapMinor => billedMinor - accountedMinor;

  /// Whether this row was written well after the event it describes.
  bool get isLate {
    final asserted = eventAt;
    if (asserted == null) return false;
    return recordedAt.difference(asserted) > lateEntryGrace;
  }

  /// Whether this row is a correction of an earlier one.
  bool get isCorrection => supersedesId != null;

  /// Stock this row puts **onto** the van, for the SKU it names.
  int get stockInQty => kind == EntryKind.loadOut ? qty : 0;

  /// Stock this row takes **off** the van for [forSku]: sold or given away on
  /// a sale, handed back, or written off.
  int stockOutQty(String forSku) {
    switch (kind) {
      case EntryKind.returnIn:
      case EntryKind.breakage:
        return sku == forSku ? qty : 0;
      case EntryKind.sale:
        var out = 0;
        for (final line in lines) {
          if (line.sku == forSku) out += line.qty;
        }
        return out;
      case EntryKind.runOpen:
      case EntryKind.loadOut:
      case EntryKind.vanCount:
      case EntryKind.creditCollection:
      case EntryKind.cashHandover:
        return 0;
    }
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'seq': seq,
    'id': id,
    'kind': kind.code,
    'runId': runId,
    'recordedAt': recordedAt.toUtc().toIso8601String(),
    'canonicalVersion': canonicalVersion,
    'eventAt': eventAt?.toUtc().toIso8601String(),
    'van': van,
    'person': person,
    'sku': sku,
    'unit': unit?.code,
    'qty': qty,
    'outlet': outlet,
    'invoiceNo': invoiceNo,
    'cashMinor': cashMinor,
    'creditMinor': creditMinor,
    'lines': lines.map((l) => l.toJson()).toList(),
    'reason': reason,
    'supersedesId': supersedesId,
    'prevHash': prevHash,
    'hash': hash,
  };

  /// Reads a stored row. Throws [FormatException] for anything it cannot read
  /// rather than guessing, so an unreadable book is reported loudly.
  factory RegisterEntry.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('a book row is not an object');
    final kind = EntryKind.fromCode(raw['kind'] as String?);
    if (kind == null) {
      throw FormatException('unknown row kind "${raw['kind']}"');
    }
    final seq = raw['seq'];
    final qty = raw['qty'];
    final cash = raw['cashMinor'];
    final credit = raw['creditMinor'];
    if (seq is! int || qty is! int || cash is! int || credit is! int) {
      throw const FormatException(
        'a book row holds a number that is not whole',
      );
    }
    final recordedAt = DateTime.tryParse(raw['recordedAt'] as String? ?? '');
    if (recordedAt == null) {
      throw const FormatException('a book row has no readable recording time');
    }
    final unitCode = raw['unit'] as String?;
    QtyUnit? unit;
    if (unitCode != null) {
      unit = QtyUnit.fromCode(unitCode);
      if (unit == null) throw FormatException('unknown unit "$unitCode"');
    }
    final version = raw['canonicalVersion'] as String? ?? entryCanonicalV1;
    if (!knownCanonicalVersions.contains(version)) {
      throw FormatException(
        'book row ${raw['seq']} was hashed under "$version", which this '
        'version of the app does not know how to check',
      );
    }
    final linesRaw = raw['lines'];
    if (linesRaw != null && linesRaw is! List) {
      throw const FormatException('the lines of a sale are not a list');
    }
    final eventRaw = raw['eventAt'] as String?;
    DateTime? eventAt;
    if (eventRaw != null && eventRaw.isNotEmpty) {
      eventAt = DateTime.tryParse(eventRaw);
      if (eventAt == null) {
        throw const FormatException('a book row has an unreadable event time');
      }
    }
    // A stored row that no longer holds together - a tampered quantity, an
    // amount edited past its own bill - is a FormatException like any other
    // unreadable row, so that it surfaces through the usual "this book could
    // not be read" path instead of crashing the app on open.
    try {
      return RegisterEntry(
        seq: seq,
        id: raw['id'] as String? ?? '',
        kind: kind,
        runId: raw['runId'] as String? ?? '',
        recordedAt: recordedAt,
        canonicalVersion: version,
        eventAt: eventAt,
        van: raw['van'] as String? ?? '',
        person: raw['person'] as String? ?? '',
        sku: raw['sku'] as String? ?? '',
        unit: unit,
        qty: qty,
        outlet: raw['outlet'] as String? ?? '',
        invoiceNo: raw['invoiceNo'] as String? ?? '',
        cashMinor: cash,
        creditMinor: credit,
        lines: <SaleLine>[
          for (final l in (linesRaw as List? ?? const <Object?>[]))
            SaleLine.fromJson(l),
        ],
        reason: raw['reason'] as String? ?? '',
        supersedesId: raw['supersedesId'] as String?,
        prevHash: raw['prevHash'] as String? ?? '',
        hash: raw['hash'] as String? ?? '',
      );
    } on ArgumentError catch (e) {
      throw FormatException(
        'book row $seq does not hold together: ${e.message}',
      );
    }
  }

  /// The hash of the row before this one.
  final String prevHash;

  /// SHA-256 over this row's canonical form.
  final String hash;

  /// This row's canonical form: the exact list its hash is taken over. Public
  /// so that a chain can be re-walked outside this app.
  List<Object?> get canonicalFields => _canonicalFields(
    version: canonicalVersion,
    prevHash: prevHash,
    seq: seq,
    id: id,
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
  );
}

/// The canonical form of a row: a JSON array, version tag first, previous hash
/// second, then the row's fields in a fixed order that must never change.
List<Object?> _canonicalFields({
  required String version,
  required String prevHash,
  required int seq,
  required String id,
  required EntryKind kind,
  required String runId,
  required DateTime recordedAt,
  required DateTime? eventAt,
  required String van,
  required String person,
  required String sku,
  required QtyUnit? unit,
  required int qty,
  required String outlet,
  required String invoiceNo,
  required int cashMinor,
  required int creditMinor,
  required List<SaleLine> lines,
  required String reason,
  required String? supersedesId,
}) => <Object?>[
  version,
  prevHash,
  seq,
  id,
  kind.code,
  runId,
  recordedAt.toUtc().toIso8601String(),
  eventAt?.toUtc().toIso8601String(),
  van,
  person,
  sku,
  unit?.code,
  qty,
  outlet,
  invoiceNo,
  cashMinor,
  creditMinor,
  <Object?>[for (final line in lines) line.canonicalFields],
  reason,
  supersedesId,
];

/// SHA-256 of a canonical form, as lower-case hex.
String hashOfCanonical(List<Object?> fields) =>
    sha256.convert(utf8.encode(jsonEncode(fields))).toString();

/// Why a row cannot be stored, or `null`.
///
/// Shared by the constructor and the store so that the rules are stated once:
/// the UI shows the same refusal the book enforces.
String? validateEntry({
  required EntryKind kind,
  required String runId,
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
  if (runId.trim().isEmpty) return 'Every row belongs to a run.';
  if (cashMinor < 0 || creditMinor < 0) {
    return 'Cash and credit are never negative. Append a correction instead.';
  }
  if (cashMinor > maxAmountMinor || creditMinor > maxAmountMinor) {
    return 'That amount is larger than this book holds.';
  }
  if (qty < 0) return 'A quantity is never negative.';
  if (qty > maxQty) return 'That quantity is larger than this book holds.';
  if (supersedesId != null && reason.trim().isEmpty) {
    return 'A correction has to say why. That reason is what the depot reads '
        'when the figures move.';
  }

  switch (kind) {
    case EntryKind.runOpen:
      if (van.trim().isEmpty) return 'Which van is this?';
      if (person.trim().isEmpty) return 'Which salesman is taking it out?';
      if (lines.isNotEmpty || qty != 0 || cashMinor != 0 || creditMinor != 0) {
        return 'A run row carries no stock and no money.';
      }
    case EntryKind.loadOut:
    case EntryKind.returnIn:
    case EntryKind.breakage:
      if (sku.trim().isEmpty) return 'Which SKU?';
      if (unit == null) return 'A stock row needs its unit.';
      if (qty <= 0) return 'Write a quantity greater than zero.';
      if (lines.isNotEmpty) return 'A stock row has no sale lines.';
      if (cashMinor != 0 || creditMinor != 0) {
        return 'A stock row carries no money.';
      }
      if (kind == EntryKind.breakage && reason.trim().isEmpty) {
        return 'Say what happened to it. A write-off with no reason is the '
            'first thing the depot will question.';
      }
    case EntryKind.vanCount:
      if (sku.trim().isEmpty) return 'Which SKU?';
      if (unit == null) return 'A count needs its unit.';
      if (lines.isNotEmpty) return 'A count has no sale lines.';
      if (cashMinor != 0 || creditMinor != 0) {
        return 'A count carries no money.';
      }
    case EntryKind.sale:
      if (outlet.trim().isEmpty) return 'Which outlet was billed?';
      if (invoiceNo.trim().isEmpty) {
        return 'Write the bill number you left with the outlet. Without it '
            'neither of you can find this sale again.';
      }
      if (lines.isEmpty) return 'A sale needs at least one line.';
      if (sku.isNotEmpty || qty != 0) {
        return 'A sale carries its quantities on its lines.';
      }
      for (final line in lines) {
        final problem = SaleLine.problemWith(
          sku: line.sku,
          qty: line.qty,
          unitPriceMinor: line.unitPriceMinor,
          isFree: line.isFree,
        );
        if (problem != null) return problem;
      }
      var billed = 0;
      for (final line in lines) {
        billed += line.valueMinor;
      }
      if (cashMinor + creditMinor > billed) {
        return 'Cash and credit together come to more than the bill. Money '
            'taken against an earlier bill is a credit collection, not part '
            'of this sale.';
      }
    case EntryKind.creditCollection:
      if (outlet.trim().isEmpty) return 'Which outlet paid?';
      if (cashMinor <= 0) return 'Write the cash you took.';
      if (creditMinor != 0) {
        return 'A collection is cash coming in, not credit going out.';
      }
      if (lines.isNotEmpty || qty != 0) return 'A collection moves no stock.';
    case EntryKind.cashHandover:
      if (person.trim().isEmpty) {
        return 'Who took the cash? A handover nobody signed for is not a '
            'handover.';
      }
      // Zero is allowed, and matters: on an all-credit day the salesman hands
      // over nothing, and that is a declaration the depot can hold him to -
      // which is not the same as no handover row at all. The settlement keeps
      // the two apart.
      if (creditMinor != 0) return 'Credit cannot be handed over.';
      if (lines.isNotEmpty || qty != 0) return 'A handover moves no stock.';
  }
  return null;
}

/// The ids of rows that a later correction has superseded.
Set<String> supersededIds(List<RegisterEntry> log) => <String>{
  for (final e in log)
    if (e.supersedesId != null) e.supersedesId!,
};

/// The rows that still stand: everything except what a correction replaced.
/// Every figure in the settlement is replayed from these.
List<RegisterEntry> standingEntries(List<RegisterEntry> log) {
  final replaced = supersededIds(log);
  return <RegisterEntry>[
    for (final e in log)
      if (!replaced.contains(e.id)) e,
  ];
}

/// What walking the chain found.
class ChainCheck {
  const ChainCheck.intact(this.rowsChecked)
    : brokenAtSeq = null,
      problem = null;

  const ChainCheck.broken({
    required this.rowsChecked,
    required this.brokenAtSeq,
    required this.problem,
  });

  /// How many rows were walked before the answer was known.
  final int rowsChecked;

  /// The `seq` of the first row that does not hold. `null` when intact.
  final int? brokenAtSeq;

  /// What is wrong with that row, for the operator to read.
  final String? problem;

  bool get isIntact => brokenAtSeq == null;
}

/// Re-walks the chain and names the row where it first breaks.
///
/// Checks, in order: the row numbering, that each row chains to the previous
/// row's hash, and that each row's own hash is the SHA-256 of its canonical
/// form under the version it says it was hashed with.
ChainCheck verifyChain(List<RegisterEntry> log) {
  var prev = genesisHash;
  for (var i = 0; i < log.length; i++) {
    final entry = log[i];
    if (entry.seq != i + 1) {
      return ChainCheck.broken(
        rowsChecked: i,
        brokenAtSeq: entry.seq,
        problem:
            'Row ${entry.seq} is in position ${i + 1}. Rows have been '
            'reordered or one is missing.',
      );
    }
    if (entry.prevHash != prev) {
      return ChainCheck.broken(
        rowsChecked: i,
        brokenAtSeq: entry.seq,
        problem:
            'Row ${entry.seq} does not follow row $i. The row before it '
            'has been changed or taken out.',
      );
    }
    if (!knownCanonicalVersions.contains(entry.canonicalVersion)) {
      return ChainCheck.broken(
        rowsChecked: i,
        brokenAtSeq: entry.seq,
        problem:
            'Row ${entry.seq} was hashed under '
            '"${entry.canonicalVersion}", which this version of the app '
            'cannot check.',
      );
    }
    final recomputed = hashOfCanonical(entry.canonicalFields);
    if (recomputed != entry.hash) {
      return ChainCheck.broken(
        rowsChecked: i,
        brokenAtSeq: entry.seq,
        problem:
            'Row ${entry.seq} has been changed since it was written: its '
            'contents no longer match its own seal.',
      );
    }
    prev = entry.hash;
  }
  return ChainCheck.intact(log.length);
}
