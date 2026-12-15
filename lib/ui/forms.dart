import 'package:flutter/material.dart';

import '../data/book_store.dart';
import '../domain/catalog.dart';
import '../domain/money.dart';
import '../domain/quantity.dart';
import '../domain/register.dart';
import 'app_scope.dart';
import 'common.dart';

/// Every sheet that writes a row.
///
/// They all work the same way: fill in, press the one button, and the store
/// either appends the row or hands back a refusal in words, which is shown as
/// written. No sheet has a delete button, because the book has no delete path.

/// Opens the sheet that records a stock movement: a load, a return, a breakage
/// or a count.
Future<void> showStockSheet(
  BuildContext context, {
  required String runId,
  required EntryKind kind,
  String? initialSku,
  RegisterEntry? correcting,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _SheetFrame(
    child: _StockSheet(
      runId: runId,
      kind: kind,
      initialSku: initialSku ?? correcting?.sku,
      correcting: correcting,
    ),
  ),
);

/// Opens the sheet that bills an outlet from van stock.
Future<void> showSaleSheet(
  BuildContext context, {
  required String runId,
  RegisterEntry? correcting,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _SheetFrame(
    child: _SaleSheet(runId: runId, correcting: correcting),
  ),
);

/// Opens the sheet that records cash against an earlier bill, or cash handed
/// to the cashier.
Future<void> showCashSheet(
  BuildContext context, {
  required String runId,
  required EntryKind kind,
  String? initialOutlet,
  int? suggestedMinor,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _SheetFrame(
    child: _CashSheet(
      runId: runId,
      kind: kind,
      initialOutlet: initialOutlet,
      suggestedMinor: suggestedMinor,
    ),
  ),
);

/// Keeps every sheet off the keyboard and to a readable width.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: 16,
      right: 16,
      top: 16,
      bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
    ),
    child: SingleChildScrollView(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: child,
      ),
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.title, {this.note = ''});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      if (note.isNotEmpty) ...<Widget>[
        const SizedBox(height: 6),
        Text(
          note,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      const SizedBox(height: 14),
    ],
  );
}

/// The SKU picker. Every item carries an explicit value; there is no
/// placeholder item that could be submitted as if it were an SKU.
class _SkuField extends StatelessWidget {
  const _SkuField({
    required this.skus,
    required this.value,
    required this.onChanged,
    required this.currency,
  });

