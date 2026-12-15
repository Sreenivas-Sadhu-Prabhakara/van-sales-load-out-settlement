import 'package:flutter/foundation.dart';

import '../domain/book.dart';
import '../domain/catalog.dart';
import '../domain/money.dart';
import '../domain/quantity.dart';
import '../domain/register.dart';
import '../domain/settlement.dart';
import 'book_repository.dart';

/// Holds the one book this device is keeping and writes every change straight
/// to the device.
///
/// All the arithmetic lives in `lib/domain/`; this class only decides *when*
/// to save, where new ids come from, and that a book which failed to load is
/// never written to.
///
/// **There is no edit and no delete.** Every method here appends a row. A
/// mistake is corrected by appending a row that names the one it supersedes
/// and says why.
class BookStore extends ChangeNotifier {
  BookStore(this._repository) : _load = _repository.load() {
    _book = _load.book;
  }

  final BookRepository _repository;
  final BookLoad _load;

  late Book _book;
  Book get book => _book;

  /// Set when storage held something unreadable. While this is set the app
  /// shows what it could read, if anything, and refuses every write.
  String? get loadFailure => _load.failure;

  /// Set when the last write could not be stored, so the UI can say so instead
  /// of pretending the row is safe.
  String? _saveError;
  String? get saveError => _saveError;

  bool get isPersistent => _repository.isPersistent;

  int _sequence = 0;

