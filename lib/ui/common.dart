import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/settlement.dart';
import 'theme.dart';

/// How loud a notice is.
enum NoticeTone { alert, warn, ok, info }

Color toneInk(ColorScheme scheme, NoticeTone tone) => switch (tone) {
  NoticeTone.alert =>
    scheme.brightness == Brightness.dark
        ? const Color(0xFFFF8A80)
        : AppTheme.alertInk,
  NoticeTone.warn =>
    scheme.brightness == Brightness.dark
        ? const Color(0xFFFFC46B)
        : AppTheme.pendingInk,
  NoticeTone.ok =>
    scheme.brightness == Brightness.dark
        ? const Color(0xFF7BDCA0)
        : AppTheme.okInk,
  NoticeTone.info => scheme.onSurfaceVariant,
};

/// A boxed notice. Used for everything the salesman must not scroll past: a
/// book that would not load, an uncounted SKU, a cash gap, a broken chain.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    required this.title,
    required this.body,
    this.tone = NoticeTone.info,
    this.child,
    super.key,
  });

  final String title;
  final String body;
  final NoticeTone tone;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = toneInk(scheme, tone);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: Border(left: BorderSide(color: ink, width: 5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: ink),
          ),
          if (body.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(body, style: Theme.of(context).textTheme.bodyMedium),
          ],
          if (child != null) ...<Widget>[const SizedBox(height: 10), child!],
        ],
      ),
    );
  }
}

/// Where an SKU's count stands, as a chip. "Not counted" is a state of its
/// own and is never dressed up as a pass.
class StockChip extends StatelessWidget {
  const StockChip(this.status, {super.key});

  final StockStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = switch (status) {
      StockStatus.tallied => NoticeTone.ok,
      StockStatus.uncounted => NoticeTone.warn,
      StockStatus.short => NoticeTone.alert,
      StockStatus.over => NoticeTone.alert,
    };
    final ink = toneInk(scheme, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: ink),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(
        status.headline,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: ink,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A label and a value on one line - the shape this whole app exists to show.
class FactRow extends StatelessWidget {
  const FactRow(
    this.label,
    this.value, {
    this.strong = false,
    this.ink,
    super.key,
  });

  final String label;
  final String value;
  final bool strong;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: (strong ? text.titleMedium : text.bodyMedium)?.copyWith(
                color: ink,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A heading above a group of cards.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

/// A plain card to group rows inside.
class PlainCard extends StatelessWidget {
  const PlainCard({required this.child, this.border, super.key});

  final Widget child;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: border == null ? null : Border.all(color: border!),
      ),
      child: child,
    );
  }
}

/// An ISO date, the only date format that cannot be misread between India,
/// the Philippines and a spreadsheet.
String isoDate(DateTime? at) {
  if (at == null) return 'not stated';
  final local = at.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)}';
}

/// An ISO date and time, for a recording stamp.
String isoDateTime(DateTime? at) {
  if (at == null) return 'not stated';
  final local = at.toLocal();
  return '${isoDate(local)} ${_two(local.hour)}:${_two(local.minute)}';
}

/// Clock time on its own, for a row in a list.
String clockTime(DateTime at) {
  final local = at.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Puts [text] on the clipboard and says so. The only way data leaves this
/// app: the operator pastes it somewhere themselves.
Future<void> copyOut(BuildContext context, String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('$what copied. Paste it where you want it.')),
  );
}

/// Shows a refusal from the store, or a confirmation.
void saySomething(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