  final List<Sku> skus;
  final String? value;
  final ValueChanged<String?> onChanged;
  final Currency currency;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'SKU'),
    items: <DropdownMenuItem<String>>[
      for (final sku in skus)
        DropdownMenuItem<String>(
          value: sku.code,
          child: Text(
            '${sku.code} - ${sku.name} '
            '(${sku.unit.code}, ${formatMoney(sku.priceMinor, currency)})',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: onChanged,
  );
}

class _StockSheet extends StatefulWidget {
  const _StockSheet({
    required this.runId,
    required this.kind,
    this.initialSku,
    this.correcting,
  });

  final String runId;
  final EntryKind kind;
  final String? initialSku;
  final RegisterEntry? correcting;

  @override
  State<_StockSheet> createState() => _StockSheetState();
}

class _StockSheetState extends State<_StockSheet> {
  final TextEditingController _qty = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  String? _sku;
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sku = widget.initialSku;
    if (widget.correcting != null) _qty.text = '${widget.correcting!.qty}';
  }

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    super.dispose();
  }

  String get _title => switch (widget.kind) {
    EntryKind.loadOut => 'Load stock onto the van',
    EntryKind.returnIn => 'Return stock to the depot',
    EntryKind.breakage => 'Write stock off',
    EntryKind.vanCount => 'Count what is on the van',
    _ => 'Stock row',
  };

  String get _note => switch (widget.kind) {
    EntryKind.loadOut =>
      'What went on the van at the depot this morning, in the unit you count '
          'it in.',
    EntryKind.returnIn => 'Unsold stock handed back over the counter.',
    EntryKind.breakage =>
      'Broken, leaked or expired on the van. Say what happened: a write-off '
          'with no reason is the first thing the depot will question.',
    EntryKind.vanCount =>
      'The physical count at the back of the van. Zero is a real count and is '
          'not the same as leaving an SKU uncounted.',
    _ => '',
  };

  Future<void> _save() async {
    final store = BookScope.read(context);
    final sku = _sku;
    if (sku == null) {
      setState(() => _problem = 'Choose the SKU.');
      return;
    }
    final catalogue = store.book.settings.skuByCode(sku);
    if (catalogue == null) {
      setState(() => _problem = '$sku is no longer on the price list.');
      return;
    }
    final qty = parseQty(_qty.text);
    if (!qty.isOk) {
      setState(() => _problem = qty.problem);
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final correcting = widget.correcting;
    String? result;
    switch (widget.kind) {
      case EntryKind.loadOut:
        result = await store.recordLoad(
          runId: widget.runId,
          sku: sku,
          unit: catalogue.unit,
          qty: qty.qty,
          reason: _reason.text,
          supersedesId: correcting?.id,
        );
      case EntryKind.returnIn:
        result = await store.recordReturn(
          runId: widget.runId,
          sku: sku,
          unit: catalogue.unit,
          qty: qty.qty,
          reason: _reason.text,
          supersedesId: correcting?.id,
        );
      case EntryKind.breakage:
        result = await store.recordBreakage(
          runId: widget.runId,
          sku: sku,
          unit: catalogue.unit,
          qty: qty.qty,
          reason: _reason.text,
          supersedesId: correcting?.id,
        );
      case EntryKind.vanCount:
        result = await store.recordCount(
          runId: widget.runId,
          sku: sku,
          unit: catalogue.unit,
          qty: qty.qty,
          reason: _reason.text,
          supersedesId: correcting?.id,
        );
      default:
        result = 'That row cannot be written from here.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (result != null) {
      setState(() => _problem = result);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final skus = store.book.settings.skus;
    final correcting = widget.correcting;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _SheetTitle(_title, note: _note),
        if (correcting != null)
          NoticeCard(
            title: 'Correcting row ${correcting.seq}',
            body:
                'The old row stays in the book and keeps its seal. This new '
                'row supersedes it, and the reason you write below is what the '
                'depot reads when the figures move.',
            tone: NoticeTone.warn,
          ),
        if (skus.isEmpty)
          const NoticeCard(
            title: 'No SKUs on the price list yet',
            body: 'Add what the van carries in Settings first.',
            tone: NoticeTone.warn,
          )
        else ...<Widget>[
          _SkuField(
            skus: skus,
            value: _sku,
            currency: store.book.settings.currency,
            onChanged: (value) => setState(() => _sku = value),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _qty,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText:
                  'Quantity'
                  '${_sku == null ? '' : ' in '
                            '${store.book.settings.skuByCode(_sku!)?.unit.code ?? ''}'}',
              helperText: 'Whole units only. Nothing is rounded for you.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: InputDecoration(
              labelText: widget.kind == EntryKind.breakage || correcting != null
                  ? 'Reason'
                  : 'Note (optional)',
            ),
          ),
          if (_problem != null) ...<Widget>[
            const SizedBox(height: 12),
            NoticeCard(
              title: 'Not written',
              body: _problem!,
              tone: NoticeTone.alert,
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? 'Writing...' : 'Write this row'),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

class _SaleSheet extends StatefulWidget {
  const _SaleSheet({required this.runId, this.correcting});

  final String runId;
  final RegisterEntry? correcting;

  @override
  State<_SaleSheet> createState() => _SaleSheetState();
}

class _SaleSheetState extends State<_SaleSheet> {
  final TextEditingController _outlet = TextEditingController();
  final TextEditingController _invoice = TextEditingController();
  final TextEditingController _cash = TextEditingController();
  final TextEditingController _credit = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  final TextEditingController _lineQty = TextEditingController();
  final List<SaleLine> _lines = <SaleLine>[];
  String? _sku;
  bool _free = false;
  String? _problem;
  bool _busy = false;
  TimeOfDay? _happenedAt;

  @override
  void initState() {
    super.initState();
    final correcting = widget.correcting;
    if (correcting != null) {
      _outlet.text = correcting.outlet;
      _invoice.text = correcting.invoiceNo;
      _lines.addAll(correcting.lines);
    }
  }

  @override
  void dispose() {
    _outlet.dispose();
    _invoice.dispose();
    _cash.dispose();
    _credit.dispose();
    _reason.dispose();
    _lineQty.dispose();
    super.dispose();
  }

  int get _billedMinor {
    var total = 0;
    for (final line in _lines) {
      total += line.valueMinor;
    }
    return total;
  }

  void _addLine(BookStore store) {
    final sku = _sku;
    if (sku == null) {
      setState(() => _problem = 'Choose the SKU for the line.');
      return;
    }
    final catalogue = store.book.settings.skuByCode(sku);
    if (catalogue == null) {
      setState(() => _problem = '$sku is no longer on the price list.');
      return;
    }
    final qty = parseQty(_lineQty.text);
    if (!qty.isOk) {
      setState(() => _problem = qty.problem);
      return;
    }
    setState(() {
      _lines.add(
        SaleLine(
          sku: catalogue.code,
          unit: catalogue.unit,
          qty: qty.qty,
          unitPriceMinor: _free ? 0 : catalogue.priceMinor,
          isFree: _free,
        ),
      );
      _lineQty.clear();
      _free = false;
      _problem = null;
    });
  }

  Future<void> _save() async {
    final store = BookScope.read(context);
    final currency = store.book.settings.currency;
    final cash = _cash.text.trim().isEmpty
        ? const AmountParse.ok(0)
        : parseAmount(_cash.text, currency);
    if (!cash.isOk) {
      setState(() => _problem = 'Cash: ${cash.problem}');
      return;
    }
    final credit = _credit.text.trim().isEmpty
        ? const AmountParse.ok(0)
        : parseAmount(_credit.text, currency);
    if (!credit.isOk) {
      setState(() => _problem = 'Credit: ${credit.problem}');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final result = await store.recordSale(
      runId: widget.runId,
      outlet: _outlet.text,
      invoiceNo: _invoice.text,
      lines: List<SaleLine>.unmodifiable(_lines),
      cashMinor: cash.minor,
      creditMinor: credit.minor,
      eventAt: _assertedTime(),
      reason: _reason.text,
      supersedesId: widget.correcting?.id,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result != null) {
      setState(() => _problem = result);
      return;
    }
    Navigator.of(context).pop();
  }

  /// What the salesman asserts about when the sale happened, which is kept
  /// apart from the recording time the device stamps on the row.
  DateTime? _assertedTime() {
    final chosen = _happenedAt;
    if (chosen == null) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, chosen.hour, chosen.minute);
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final currency = store.book.settings.currency;
    final skus = store.book.settings.skus;
    final correcting = widget.correcting;
    final scheme = Theme.of(context).colorScheme;
    final cashMinor = parseAmount(
      _cash.text.trim().isEmpty ? '0' : _cash.text,
      currency,
    );
    final creditMinor = parseAmount(
      _credit.text.trim().isEmpty ? '0' : _credit.text,
      currency,
    );
    final accounted =
        (cashMinor.isOk ? cashMinor.minor : 0) +
        (creditMinor.isOk ? creditMinor.minor : 0);
    final gap = _billedMinor - accounted;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _SheetTitle(
          correcting == null ? 'Bill an outlet' : 'Correct a bill',
          note:
              'Cash, credit and free goods are three different things here and '
              'stay that way all the way to the settlement sheet.',
        ),
        if (correcting != null)
          NoticeCard(
            title: 'Correcting row ${correcting.seq}',
            body:
                'The old bill stays in the book. Write the whole corrected bill '
                'again, and say why below.',
            tone: NoticeTone.warn,
          ),
        TextField(
          controller: _outlet,
          decoration: const InputDecoration(labelText: 'Outlet'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _invoice,
          decoration: const InputDecoration(
            labelText: 'Bill number left with the outlet',
          ),
        ),
        const SizedBox(height: 18),
        Text('Lines', style: Theme.of(context).textTheme.titleMedium),
        for (var i = 0; i < _lines.length; i++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${_lines[i].sku} ${formatQty(_lines[i].qty, _lines[i].unit)}'
              '${_lines[i].isFree ? ' FREE' : ''}',
            ),
            subtitle: Text(
              _lines[i].isFree
                  ? 'Free goods: moves stock, bills nothing'
                  : '${formatMoney(_lines[i].unitPriceMinor, currency)} each = '
                        '${formatMoney(_lines[i].valueMinor, currency)}',
            ),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Take this line off the bill before writing it',
              onPressed: () => setState(() => _lines.removeAt(i)),
            ),
          ),
        if (skus.isEmpty)
          const NoticeCard(
            title: 'No SKUs on the price list yet',
            body: 'Add what the van carries in Settings first.',
            tone: NoticeTone.warn,
          )
        else ...<Widget>[
          _SkuField(
            skus: skus,
            value: _sku,
            currency: currency,
            onChanged: (value) => setState(() => _sku = value),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _lineQty,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Free'),
                  value: _free,
                  onChanged: (value) => setState(() => _free = value),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _addLine(store),
            child: const Text('Add line'),
          ),
        ],
        const SizedBox(height: 18),
        FactRow(
          'Billed value',
          formatMoney(_billedMinor, currency),
          strong: true,
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _cash,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Cash taken (${currency.code})',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _credit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'On credit (${currency.code})',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FactRow(
          'Not accounted for',
          formatMoney(gap, currency),
          strong: true,
          ink: gap == 0
              ? toneInk(scheme, NoticeTone.ok)
              : toneInk(scheme, NoticeTone.alert),
        ),
        Text(
          gap == 0
              ? 'Cash plus credit covers the bill.'
              : 'This bill does not account for all of itself. Write it as it '
                    'is if that is the truth - the settlement sheet will show '
                    'the gap by name.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            _happenedAt == null
                ? 'Billed just now'
                : 'Billed at ${_happenedAt!.hour.toString().padLeft(2, '0')}:'
                      '${_happenedAt!.minute.toString().padLeft(2, '0')} today',
          ),
          subtitle: const Text(
            'The time this row is written comes from the device and is kept '
            'beside what you assert. A row written long after the sale is '
            'marked late.',
          ),
          trailing: TextButton(
            onPressed: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.now(),
              );
              if (picked != null) setState(() => _happenedAt = picked);
            },
            child: const Text('Set time'),
          ),
        ),
        if (correcting != null) ...<Widget>[
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(
              labelText: 'Reason for the correction',
            ),
          ),
        ],
        if (_problem != null) ...<Widget>[
          const SizedBox(height: 12),
          NoticeCard(
            title: 'Not written',
            body: _problem!,
            tone: NoticeTone.alert,
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy || _lines.isEmpty ? null : _save,
          child: Text(_busy ? 'Writing...' : 'Write this bill'),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _CashSheet extends StatefulWidget {
  const _CashSheet({
    required this.runId,
    required this.kind,
    this.initialOutlet,
    this.suggestedMinor,
  });

  final String runId;
  final EntryKind kind;
  final String? initialOutlet;
  final int? suggestedMinor;

  @override
  State<_CashSheet> createState() => _CashSheetState();
}

class _CashSheetState extends State<_CashSheet> {
  final TextEditingController _who = TextEditingController();
  final TextEditingController _invoice = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialOutlet != null) _who.text = widget.initialOutlet!;
  }

  @override
  void dispose() {
    _who.dispose();
    _invoice.dispose();
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  bool get _isHandover => widget.kind == EntryKind.cashHandover;

  Future<void> _save() async {
    final store = BookScope.read(context);
    final currency = store.book.settings.currency;
    final amount = parseAmount(_amount.text, currency);
    if (!amount.isOk) {
      setState(() => _problem = amount.problem);
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final result = _isHandover
        ? await store.recordHandover(
            runId: widget.runId,
            receivedBy: _who.text,
            cashMinor: amount.minor,
            reason: _reason.text,
          )
        : await store.recordCollection(
            runId: widget.runId,
            outlet: _who.text,
            invoiceNo: _invoice.text,
            cashMinor: amount.minor,
            reason: _reason.text,
          );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result != null) {
      setState(() => _problem = result);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final currency = store.book.settings.currency;
    final suggested = widget.suggestedMinor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _SheetTitle(
          _isHandover
              ? 'Hand the cash over'
              : 'Collect against an earlier bill',
          note: _isHandover
              ? 'Cash counted into the cashier\'s hands at the depot. Until '
                    'this row exists the money side of the day is open, not '
                    'clear.'
              : 'Cash taken today against a bill from an earlier run. It is in '
                    'hand, but it is not today\'s sale, and it never touches '
                    'today\'s billed value.',
        ),
        TextField(
          controller: _who,
          decoration: InputDecoration(
            labelText: _isHandover ? 'Received by' : 'Outlet paying',
          ),
        ),
        if (!_isHandover) ...<Widget>[
          const SizedBox(height: 12),
          TextField(
            controller: _invoice,
            decoration: const InputDecoration(
              labelText: 'Bill number being paid (optional)',
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Cash (${currency.code})',
            helperText: suggested == null
                ? null
                : 'Cash in hand by the book: '
                      '${formatMoney(suggested, currency)}. Count the notes; do '
                      'not copy this figure.',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
        ),
        if (_problem != null) ...<Widget>[
          const SizedBox(height: 12),
          NoticeCard(
            title: 'Not written',
            body: _problem!,
            tone: NoticeTone.alert,
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Writing...' : 'Write this row'),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