  /// Ids only have to be unique inside one device's book, so the clock plus a
  /// counter is enough and keeps the app free of another dependency.
  String _newId(String prefix) {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  Future<void> _commit(Book next) async {
    _book = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok
        ? null
        : 'This device would not store the last row. It is on the screen but '
              'it is NOT saved.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  /// Nothing may be written onto a book the app could not read.
  String? _writeBlocked() => _load.failure;

  // ------------------------------------------------------------------- runs

  /// Opens a run. The new run is the first in [Book.runs] afterwards.
  ///
  /// Returns an explanation of the refusal, or `null` when the row was
  /// written.
  Future<String?> openRun({
    required String van,
    required String salesman,
    DateTime? runDate,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final now = DateTime.now();
    if (runDate != null && runDate.isAfter(now)) {
      return 'A run cannot be opened for a day that has not happened.';
    }
    if (runDate != null && !_sameDay(runDate, now)) {
      return 'A run is opened on the day it runs. Nothing in this app can be '
          'back-dated: the time every row was written comes from this device '
          'and is kept beside what you assert about it.';
    }
    final problem = validateEntry(
      kind: EntryKind.runOpen,
      runId: 'pending',
      van: van,
      person: salesman,
    );
    if (problem != null) return problem;
    final runId = _newId('run');
    await _commit(
      _book.withEntry(
        RegisterEntry.appendedTo(
          _book.register,
          id: _newId('e'),
          kind: EntryKind.runOpen,
          runId: runId,
          recordedAt: now,
          eventAt: runDate ?? now,
          van: van.trim(),
          person: salesman.trim(),
        ),
      ),
    );
    return null;
  }

  // -------------------------------------------------------------- stock rows

  /// Loads stock onto the van.
  Future<String?> recordLoad({
    required String runId,
    required String sku,
    required QtyUnit unit,
    required int qty,
    DateTime? eventAt,
    String reason = '',
    String? supersedesId,
  }) => _appendStock(
    kind: EntryKind.loadOut,
    runId: runId,
    sku: sku,
    unit: unit,
    qty: qty,
    eventAt: eventAt,
    reason: reason,
    supersedesId: supersedesId,
  );

  /// Hands unsold stock back to the depot.
  Future<String?> recordReturn({
    required String runId,
    required String sku,
    required QtyUnit unit,
    required int qty,
    DateTime? eventAt,
    String reason = '',
    String? supersedesId,
  }) => _appendStock(
    kind: EntryKind.returnIn,
    runId: runId,
    sku: sku,
    unit: unit,
    qty: qty,
    eventAt: eventAt,
    reason: reason,
    supersedesId: supersedesId,
  );

  /// Writes stock off on the van. A reason is required.
  Future<String?> recordBreakage({
    required String runId,
    required String sku,
    required QtyUnit unit,
    required int qty,
    required String reason,
    DateTime? eventAt,
    String? supersedesId,
  }) => _appendStock(
    kind: EntryKind.breakage,
    runId: runId,
    sku: sku,
    unit: unit,
    qty: qty,
    eventAt: eventAt,
    reason: reason,
    supersedesId: supersedesId,
  );

  /// Records the physical count of one SKU at the back of the van.
  ///
  /// Zero is a real count and is accepted: "counted, none left" is a different
  /// statement from "nobody counted it", and the settlement keeps them apart.
  Future<String?> recordCount({
    required String runId,
    required String sku,
    required QtyUnit unit,
    required int qty,
    DateTime? eventAt,
    String reason = '',
    String? supersedesId,
  }) => _appendStock(
    kind: EntryKind.vanCount,
    runId: runId,
    sku: sku,
    unit: unit,
    qty: qty,
    eventAt: eventAt,
    reason: reason,
    supersedesId: supersedesId,
  );

  Future<String?> _appendStock({
    required EntryKind kind,
    required String runId,
    required String sku,
    required QtyUnit unit,
    required int qty,
    required DateTime? eventAt,
    required String reason,
    required String? supersedesId,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final now = DateTime.now();
    final runProblem = _runProblem(runId, eventAt, now);
    if (runProblem != null) return runProblem;
    final problem = validateEntry(
      kind: kind,
      runId: runId,
      sku: sku,
      unit: unit,
      qty: qty,
      reason: reason,
      supersedesId: supersedesId,
    );
    if (problem != null) return problem;
    final correction = _correctionProblem(supersedesId, kind, runId);
    if (correction != null) return correction;
    await _commit(
      _book.withEntry(
        RegisterEntry.appendedTo(
          _book.register,
          id: _newId(kind.code),
          kind: kind,
          runId: runId,
          recordedAt: now,
          eventAt: eventAt,
          sku: sku.trim().toUpperCase(),
          unit: unit,
          qty: qty,
          reason: reason.trim(),
          supersedesId: supersedesId,
        ),
      ),
    );
    return null;
  }

  // -------------------------------------------------------------- money rows

  /// Bills an outlet from van stock.
  ///
  /// Cash, credit and free goods stay three different things: the lines carry
  /// the stock, [cashMinor] is money actually taken, [creditMinor] is money
  /// owed, and a free line bills nothing. Cash and credit together may be
  /// **less** than the bill - that gap is the whole point of the settlement
  /// sheet - but never more.
  Future<String?> recordSale({
    required String runId,
    required String outlet,
    required String invoiceNo,
    required List<SaleLine> lines,
    required int cashMinor,
    required int creditMinor,
    DateTime? eventAt,
    String reason = '',
    String? supersedesId,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final now = DateTime.now();
    final runProblem = _runProblem(runId, eventAt, now);
    if (runProblem != null) return runProblem;
    final problem = validateEntry(
      kind: EntryKind.sale,
      runId: runId,
      outlet: outlet,
      invoiceNo: invoiceNo,
      lines: lines,
      cashMinor: cashMinor,
      creditMinor: creditMinor,
      reason: reason,
      supersedesId: supersedesId,
    );
    if (problem != null) return problem;
    final correction = _correctionProblem(supersedesId, EntryKind.sale, runId);
    if (correction != null) return correction;
    await _commit(
      _book.withEntry(
        RegisterEntry.appendedTo(
          _book.register,
          id: _newId('sale'),
          kind: EntryKind.sale,
          runId: runId,
          recordedAt: now,
          eventAt: eventAt ?? now,
          outlet: outlet.trim(),
          invoiceNo: invoiceNo.trim(),
          lines: lines,
          cashMinor: cashMinor,
          creditMinor: creditMinor,
          reason: reason.trim(),
          supersedesId: supersedesId,
        ),
      ),
    );
    return null;
  }

  /// Records cash taken against a bill from an earlier run.
  Future<String?> recordCollection({
    required String runId,
    required String outlet,
    required int cashMinor,
    String invoiceNo = '',
    DateTime? eventAt,
    String reason = '',
    String? supersedesId,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final now = DateTime.now();
    final runProblem = _runProblem(runId, eventAt, now);
    if (runProblem != null) return runProblem;
    final problem = validateEntry(
      kind: EntryKind.creditCollection,
      runId: runId,
      outlet: outlet,
      invoiceNo: invoiceNo,
      cashMinor: cashMinor,
      reason: reason,
      supersedesId: supersedesId,
    );
    if (problem != null) return problem;
    final correction = _correctionProblem(
      supersedesId,
      EntryKind.creditCollection,
      runId,
    );
    if (correction != null) return correction;
    await _commit(
      _book.withEntry(
        RegisterEntry.appendedTo(
          _book.register,
          id: _newId('collect'),
          kind: EntryKind.creditCollection,
          runId: runId,
          recordedAt: now,
          eventAt: eventAt ?? now,
          outlet: outlet.trim(),
          invoiceNo: invoiceNo.trim(),
          cashMinor: cashMinor,
          reason: reason.trim(),
          supersedesId: supersedesId,
        ),
      ),
    );
    return null;
  }

  /// Records cash handed to the cashier at the depot.
  Future<String?> recordHandover({
    required String runId,
    required String receivedBy,
    required int cashMinor,
    DateTime? eventAt,
    String reason = '',
    String? supersedesId,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final now = DateTime.now();
    final runProblem = _runProblem(runId, eventAt, now);
    if (runProblem != null) return runProblem;
    final problem = validateEntry(
      kind: EntryKind.cashHandover,
      runId: runId,
      person: receivedBy,
      cashMinor: cashMinor,
      reason: reason,
      supersedesId: supersedesId,
    );
    if (problem != null) return problem;
    final correction = _correctionProblem(
      supersedesId,
      EntryKind.cashHandover,
      runId,
    );
    if (correction != null) return correction;
    await _commit(
      _book.withEntry(
        RegisterEntry.appendedTo(
          _book.register,
          id: _newId('handover'),
          kind: EntryKind.cashHandover,
          runId: runId,
          recordedAt: now,
          eventAt: eventAt ?? now,
          person: receivedBy.trim(),
          cashMinor: cashMinor,
          reason: reason.trim(),
          supersedesId: supersedesId,
        ),
      ),
    );
    return null;
  }

  // --------------------------------------------------------------- settings

  Future<String?> setDepotName(String name) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    await _commit(
      _book.copyWith(settings: _book.settings.copyWith(depotName: name.trim())),
    );
    return null;
  }

  /// Changes the currency the book is kept in.
  ///
  /// Refused once any money has been recorded: the amounts already stored are
  /// minor units of the old currency, and reading them as another currency
  /// would silently restate every settled day.
  Future<String?> setCurrency(Currency currency) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    if (currency == _book.settings.currency) return null;
    final hasMoney = _book.register.any(
      (e) => e.cashMinor != 0 || e.creditMinor != 0 || e.billedMinor != 0,
    );
    if (hasMoney) {
      return 'This book already holds amounts in '
          '${_book.settings.currency.code}. Changing the currency now would '
          'restate every figure in it. Start a book on another device for '
          '${currency.code}.';
    }
    await _commit(
      _book.copyWith(settings: _book.settings.copyWith(currency: currency)),
    );
    return null;
  }

  /// Adds an SKU to the price list.
  Future<String?> addSku({
    required String code,
    required String name,
    required QtyUnit unit,
    required int priceMinor,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final problem = Sku.problemWith(
      code: code,
      name: name,
      priceMinor: priceMinor,
    );
    if (problem != null) return problem;
    final key = code.trim().toUpperCase();
    if (_book.settings.skuByCode(key) != null) {
      return '$key is already on the price list.';
    }
    await _commit(
      _book.copyWith(
        settings: _book.settings.copyWith(
          skus: <Sku>[
            ..._book.settings.skus,
            Sku(
              code: key,
              name: name.trim(),
              unit: unit,
              priceMinor: priceMinor,
            ),
          ],
        ),
      ),
    );
    return null;
  }

  /// Changes an SKU's name or price.
  ///
  /// The **unit cannot change** once the SKU has been loaded, sold, returned,
  /// broken or counted: the book holds whole units of one named unit and never
  /// converts, so changing it would leave two unreconcilable halves of the
  /// same SKU. The price may change freely - every sale line stores the price
  /// it was billed at, so no settled day moves.
  Future<String?> updateSku({
    required String code,
    required String name,
    required QtyUnit unit,
    required int priceMinor,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final existing = _book.settings.skuByCode(code);
    if (existing == null) return '$code is not on the price list.';
    final problem = Sku.problemWith(
      code: code,
      name: name,
      priceMinor: priceMinor,
    );
    if (problem != null) return problem;
    if (unit != existing.unit && _skuIsUsed(existing.code)) {
      return '${existing.code} has already been loaded or billed in '
          '${existing.unit.code} on this device. The app never converts units, '
          'so its unit cannot be changed now. Add it under a new SKU code '
          'instead.';
    }
    await _commit(
      _book.copyWith(
        settings: _book.settings.copyWith(
          skus: <Sku>[
            for (final s in _book.settings.skus)
              if (s.code == existing.code)
                s.copyWith(
                  name: name.trim(),
                  unit: unit,
                  priceMinor: priceMinor,
                )
              else
                s,
          ],
        ),
      ),
    );
    return null;
  }

  /// Takes an SKU off the price list. The register keeps every row that ever
  /// named it, and the settlement still shows them under the SKU code.
  Future<String?> removeSku(String code) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final existing = _book.settings.skuByCode(code);
    if (existing == null) return '$code is not on the price list.';
    await _commit(
      _book.copyWith(
        settings: _book.settings.copyWith(
          skus: <Sku>[
            for (final s in _book.settings.skus)
              if (s.code != existing.code) s,
          ],
        ),
      ),
    );
    return null;
  }

  bool _skuIsUsed(String code) {
    for (final e in _book.register) {
      if (e.sku == code) return true;
      for (final line in e.lines) {
        if (line.sku == code) return true;
      }
    }
    return false;
  }

  // ------------------------------------------------------------------ rules

  /// The run must exist, and nothing may be asserted to have happened in the
  /// future or on another day. **No back-dating anywhere.**
  String? _runProblem(String runId, DateTime? eventAt, DateTime now) {
    final run = _book.runById(runId);
    if (run == null) return 'That run is not in this book.';
    if (eventAt == null) return null;
    if (eventAt.isAfter(now)) {
      return 'That time has not happened yet. The app takes the recording time '
          'from this device; what you assert about the sale goes beside it, '
          'never ahead of it.';
    }
    final day = run.runDate ?? run.openedAt;
    if (!_sameDay(eventAt, day)) {
      return 'That time is not on this run\'s day '
          '(${day.toLocal().year}-${_two(day.toLocal().month)}-'
          '${_two(day.toLocal().day)}). Nothing can be back-dated into another '
          'day: open a run for that day instead.';
    }
    return null;
  }

  /// A correction must name a row that exists, in the same run, of the same
  /// kind, that no other row has already superseded - otherwise the history
  /// forks and the sums double-count.
  String? _correctionProblem(
    String? supersedesId,
    EntryKind kind,
    String runId,
  ) {
    if (supersedesId == null) return null;
    final target = _book.entryById(supersedesId);
    if (target == null) return 'The row being corrected is not in this book.';
    if (target.kind != kind) {
      return 'A ${kind.code} row cannot supersede a ${target.kind.code} row.';
    }
    if (target.runId != runId) {
      return 'That row belongs to another run.';
    }
    if (supersededIds(_book.register).contains(supersedesId)) {
      return 'Row ${target.seq} has already been corrected. Correct the row '
          'that stands, not the one it replaced.';
    }
    return null;
  }

  static bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal();
    final y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  // ------------------------------------------------------------------ reads

  /// Both reconciliations for one run.
  RunSettlement settle(String runId) => _book.settle(runId);

  /// Every outlet's credit balance across the book.
  List<OutletCredit> get outletCredit => _book.outletCredit;
}
