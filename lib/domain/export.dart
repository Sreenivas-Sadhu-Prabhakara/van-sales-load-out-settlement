/// Getting the book out of the app, in the operator's own hands.
///
/// Two plain-text documents: the register as CSV, with every hash, so the
/// chain can be re-walked with any SHA-256 tool; and the settlement sheet as
/// readable text, so a depot can print it or paste it into a message.
///
/// **This layout is this tool's own.** There is no prescribed format for a van
/// load-out sheet or a day-end settlement in either India or the Philippines,
/// so nothing here claims to be a statutory register or a return. Check it
/// against whatever your distributor or auditor actually asks for before you
/// hand it in as one.
///
/// Nothing in this file sends anything anywhere. The app puts the text on the
/// clipboard and the operator pastes it where they want it.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'book.dart';
import 'money.dart';
import 'register.dart';

/// Header of the register CSV. The field order is this tool's own; it is kept
/// here, in one place, and nowhere else.
const String registerCsvHeader =
    'seq,id,kind,run_id,recorded_at_utc,event_at_utc,late,van,person,outlet,'
    'invoice_no,sku,unit,qty,lines,billed_minor,cash_minor,credit_minor,'
    'currency,reason,supersedes_id,canonical_version,prev_hash,hash';

/// The whole register as CSV, one row per book row, hashes included.
String registerCsv(Book book) {
  final currency = book.settings.currency.code;
  final out = StringBuffer()..writeln(registerCsvHeader);
  for (final e in book.register) {
    out.writeln(
      <String>[
        '${e.seq}',
        e.id,
        e.kind.code,
        e.runId,
        e.recordedAt.toUtc().toIso8601String(),
        e.eventAt?.toUtc().toIso8601String() ?? '',
        e.isLate ? 'late' : '',
        e.van,
        e.person,
        e.outlet,
        e.invoiceNo,
        e.sku,
        e.unit?.code ?? '',
        '${e.qty}',
        _linesText(e),
        '${e.billedMinor}',
        '${e.cashMinor}',
        '${e.creditMinor}',
        currency,
        e.reason,
        e.supersedesId ?? '',
        e.canonicalVersion,
        e.prevHash,
        e.hash,
      ].map(_csvField).join(','),
    );
  }
  return out.toString();
}

/// Sale lines in one cell: `BIS-200G 10 pcs @1200; COLA-1L 2 pcs FREE`.
/// Amounts are in minor units, which is how they are stored and hashed.
String _linesText(RegisterEntry e) => e.lines
    .map(
      (l) => l.isFree
          ? '${l.sku} ${l.qty} ${l.unit.code} FREE'
          : '${l.sku} ${l.qty} ${l.unit.code} @${l.unitPriceMinor}',
    )
    .join('; ');

String _csvField(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

/// The settlement sheet as readable text: both reconciliations, every
/// derivation spelled out, and the blockers if the day cannot close.
String settlementSheet(Book book, String runId) {
  final settlement = book.settle(runId);
  final currency = book.settings.currency;
  final out = StringBuffer()
    ..writeln('VAN SETTLEMENT SHEET')
    ..writeln('This layout is this tool\'s own, not a prescribed form.')
    ..writeln('');
  if (book.settings.depotName.isNotEmpty) {
    out.writeln('Depot: ${book.settings.depotName}');
  }
  out
    ..writeln('Van: ${settlement.van}')
    ..writeln('Salesman: ${settlement.salesman}')
    ..writeln('Run date asserted: ${_date(settlement.runDate)}')
    ..writeln('Run opened (device clock): ${_dateTime(settlement.openedAt)}')
    ..writeln('Sheet taken (device clock): ${_dateTime(DateTime.now())}')
    ..writeln('')
    ..writeln('1. STOCK: loaded - sold - free - returned - broken vs counted')
    ..writeln('');
  for (final line in settlement.stock) {
    out
      ..writeln('  ${line.sku} [${line.status.headline}]')
      ..writeln('    ${line.derivation}');
  }
  if (settlement.stock.isEmpty) out.writeln('  Nothing was loaded.');
  out
    ..writeln('')
    ..writeln(
      '2. MONEY: billed = cash + credit, and cash in hand vs handed over',
    )
    ..writeln('')
    ..writeln(
      '  Billed to outlets: ${_money(settlement.money.billedMinor, currency)}',
    )
    ..writeln(
      '  Cash on bills:     ${_money(settlement.money.cashFromSalesMinor, currency)}',
    )
    ..writeln(
      '  Credit extended:   ${_money(settlement.money.creditExtendedMinor, currency)}'
      '  (not cash)',
    )
    ..writeln(
      '  Not accounted for: ${_money(settlement.money.unexplainedMinor, currency)}',
    )
    ..writeln(
      '  Free goods issued: ${settlement.money.freeGoodsUnits} units (never billed)',
    )
    ..writeln('  ${settlement.money.cashDerivation}')
    ..writeln('');
  for (final invoice in settlement.money.invoices) {
    out.writeln(
      '  Bill ${invoice.invoiceNo} ${invoice.outlet}: '
      '${invoice.derivation(currency)}'
      '${invoice.isLate ? ' [written up late]' : ''}'
      '${invoice.isCorrection ? ' [correction]' : ''}',
    );
  }
  out
    ..writeln('')
    ..writeln('3. CAN THIS DAY BE SETTLED?')
    ..writeln('');
  if (settlement.canSettle) {
    out.writeln(
      '  Yes. Stock ties on every SKU counted, and the cash in hand '
      'matches what was handed over.',
    );
  } else {
    out.writeln('  NO. Both sides have to close, and these are open:');
    for (final blocker in settlement.blockers) {
      out.writeln('    - $blocker');
    }
  }
  final chain = book.chain;
  out
    ..writeln('')
    ..writeln(
      'Rows on this run: ${book.rowsOfRun(runId).length}'
      ' (${settlement.correctionCount} correction(s),'
      ' ${settlement.lateRowCount} written up late)',
    )
    ..writeln(
      chain.isIntact
          ? 'Chain check: intact over ${chain.rowsChecked} row(s). '
                'Seal: ${book.seal}'
          : 'CHAIN CHECK FAILED at row ${chain.brokenAtSeq}: ${chain.problem}',
    );
  return out.toString();
}

String _money(int minor, Currency currency) => formatMoney(minor, currency);

String _date(DateTime? at) {
  if (at == null) return 'not stated';
  final local = at.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)}';
}

String _dateTime(DateTime at) {
  final local = at.toLocal();
  return '${_date(local)} ${_two(local.hour)}:${_two(local.minute)}';
}

String _two(int n) => n.toString().padLeft(2, '0');
