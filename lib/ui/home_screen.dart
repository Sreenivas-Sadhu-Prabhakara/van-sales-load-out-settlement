import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../domain/settlement.dart';
import 'app_scope.dart';
import 'common.dart';
import 'run_screen.dart';
import 'settings_screen.dart';

/// The list of runs on this device, newest first.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final runs = book.runs;
    final chain = book.chain;
    final credit = book.outletCredit.where((c) => c.balanceMinor != 0).toList();
    var outstanding = 0;
    for (final c in credit) {
      outstanding += c.balanceMinor;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Van settlement'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Price list and settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          if (store.loadFailure != null)
            NoticeCard(
              title: 'The stored book could not be read',
              body: store.loadFailure!,
              tone: NoticeTone.alert,
            ),
          if (store.saveError != null)
            NoticeCard(
              title: 'The last row was not saved',
              body: store.saveError!,
              tone: NoticeTone.alert,
            ),
          if (!store.isPersistent)
            const NoticeCard(
              title: 'This device will not keep the book',
              body:
                  'The app still works and still reconciles, but nothing is '
                  'stored: close it and the day is gone. Copy the sheet out '
                  'before you finish.',
              tone: NoticeTone.alert,
            ),
          if (!chain.isIntact)
            NoticeCard(
              title: 'The book has been tampered with',
              body:
                  'Row ${chain.brokenAtSeq}: ${chain.problem} Everything from '
                  'that row on is no longer evidence of anything.',
              tone: NoticeTone.alert,
            ),
          if (book.settings.skus.isEmpty)
            NoticeCard(
              title: 'Start with the price list',
              body:
                  'Add what the van carries - SKU code, name, the unit you '
                  'count it in and the price for one unit. Everything else in '
                  'the app is built on it.',
              tone: NoticeTone.warn,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
                child: const Text('Open the price list'),
              ),
            ),
          const SectionHeading('Runs'),
          if (runs.isEmpty)
            const PlainCard(
              child: Text(
                'No runs yet. Open one when the van is loaded: it is the day '
                'the stock and the cash will be settled against.',
              ),
            ),
          for (final run in runs) _RunTile(run: run),
          if (credit.isNotEmpty) ...<Widget>[
            const SectionHeading('Credit outstanding'),
            PlainCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  FactRow(
                    'Owed across all runs',
                    formatMoney(outstanding, book.settings.currency),
                    strong: true,
                  ),
                  const SizedBox(height: 6),
                  for (final c in credit)
                    FactRow(
                      c.outlet,
                      formatMoney(c.balanceMinor, book.settings.currency),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    'Credit extended less cash collected against earlier bills, '
                    'replayed from the book. A negative balance means an '
                    'outlet has paid more than the bills recorded here: '
                    'usually a bill that was never written up.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openRun(context),
        icon: const Icon(Icons.local_shipping_outlined),
        label: const Text('Open a run'),
      ),
    );
  }

  Future<void> _openRun(BuildContext context) async {
    final van = TextEditingController();
    final salesman = TextEditingController();
    final store = BookScope.read(context);
    final written = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Open a run'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: van,
              decoration: const InputDecoration(
                labelText: 'Van or vehicle no.',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: salesman,
              decoration: const InputDecoration(labelText: 'Salesman'),
            ),
            const SizedBox(height: 12),
            const Text(
              'The run is opened for today, from this device\'s clock. Nothing '
              'in this app can be back-dated.',
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    if (written != true) return;
    final problem = await store.openRun(van: van.text, salesman: salesman.text);
    van.dispose();
    salesman.dispose();
    if (!context.mounted) return;
    if (problem != null) {
      saySomething(context, problem);
      return;
    }
    final run = store.book.runs.first;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => RunScreen(runId: run.id)));
  }
}

class _RunTile extends StatelessWidget {
  const _RunTile({required this.run});

  final VanRun run;

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final settlement = store.settle(run.id);
    final scheme = Theme.of(context).colorScheme;
    final tone = settlement.canSettle
        ? NoticeTone.ok
        : settlement.uncounted.isNotEmpty || !settlement.money.handoverRecorded
        ? NoticeTone.warn
        : NoticeTone.alert;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        title: Text('${run.van} - ${run.salesman}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Text('Run day ${isoDate(run.runDate)}'),
            const SizedBox(height: 4),
            Text(
              settlement.headline,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: toneInk(scheme, tone),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => RunScreen(runId: run.id)),
        ),
      ),
    );
  }
}
