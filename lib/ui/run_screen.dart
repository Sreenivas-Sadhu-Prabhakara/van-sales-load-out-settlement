import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../domain/quantity.dart';
import '../domain/register.dart';
import 'app_scope.dart';
import 'common.dart';
import 'forms.dart';
import 'settlement_screen.dart';

/// One run: everything the salesman does during the day, and the way through
/// to the settlement sheet.
class RunScreen extends StatelessWidget {
  const RunScreen({required this.runId, super.key});

  final String runId;

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final run = book.runById(runId);
    if (run == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Run')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: NoticeCard(
            title: 'That run is not in this book',
            body:
                'It was opened on another device, or the stored book could not '
                'be read. Nothing has been changed.',
            tone: NoticeTone.alert,
          ),
        ),
      );
    }
    final settlement = store.settle(runId);
    final currency = book.settings.currency;
    final rows = book.rowsOfRun(runId);
    final replaced = supersededIds(book.register);

    return Scaffold(
      appBar: AppBar(title: Text('${run.van} - ${isoDate(run.runDate)}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          if (store.saveError != null)
            NoticeCard(
              title: 'The last row was not saved',
              body: store.saveError!,
              tone: NoticeTone.alert,
            ),
          PlainCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Where the run stands',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                FactRow('Salesman', run.salesman),
                FactRow('SKUs on the van', '${settlement.stock.length}'),
                FactRow('Not counted yet', '${settlement.uncounted.length}'),
                FactRow(
                  'Billed to outlets',
                  formatMoney(settlement.money.billedMinor, currency),
                ),
                FactRow(
                  'Cash in hand',
                  formatMoney(settlement.money.cashInHandMinor, currency),
                  strong: true,
                ),
                FactRow(
                  'On credit (not cash)',
                  formatMoney(settlement.money.creditExtendedMinor, currency),
                ),
                FactRow(
                  'Free goods issued',
                  '${settlement.money.freeGoodsUnits} units',
                ),
              ],
            ),
          ),
          const SectionHeading('During the day'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _Action(
                label: 'Load stock',
                icon: Icons.inventory_2_outlined,
                onPressed: () => showStockSheet(
                  context,
                  runId: runId,
                  kind: EntryKind.loadOut,
                ),
              ),
              _Action(
                label: 'Bill an outlet',
                icon: Icons.receipt_long_outlined,
                onPressed: () => showSaleSheet(context, runId: runId),
              ),
              _Action(
                label: 'Collect old credit',
                icon: Icons.payments_outlined,
                onPressed: () => showCashSheet(
                  context,
                  runId: runId,
                  kind: EntryKind.creditCollection,
                ),
              ),
              _Action(
                label: 'Breakage',
                icon: Icons.report_gmailerrorred_outlined,
                onPressed: () => showStockSheet(
                  context,
                  runId: runId,
                  kind: EntryKind.breakage,
                ),
              ),
            ],
          ),
          const SectionHeading('At the depot, at the end'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _Action(
                label: 'Return stock',
                icon: Icons.assignment_return_outlined,
                onPressed: () => showStockSheet(
                  context,
                  runId: runId,
                  kind: EntryKind.returnIn,
                ),
              ),
              _Action(
                label: 'Count the van',
                icon: Icons.checklist_outlined,
                onPressed: () => showStockSheet(
                  context,
                  runId: runId,
                  kind: EntryKind.vanCount,
                ),
              ),
              _Action(
                label: 'Hand cash over',
                icon: Icons.account_balance_wallet_outlined,
                onPressed: () => showCashSheet(
                  context,
                  runId: runId,
                  kind: EntryKind.cashHandover,
                  suggestedMinor: settlement.money.cashInHandMinor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettlementScreen(runId: runId),
              ),
            ),
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Settlement sheet'),
          ),
          const SectionHeading('The book, row by row'),
          Text(
            'Append-only. Nothing here can be edited or deleted; a mistake is '
            'corrected by writing a new row that supersedes it and says why. '
            'The time beside each row is from the device clock.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          for (final row in rows.reversed)
            _RowTile(
              row: row,
              currency: currency,
              superseded: replaced.contains(row.id),
            ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 168,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label, textAlign: TextAlign.center),
    ),
  );
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.row,
    required this.currency,
    required this.superseded,
  });

  final RegisterEntry row;
  final Currency currency;
  final bool superseded;

  String get _what {
    switch (row.kind) {
      case EntryKind.runOpen:
        return 'Run opened: ${row.van}, ${row.person}';
      case EntryKind.loadOut:
      case EntryKind.returnIn:
      case EntryKind.breakage:
      case EntryKind.vanCount:
        return '${row.kind.label}: ${row.sku} '
            '${formatQty(row.qty, row.unit ?? QtyUnit.pcs)}';
      case EntryKind.sale:
        return 'Bill ${row.invoiceNo} to ${row.outlet}: '
            '${formatMoney(row.billedMinor, currency)}';
      case EntryKind.creditCollection:
        return 'Collected from ${row.outlet}: '
            '${formatMoney(row.cashMinor, currency)}';
      case EntryKind.cashHandover:
        return 'Cash to ${row.person}: '
            '${formatMoney(row.cashMinor, currency)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final detail = <String>[
      'row ${row.seq}',
      'written ${clockTime(row.recordedAt)}',
      if (row.eventAt != null) 'stated ${clockTime(row.eventAt!)}',
      if (row.kind == EntryKind.sale)
        'cash ${formatAmount(row.cashMinor, currency)} / credit '
            '${formatAmount(row.creditMinor, currency)}',
    ].join(' - ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(
          _what,
          style: superseded
              ? TextStyle(
                  decoration: TextDecoration.lineThrough,
                  color: scheme.onSurfaceVariant,
                )
              : null,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Text(detail),
            if (row.reason.isNotEmpty) Text('Reason: ${row.reason}'),
            Wrap(
              spacing: 8,
              children: <Widget>[
                if (row.isLate)
                  _Flag('written up late', toneInk(scheme, NoticeTone.warn)),
                if (row.isCorrection)
                  _Flag('correction', toneInk(scheme, NoticeTone.warn)),
                if (superseded)
                  _Flag('superseded', toneInk(scheme, NoticeTone.info)),
              ],
            ),
          ],
        ),
        trailing: superseded || row.kind == EntryKind.runOpen
            ? null
            : IconButton(
                icon: const Icon(Icons.edit_note_outlined),
                tooltip: 'Append a correction',
                onPressed: () => _correct(context),
              ),
      ),
    );
  }

  void _correct(BuildContext context) {
    switch (row.kind) {
      case EntryKind.sale:
        showSaleSheet(context, runId: row.runId, correcting: row);
      case EntryKind.loadOut:
      case EntryKind.returnIn:
      case EntryKind.breakage:
      case EntryKind.vanCount:
        showStockSheet(
          context,
          runId: row.runId,
          kind: row.kind,
          correcting: row,
        );
      case EntryKind.creditCollection:
      case EntryKind.cashHandover:
        saySomething(
          context,
          'Write the corrected amount as a new row and say why in its note. '
          'A cash row is never edited.',
        );
      case EntryKind.runOpen:
        break;
    }
  }
}

class _Flag extends StatelessWidget {
  const _Flag(this.text, this.ink);

  final String text;
  final Color ink;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: ink),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: ink, fontSize: 13),
      ),
    ),
  );
}
