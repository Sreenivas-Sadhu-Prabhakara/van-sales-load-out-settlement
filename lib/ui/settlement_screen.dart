import 'package:flutter/material.dart';

import '../domain/export.dart';
import '../domain/money.dart';
import '../domain/register.dart';
import '../domain/settlement.dart';
import 'app_scope.dart';
import 'common.dart';
import 'forms.dart';

/// The day-end sheet: **both** reconciliations, side by side.
///
/// Stock on the left, money on the right, because a day where the stock ties
/// and the cash is short is exactly the day this app exists for. Neither side
/// closes the day on its own, and nothing on this screen says "settled" while
/// either has a gap or anything was left uncounted.
class SettlementScreen extends StatelessWidget {
  const SettlementScreen({required this.runId, super.key});

  final String runId;

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final settlement = store.settle(runId);
    final scheme = Theme.of(context).colorScheme;
    final chain = book.chain;

    return Scaffold(
      appBar: AppBar(title: const Text('Settlement sheet')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          NoticeCard(
            title: settlement.canSettle
                ? 'This day can be settled'
                : 'This day is NOT settled',
            body: settlement.canSettle
                ? 'Every SKU on the van was counted and ties, every bill '
                      'accounts for itself, and the cash in hand matches what '
                      'was handed over.'
                : 'Both sides have to close. These are open:',
            tone: settlement.canSettle ? NoticeTone.ok : NoticeTone.alert,
            child: settlement.canSettle
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (final blocker in settlement.blockers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text('- $blocker'),
                        ),
                    ],
                  ),
          ),
          if (!chain.isIntact)
            NoticeCard(
              title: 'The book has been tampered with',
              body: 'Row ${chain.brokenAtSeq}: ${chain.problem}',
              tone: NoticeTone.alert,
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final stock = _StockSide(runId: runId, settlement: settlement);
              final money = _MoneySide(runId: runId, settlement: settlement);
              if (constraints.maxWidth >= 760) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(child: stock),
                    const SizedBox(width: 16),
                    Expanded(child: money),
                  ],
                );
              }
              return Column(children: <Widget>[stock, money]);
            },
          ),
          const SectionHeading('The record'),
          PlainCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                FactRow('Rows on this run', '${book.rowsOfRun(runId).length}'),
                FactRow('Corrections', '${settlement.correctionCount}'),
                FactRow('Written up late', '${settlement.lateRowCount}'),
                FactRow(
                  'Chain check',
                  chain.isIntact
                      ? 'intact over ${chain.rowsChecked} rows'
                      : 'BROKEN at row ${chain.brokenAtSeq}',
                  ink: chain.isIntact
                      ? toneInk(scheme, NoticeTone.ok)
                      : toneInk(scheme, NoticeTone.alert),
                ),
                const SizedBox(height: 8),
                Text(
                  'Seal: ${book.seal}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => copyOut(
              context,
              settlementSheet(book, runId),
              'The settlement sheet',
            ),
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('Copy the sheet'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => copyOut(
              context,
              registerCsv(book),
              'The book as CSV, with every hash',
            ),
            icon: const Icon(Icons.table_view_outlined),
            label: const Text('Copy the whole book as CSV'),
          ),
          const SizedBox(height: 10),
          Text(
            'Copying puts the text on this device\'s clipboard and nothing '
            'else: the app sends nothing anywhere. The CSV layout is this '
            'tool\'s own - there is no prescribed form for a van settlement - '
            'so check it against what your distributor asks for.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _StockSide extends StatelessWidget {
  const _StockSide({required this.runId, required this.settlement});

  final String runId;
  final RunSettlement settlement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final store = BookScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SectionHeading('1. Stock'),
        Text(
          'loaded - sold - free - returned - broken = what should be on the '
          'van, against the physical count.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        PlainCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              FactRow(
                'Stock reconciliation',
                settlement.stockReconciled ? 'closed' : 'OPEN',
                strong: true,
                ink: settlement.stockReconciled
                    ? toneInk(scheme, NoticeTone.ok)
                    : toneInk(scheme, NoticeTone.alert),
              ),
              FactRow('SKUs on the van', '${settlement.stock.length}'),
              FactRow(
                'Counted',
                '${settlement.stock.length - settlement.uncounted.length}',
              ),
              FactRow(
                'Not counted',
                '${settlement.uncounted.length}',
                ink: settlement.uncounted.isEmpty
                    ? null
                    : toneInk(scheme, NoticeTone.warn),
              ),
              FactRow(
                'With a variance',
                '${settlement.withVariance.length}',
                ink: settlement.withVariance.isEmpty
                    ? null
                    : toneInk(scheme, NoticeTone.alert),
              ),
            ],
          ),
        ),
        if (settlement.stock.isEmpty)
          const PlainCard(child: Text('Nothing was loaded on this run.')),
        for (final line in settlement.stock)
          PlainCard(
            border: line.isClean ? null : toneInk(scheme, NoticeTone.alert),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${line.sku} (${store.book.settings.nameFor(line.sku)})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    StockChip(line.status),
                  ],
                ),
                const SizedBox(height: 8),
                FactRow('Loaded', '${line.loadedQty} ${line.unit.code}'),
                FactRow('Sold', '${line.soldQty} ${line.unit.code}'),
                FactRow('Free goods', '${line.freeQty} ${line.unit.code}'),
                FactRow(
                  'Returned to depot',
                  '${line.returnedQty} ${line.unit.code}',
                ),
                FactRow('Broken', '${line.brokenQty} ${line.unit.code}'),
                FactRow(
                  'Expected on the van',
                  '${line.expectedQty} ${line.unit.code}',
                  strong: true,
                ),
                FactRow(
                  'Counted',
                  line.countedQty == null
                      ? 'not counted'
                      : '${line.countedQty} ${line.unit.code}',
                  strong: true,
                  ink: line.countedQty == null
                      ? toneInk(scheme, NoticeTone.warn)
                      : null,
                ),
                if (line.varianceQty != null && line.varianceQty != 0)
                  FactRow(
                    'Variance',
                    '${line.varianceQty! > 0 ? '+' : ''}${line.varianceQty} '
                        '${line.unit.code}',
                    strong: true,
                    ink: toneInk(scheme, NoticeTone.alert),
                  ),
                const SizedBox(height: 8),
                Text(
                  'How this was worked out: ${line.derivation}.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (line.countedAt != null)
                  Text(
                    'Counted at ${isoDateTime(line.countedAt)} by this device\'s '
                    'clock.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (line.status == StockStatus.uncounted ||
                    line.countStale) ...<Widget>[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => showStockSheet(
                      context,
                      runId: runId,
                      kind: EntryKind.vanCount,
                      initialSku: line.sku,
                    ),
                    child: Text(
                      line.countStale ? 'Count it again' : 'Count this SKU',
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _MoneySide extends StatelessWidget {
  const _MoneySide({required this.runId, required this.settlement});

  final String runId;
  final RunSettlement settlement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final money = settlement.money;
    final currency = money.currency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SectionHeading('2. Money'),
        Text(
          'billed = cash taken + credit extended, bill by bill; and the cash '
          'in hand against the cash handed over.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        PlainCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              FactRow(
                'Money reconciliation',
                money.isReconciled ? 'closed' : 'OPEN',
                strong: true,
                ink: money.isReconciled
                    ? toneInk(scheme, NoticeTone.ok)
                    : toneInk(scheme, NoticeTone.alert),
              ),
              FactRow(
                'Billed to outlets',
                formatMoney(money.billedMinor, currency),
              ),
              FactRow(
                'Cash taken on those bills',
                formatMoney(money.cashFromSalesMinor, currency),
              ),
              FactRow(
                'Credit extended (not cash)',
                formatMoney(money.creditExtendedMinor, currency),
              ),
              FactRow(
                'Not accounted for on bills',
                formatMoney(money.unexplainedMinor, currency),
                strong: true,
                ink: money.unexplainedMinor == 0
                    ? null
                    : toneInk(scheme, NoticeTone.alert),
              ),
              FactRow(
                'Free goods issued',
                '${money.freeGoodsUnits} units, billed at nothing',
              ),
            ],
          ),
        ),
        PlainCard(
          border: money.handoverRecorded && money.cashGapMinor == 0
              ? null
              : toneInk(scheme, NoticeTone.alert),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Cash in hand against cash handed over',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              FactRow(
                'Cash on this run\'s bills',
                formatMoney(money.cashFromSalesMinor, currency),
              ),
              FactRow(
                'Collected on earlier bills',
                formatMoney(money.collectionsMinor, currency),
              ),
              FactRow(
                'Cash in hand by the book',
                formatMoney(money.cashInHandMinor, currency),
                strong: true,
              ),
              FactRow(
                'Handed over',
                money.handoverRecorded
                    ? formatMoney(money.handedOverMinor!, currency)
                    : 'not recorded',
                strong: true,
                ink: money.handoverRecorded
                    ? null
                    : toneInk(scheme, NoticeTone.warn),
              ),
              if (money.handoverRecorded)
                FactRow(
                  money.cashGapMinor! > 0
                      ? 'SHORT'
                      : money.cashGapMinor! < 0
                      ? 'OVER'
                      : 'Difference',
                  formatMoney(money.cashGapMinor!.abs(), currency),
                  strong: true,
                  ink: money.cashGapMinor == 0
                      ? toneInk(scheme, NoticeTone.ok)
                      : toneInk(scheme, NoticeTone.alert),
                ),
              const SizedBox(height: 8),
              Text(
                'How this was worked out: ${money.cashDerivation}.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (!money.handoverRecorded) ...<Widget>[
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => showCashSheet(
                    context,
                    runId: runId,
                    kind: EntryKind.cashHandover,
                    suggestedMinor: money.cashInHandMinor,
                  ),
                  child: const Text('Record the handover'),
                ),
              ],
            ],
          ),
        ),
        if (money.invoices.isEmpty)
          const PlainCard(child: Text('No outlet was billed on this run.')),
        for (final invoice in money.invoices)
          PlainCard(
            border: invoice.isClean ? null : toneInk(scheme, NoticeTone.alert),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Bill ${invoice.invoiceNo} - ${invoice.outlet}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                FactRow('Billed', formatMoney(invoice.billedMinor, currency)),
                FactRow('Cash', formatMoney(invoice.cashMinor, currency)),
                FactRow('Credit', formatMoney(invoice.creditMinor, currency)),
                if (invoice.gapMinor != 0)
                  FactRow(
                    'Not accounted for',
                    formatMoney(invoice.gapMinor, currency),
                    strong: true,
                    ink: toneInk(scheme, NoticeTone.alert),
                  ),
                if (invoice.freeLineCount > 0)
                  FactRow('Free-goods lines', '${invoice.freeLineCount}'),
                const SizedBox(height: 6),
                Text(
                  invoice.derivation(currency),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  'Written ${isoDateTime(invoice.recordedAt)}'
                  '${invoice.eventAt == null ? '' : ', stated as '
                            '${isoDateTime(invoice.eventAt)}'}'
                  '${invoice.isLate ? ' - WRITTEN UP LATE' : ''}'
                  '${invoice.isCorrection ? ' - correction' : ''}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: invoice.isLate
                        ? toneInk(scheme, NoticeTone.warn)
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
