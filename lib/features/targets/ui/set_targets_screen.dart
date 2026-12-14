import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../data/targets.dart';

/// Set targets (`targets.manage`, docs/api/targets.md "App implementation"):
/// one month, the SOs in scope with their three amounts, saved together with
/// `PUT /targets/bulk` (all or nothing). Only the SOs whose figures changed
/// are sent, since each one sent gets a notification. With [soId], only
/// that SO is listed.
class SetTargetsScreen extends ConsumerStatefulWidget {
  const SetTargetsScreen({super.key, required this.month, this.soId});

  final String month;
  final String? soId;

  @override
  ConsumerState<SetTargetsScreen> createState() => _SetTargetsScreenState();
}

/// The three amount fields of one SO and what they started from.
class _Row {
  _Row(this.t)
    : primary = TextEditingController(text: _start(t, t.primary.target)),
      secondary = TextEditingController(text: _start(t, t.secondary.target)),
      collection = TextEditingController(text: _start(t, t.collection.target));

  final Targets t;
  final TextEditingController primary;
  final TextEditingController secondary;
  final TextEditingController collection;

  /// Server-side problem with this row from the last save.
  String? problem;

  static String _start(Targets t, String amount) =>
      t.isSet ? amountForField(amount) : '';

  List<TextEditingController> get fields => [primary, secondary, collection];

  String? _orig(String amount) => t.isSet ? normalizeAmount(amount) : null;

  bool get changed =>
      normalizeAmount(primary.text) != _orig(t.primary.target) ||
      normalizeAmount(secondary.text) != _orig(t.secondary.target) ||
      normalizeAmount(collection.text) != _orig(t.collection.target);

  /// What to send, or null while a field of a changed row is empty.
  TargetAmounts? get amounts {
    final p = normalizeAmount(primary.text);
    final s = normalizeAmount(secondary.text);
    final c = normalizeAmount(collection.text);
    if (p == null || s == null || c == null) return null;
    return TargetAmounts(p, s, c);
  }

  void dispose() {
    for (final f in fields) {
      f.dispose();
    }
  }
}

