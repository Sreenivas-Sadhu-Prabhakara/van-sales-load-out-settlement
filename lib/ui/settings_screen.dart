import 'package:flutter/material.dart';

import '../domain/catalog.dart';
import '../domain/money.dart';
import '../domain/quantity.dart';
import 'app_scope.dart';
import 'common.dart';

/// The price list, the depot's name and the currency: the only part of the
/// book that can be changed, and the only screen with no append-only rules.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final settings = store.book.settings;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Price list and settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          const SectionHeading('Depot'),
          PlainCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _DepotField(name: settings.depotName),
                const SizedBox(height: 16),
                Text(
                  'Currency',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  children: <Widget>[
                    for (final currency in Currency.values)
                      ChoiceChip(
                        label: Text(currency.code),
                        selected: settings.currency == currency,
                        onSelected: (_) async {
                          final problem = await store.setCurrency(currency);
                          if (problem != null && context.mounted) {
                            saySomething(context, problem);
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Amounts are kept as whole ${settings.currency.minorName}, '
                  'never as a decimal number the app could drift on. The '
                  'currency is fixed once the book holds any money: reading '
                  'stored ${settings.currency.minorName} as another currency '
                  'would restate every settled day.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SectionHeading('What the van carries'),
          Text(
            'Declare each SKU in the unit you actually count on the van. The '
            'app never converts between units - it does not know how many '
            'pieces are in your case - so loading in cases and counting in '
            'pieces cannot be reconciled.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          if (settings.skus.isEmpty)
            const PlainCard(child: Text('Nothing on the price list yet.')),
          for (final sku in settings.skus)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('${sku.code} - ${sku.name}'),
                subtitle: Text(
                  'One ${sku.unit.code} = '
                  '${formatMoney(sku.priceMinor, settings.currency)}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: 'Change the name or price',
                      onPressed: () => _showSkuSheet(context, existing: sku),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Take it off the price list',
                      onPressed: () async {
                        final problem = await store.removeSku(sku.code);
                        if (problem != null && context.mounted) {
                          saySomething(context, problem);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () => _showSkuSheet(context),
            icon: const Icon(Icons.add),
            label: const Text('Add an SKU'),
          ),
          const SectionHeading('What this app stores'),
          const PlainCard(
            child: Text(
              'One document in this app\'s own storage, on this device, and '
              'nowhere else: the price list and every row ever written. It '
              'holds outlet names and what each of them owes. Anybody who can '
              'unlock this phone and open the app can read all of it, so lock '
              'the phone. There is no account, no server and no sync. Copy the '
              'book out as CSV now and then: that is the only backup, and you '
              'have to remember to take it.',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSkuSheet(BuildContext context, {Sku? existing}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
          ),
          child: SingleChildScrollView(child: _SkuSheet(existing: existing)),
        ),
      );
}

class _DepotField extends StatefulWidget {
  const _DepotField({required this.name});

  final String name;

  @override
  State<_DepotField> createState() => _DepotFieldState();
}

class _DepotFieldState extends State<_DepotField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.name,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    decoration: const InputDecoration(
      labelText: 'Distributor or depot',
      helperText: 'Printed on the settlement sheet.',
    ),
    onSubmitted: (value) async {
      final problem = await BookScope.read(context).setDepotName(value);
      if (problem != null && context.mounted) saySomething(context, problem);
    },
  );
}

class _SkuSheet extends StatefulWidget {
  const _SkuSheet({this.existing});

  final Sku? existing;

  @override
  State<_SkuSheet> createState() => _SkuSheetState();
}

class _SkuSheetState extends State<_SkuSheet> {
  final TextEditingController _code = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _price = TextEditingController();
  QtyUnit _unit = QtyUnit.pcs;
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _code.text = existing.code;
      _name.text = existing.name;
      _unit = existing.unit;
      // Integer division on purpose: not even a prefilled field is allowed to
      // put money through a binary float.
      _price.text =
          '${existing.priceMinor ~/ 100}.'
          '${(existing.priceMinor % 100).toString().padLeft(2, '0')}';
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final store = BookScope.read(context);
    final currency = store.book.settings.currency;
    final price = parseAmount(_price.text, currency);
    if (!price.isOk) {
      setState(() => _problem = price.problem);
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final problem = widget.existing == null
        ? await store.addSku(
            code: _code.text,
            name: _name.text,
            unit: _unit,
            priceMinor: price.minor,
          )
        : await store.updateSku(
            code: widget.existing!.code,
            name: _name.text,
            unit: _unit,
            priceMinor: price.minor,
          );
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final currency = store.book.settings.currency;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          widget.existing == null
              ? 'Add an SKU'
              : 'Change ${widget.existing!.code}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _code,
          enabled: widget.existing == null,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'SKU code',
            helperText: 'Fixed once it is in use: every row refers to it.',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          decoration: const InputDecoration(
            labelText: 'What the shop calls it',
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<QtyUnit>(
          initialValue: _unit,
          decoration: const InputDecoration(labelText: 'Counted in'),
          items: <DropdownMenuItem<QtyUnit>>[
            for (final unit in QtyUnit.values)
              DropdownMenuItem<QtyUnit>(
                value: unit,
                child: Text('${unit.code} (${unit.label})'),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _unit = value);
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _price,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Price for one ${_unit.code} (${currency.code})',
            helperText:
                'Copied onto each sale line when it is billed, so changing it '
                'later never moves a settled day.',
          ),
        ),
        if (_problem != null) ...<Widget>[
          const SizedBox(height: 12),
          NoticeCard(
            title: 'Not saved',
            body: _problem!,
            tone: NoticeTone.alert,
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving...' : 'Save'),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