class _SetTargetsScreenState extends ConsumerState<SetTargetsScreen> {
  final _rows = <String, _Row>{};
  final _search = TextEditingController();
  bool _submitted = false;
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    for (final r in _rows.values) {
      r.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  /// Rows built once from the first list that arrives; a later refresh
  /// doesn't wipe what's typed.
  List<_Row> _rowsFor(List<Targets> team) {
    for (final t in team) {
      if (widget.soId != null && t.soId != widget.soId) continue;
      _rows.putIfAbsent(t.soId, () => _Row(t));
    }
    final rows = _rows.values.toList()
      ..sort((a, b) => a.t.soName.compareTo(b.t.soName));
    return rows;
  }

  List<_Row> get _changed => [
    for (final r in _rows.values)
      if (r.changed) r,
  ];

  Future<void> _save() async {
    final changed = _changed;
    setState(() {
      _submitted = true;
      _problem = null;
      for (final r in _rows.values) {
        r.problem = null;
      }
    });
    if (changed.isEmpty) return;
    if (changed.any((r) => r.amounts == null)) {
      setState(
        () => _problem =
            'Fill in all three amounts for each Sales Officer you change (0 for none).',
      );
      return;
    }
    final n = changed.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          n == 1
              ? 'Save targets for ${changed.first.t.soName}?'
              : 'Save targets for $n Sales Officers?',
        ),
        content: Text(
          '${fmt.month(widget.month)}. '
          '${n == 1 ? 'They get' : 'Each of them gets'} a notification.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(targetsRepositoryProvider).setMany(widget.month, {
        for (final r in changed) r.t.soId: r.amounts!,
      });
      ref.invalidate(teamTargetsProvider(widget.month));
      ref.invalidate(myTargetsProvider(widget.month));
      for (final r in changed) {
        ref.invalidate(targetDetailProvider((r.t.soId, widget.month)));
      }
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.of(context).pop(n);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _problem = _explain(e, changed));
    } catch (e) {
      if (mounted) setState(() => _problem = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Puts `items.N.*` errors on their SO's card; returns the summary.
  String _explain(ApiException e, List<_Row> sent) {
    var marked = 0;
    for (final MapEntry(:key, :value) in e.fieldErrors.entries) {
      final m = RegExp(r'^items\.(\d+)\.').firstMatch(key);
      final i = m == null ? null : int.tryParse(m.group(1)!);
      if (i == null || i >= sent.length) continue;
      sent[i].problem = switch (e.code) {
        'NOT_A_SALES_OFFICER' => 'No longer an active Sales Officer.',
        _ => value,
      };
      marked++;
    }
    return switch (e.code) {
      'NOT_A_SALES_OFFICER' when marked > 0 =>
        'Nothing was saved. Remove the changes marked below and try again.',
      'NOT_A_SALES_OFFICER' =>
        'Nothing was saved: one of them is no longer an active Sales Officer. Pull down on Targets to refresh the list.',
      'NOT_FOUND' =>
        'Nothing was saved: one of them is no longer in your area. Go back and refresh the list.',
      'VALIDATION_ERROR' when marked > 0 =>
        'Nothing was saved. Fix the amounts marked below.',
      _ => 'Nothing was saved. ${friendlyError(e)}',
    };
  }

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Discard your changes?'),
          content: const Text("The targets you've typed won't be saved."),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final team = ref.watch(teamTargetsProvider(widget.month));
    final dirty = _changed.isNotEmpty;
    final n = _changed.length;

    return PopScope(
      canPop: !dirty || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: WarmBackground(
          child: Column(
            children: [
              const SoftHeader(title: 'Set targets'),
              Expanded(
                child: switch (team) {
                  AsyncValue(:final value?) => _list(value),
                  AsyncError(:final error) => _LoadError(
                    message: friendlyError(error),
                    onRetry: () =>
                        ref.invalidate(teamTargetsProvider(widget.month)),
                  ),
                  _ => const Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                },
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: Space.x4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                  child: FilledButton(
                    onPressed: _saving || !dirty ? null : _save,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(
                      _saving
                          ? 'Saving…'
                          : n == 0
                          ? 'No changes yet'
                          : n == 1
                          ? 'Save 1 change'
                          : 'Save $n changes',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(Saved<List<Targets>> saved) {
    final rows = _rowsFor(saved.data);
    final q = _search.text.trim().toLowerCase();
    final shown = [
      for (final r in rows)
        if (q.isEmpty || r.t.soName.toLowerCase().contains(q)) r,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x2,
        Space.x4,
        Space.x6,
      ),
      children: [
        Text(
          fmt.month(widget.month),
          style: AppText.headline,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.x1),
        Text(
          saved.savedAt != null
              ? 'Offline · list saved ${fmt.relative(saved.savedAt)}. Saving needs a connection.'
              : 'Amounts in taka. Only the Sales Officers you change are saved and told.',
          style: AppText.caption,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.x4),
        if (rows.length > 6) ...[
          SearchPill(
            hint: 'Search Sales Officers',
            controller: _search,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.x4),
        ],
        if (_problem != null) ...[
          FormErrorBox(_problem!),
          const SizedBox(height: Space.x4),
        ],
        if (rows.isEmpty)
          SoftCard(
            child: Text(
              'No Sales Officers in your area for this month.',
              style: AppText.body.copyWith(color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ),
        for (final r in shown) ...[
          _SoCard(
            row: r,
            submitted: _submitted,
            enabled: !_saving,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: Space.x3),
        ],
      ],
    );
  }
}

class _SoCard extends StatelessWidget {
  const _SoCard({
    required this.row,
    required this.submitted,
    required this.enabled,
    required this.onChanged,
  });

  final _Row row;
  final bool submitted;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final changed = row.changed;
    final incomplete = submitted && changed && row.amounts == null;
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(row.t.soName, style: AppText.bodyStrong)),
              if (changed)
                const StatusPill(label: 'Changed', tone: StatusTone.warning)
              else if (!row.t.isSet)
                const StatusPill(label: 'Not set', tone: StatusTone.neutral),
            ],
          ),
          const SizedBox(height: Space.x3),
          for (final (i, (label, ctl)) in [
            ('Primary', row.primary),
            ('Secondary', row.secondary),
            ('Collection', row.collection),
          ].indexed) ...[
            if (i > 0) const SizedBox(height: Space.x3),
            _AmountField(
              label: label,
              controller: ctl,
              enabled: enabled,
              missing: incomplete && normalizeAmount(ctl.text) == null,
              onChanged: onChanged,
            ),
          ],
          if (row.problem != null) ...[
            const SizedBox(height: Space.x2),
            Text(
              row.problem!,
              style: AppText.caption.copyWith(color: AppColors.danger),
            ),
          ],
        ],
      ),
    );
  }
}

/// A taka amount: digits and up to 2 decimals. The label sits beside the
/// field, or above it at large text sizes.
class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.label,
    required this.controller,
    required this.enabled,
    required this.missing,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final bool missing;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final n = normalizeAmount(controller.text);
    return AdaptiveRow(
      flex: const [2, 3],
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: Space.x3),
          child: Text(label, style: AppText.label),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              enabled: enabled,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                TextInputFormatter.withFunction(
                  (old, next) =>
                      RegExp(r'^\d{0,12}(\.\d{0,2})?$').hasMatch(next.text)
                      ? next
                      : old,
                ),
              ],
              onChanged: (_) => onChanged(),
              style: AppText.body.copyWith(fontFeatures: AppText.tabular),
              decoration: InputDecoration(
                isDense: true,
                prefixText: '${fmt.taka} ',
                hintText: '0',
                errorText: missing ? 'Enter an amount' : null,
              ),
            ),
            if (n != null && controller.text.length > 3)
              Padding(
                padding: const EdgeInsets.only(top: 4, left: Space.x1),
                child: Text(
                  fmt.money(n),
                  style: AppText.caption.copyWith(
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Couldn't load the Sales Officers",
              style: AppText.cardTitle,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Space.x1),
            Text(message, style: AppText.caption, textAlign: TextAlign.center),
            const SizedBox(height: Space.x3),
            OutlinedButton(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
