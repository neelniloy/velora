import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/format/money_math.dart' show normalizeAmount;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../data/ledger.dart';
import '../data/sale_products.dart';
import 'sale_product_picker.dart';

/// Record a primary sale or a collection (`*.create`,
/// docs/api/primary-sales-collections.md "App implementation"): the
/// distributor, whose target gets the credit, the date (today by default,
/// never later), then the products and quantities of a sale (the server
/// prices them at DP), or the amount of a collection and how it was paid.
/// Records are never edited, so it asks before saving. Pops with the
/// record.
class RecordEntryScreen extends ConsumerStatefulWidget {
  const RecordEntryScreen({super.key, required this.kind, this.distributorId});
  final LedgerKind kind;

  /// The distributor the list was showing, picked to start with.
  final String? distributorId;

  @override
  ConsumerState<RecordEntryScreen> createState() => _RecordEntryScreenState();
}

class _RecordEntryScreenState extends ConsumerState<RecordEntryScreen> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _note = TextEditingController();
  late final String _today = fmt.apiDate(DateTime.now());
  late String _date = _today;
  late String? _distributorId = widget.distributorId;
  String? _soId;
  String? _method;

  /// Primary sales: product id → quantity, in the order they were added.
  final Map<String, int> _qty = {};

  /// What the server said about a product, until its quantity changes.
  Map<String, String> _lineErrors = const {};

  /// Something chosen by hand (the automatic picks aren't worth a
  /// "discard?").
  bool _picked = false;
  bool _submitted = false;
  bool _saving = false;
  String? _problem;
  Map<String, String> _server = const {};

  bool get _collection => widget.kind == LedgerKind.collection;

  @override
  void dispose() {
    for (final c in [_amount, _reference, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _dirty =>
      _amount.text.isNotEmpty ||
      _reference.text.trim().isNotEmpty ||
      _note.text.trim().isNotEmpty ||
      _qty.isNotEmpty ||
      _picked;

  /// The picked products still sold. Only these are shown and sent.
  List<(SaleProduct, int)> _lines(List<SaleProduct> products) {
    final byId = {for (final p in products) p.id: p};
    return [
      for (final e in _qty.entries)
        if (byId[e.key] case final p?) (p, e.value),
    ];
  }

  void _setQty(String productId, int q) => setState(() {
    q <= 0 ? _qty.remove(productId) : _qty[productId] = q;
    _clear('items');
    if (_lineErrors.containsKey(productId)) {
      _lineErrors = {..._lineErrors}..remove(productId);
    }
  });

  Future<void> _pickProducts(List<SaleProduct> products) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SaleProductPicker(
            products: products,
            qty: _qty,
            onChanged: _setQty,
          ),
        ),
      );

  String? get _amountError {
    if (_amount.text.isEmpty) return 'Enter the amount.';
    final n = normalizeAmount(_amount.text);
    if (n == null) return 'Enter an amount like 250000 or 1250.50.';
    if (n == '0.00') return 'Enter an amount above 0.';
    return null;
  }

  /// SOs who served [d] on the chosen date, as far as the app knows.
  List<ServingSo> _serving(LedgerDistributor d) => [
    for (final s in d.salesOfficers)
      if (s.servedOn(_date)) s,
  ];

  /// Whose target gets the credit: the only one, or the one picked.
  ServingSo? _so(LedgerDistributor d) {
    final serving = _serving(d);
    if (serving.length == 1) return serving.single;
    return serving.where((s) => s.id == _soId).firstOrNull;
  }

  String? _soError(LedgerDistributor? d) {
    if (d == null) return null;
    final serving = _serving(d);
    return serving.length > 1 && _so(d) == null
        ? 'Pick whose target gets the credit.'
        : null;
  }

  String? _err(String field, String? local) =>
      _server[field] ?? (_submitted ? local : null);

  void _clear(String field) {
    if (_server.containsKey(field)) _server = {..._server}..remove(field);
  }

  Future<void> _pickDistributor(List<LedgerDistributor> all) async {
    final picked = await showModalBottomSheet<LedgerDistributor>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (_) => _DistributorSheet(all: all, selected: _distributorId),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _picked = true;
      if (picked.id != _distributorId) _soId = null;
      _distributorId = picked.id;
      _clear('distributorId');
      _clear('soId');
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime(2025),
      lastDate: DateTime.parse(_today),
      helpText: _collection ? 'Collection date' : 'Sale date',
    );
    if (picked == null || !mounted) return;
    final d =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-'
        '${picked.day.toString().padLeft(2, '0')}';
    setState(() {
      if (d != _date) _picked = true;
      _date = d;
      _clear('date');
      _clear('soId');
    });
  }

  Future<void> _save(
    LedgerDistributor? d,
    List<(SaleProduct, int)> lines,
  ) async {
    setState(() {
      _submitted = true;
      _problem = null;
      _server = const {};
      _lineErrors = const {};
    });
    final valid =
        d != null &&
        _soError(d) == null &&
        (_collection
            ? _amountError == null && _method != null
            : lines.isNotEmpty);
    if (!valid) {
      setState(() => _problem = 'Check the fields marked in red.');
      return;
    }
    final amount = _collection ? normalizeAmount(_amount.text)! : null;
    final so = _so(d);
    if (!await _confirm(d, so, amount, lines) || !mounted) return;

    setState(() => _saving = true);
    String? trimmed(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    try {
      final entry = await ref
          .read(ledgerRepositoryProvider)
          .record(
            widget.kind,
            NewLedgerEntry(
              distributorId: d.id,
              soId: so?.id,
              date: _date,
              amount: amount,
              items: {for (final (p, q) in lines) p.id: q},
              method: _collection ? _method : null,
              reference: trimmed(_reference),
              note: trimmed(_note),
            ),
          );
      if (mounted) Navigator.of(context).pop(entry);
    } on ApiException catch (e) {
      if (!mounted) return;
      // The figures on screen were old: show what the company holds now.
      if (e.code == 'STOCK_INSUFFICIENT') ref.invalidate(saleProductsProvider);
      setState(() {
        _lineErrors = {
          if (e.code == 'STOCK_INSUFFICIENT')
            for (final p in e.shortProducts)
              p.productId: p.available <= 0
                  ? 'The company has none in stock.'
                  : 'Only ${fmt.number(p.available)} in company stock.',
          if (e.code == 'PRODUCT_INACTIVE')
            for (final id in e.productIds) id: 'No longer sold. Take it off.',
        };
        _server = switch (e.code) {
          'DISTRIBUTOR_NOT_ASSIGNED' => {
            'soId':
                "${so?.name ?? 'They'} didn't serve ${d.name} on that date.",
          },
          _ => {
            for (final f in e.fieldErrors.entries)
              switch (f.key) {
                final k when k == widget.kind.dateField => 'date',
                final k when k.startsWith('items') => 'items',
                final k => k,
              }: f.value,
          },
        };
        _problem = switch (e.code) {
          'SO_REQUIRED' =>
            'Not saved. Several Sales Officers served ${d.name} on that date, '
                'and the app only knows who serves it now. Record it from the web, '
                'where you can pick one.',
          'NOT_FOUND' =>
            'Not saved. ${d.name} is no longer in your area. Pull to refresh '
                'the list.',
          'STOCK_INSUFFICIENT' =>
            "Not saved. The company doesn't hold enough of the products "
                'marked in red. Lower them, or ask for its stock to be '
                'updated.',
          'PRODUCT_INACTIVE' =>
            'Not saved. The products marked in red are no longer sold. Take '
                'them off.',
          _ when _server.isNotEmpty =>
            'Not saved. Check the fields marked in red.',
          _ => 'Not saved. ${friendlyError(e)}',
        };
      });
    } catch (e) {
      if (mounted) setState(() => _problem = 'Not saved. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirm(
    LedgerDistributor d,
    ServingSo? so,
    String? amount,
    List<(SaleProduct, int)> lines,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(
            amount == null
                ? 'Record this primary sale?'
                : 'Record ${fmt.money(amount)}?',
          ),
          content: Text(
            [
              if (amount == null)
                '${_units(lines)}, about ${fmt.money(saleEstimate(lines))} at '
                    "DP. The server's amount is final.",
              '${_collection ? 'Collection from' : 'Primary sale to'} '
                  '${d.name} on ${fmt.date(_date)}'
                  '${_collection ? ', ${paymentMethods[_method]}' : ''}.',
              so == null
                  ? 'It counts toward whoever served ${d.name} that day, if anyone.'
                  : 'It counts toward ${so.name}’s ${_collection ? 'collection' : 'primary'} target.',
              "It can't be edited later, only voided.",
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Check again'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Record'),
            ),
          ],
        ),
      ) ??
      false;

  /// `2 products, 620 units`.
  static String _units(List<(SaleProduct, int)> lines) =>
      '${lines.length} ${lines.length == 1 ? 'product' : 'products'}, '
      '${fmt.number(lines.fold<int>(0, (s, l) => s + l.$2))} units';

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Discard this ${widget.kind.noun}?'),
          content: const Text("What you've entered will be lost."),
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

  /// What was supplied: the lines, and what they come to at today's DP.
  Widget _productsCard(
    AsyncValue<List<SaleProduct>> products,
    List<(SaleProduct, int)> lines,
  ) => SoftCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Products', style: AppText.label),
        const SizedBox(height: Space.x2),
        ...switch (products) {
          AsyncValue(hasValue: true, :final value!) => [
            for (final (p, q) in lines) ...[
              SaleProductLine(
                product: p,
                qty: q,
                onChanged: (v) => _setQty(p.id, v),
                error: _lineErrors[p.id],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: Space.x3),
                child: Divider(height: 1, color: AppColors.border),
              ),
            ],
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _pickProducts(value),
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(AppIcons.plus, size: Sizes.icon),
              label: Text(lines.isEmpty ? 'Add products' : 'Add more'),
            ),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: Space.x4),
              Text('Estimated total', style: AppText.caption),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  fmt.money(saleEstimate(lines)),
                  style: AppText.figureM,
                ),
              ),
              Text(
                "At today's DP. The server's amount is final.",
                style: AppText.caption,
              ),
            ],
            if (_err(
                  'items',
                  lines.isEmpty ? 'Add at least one product.' : null,
                )
                case final e?) ...[
              const SizedBox(height: Space.x2),
              _FieldError(e),
            ],
          ],
          AsyncError(:final error) => [
            _Retry(
              message: friendlyError(error),
              onRetry: () => ref.invalidate(saleProductsProvider),
            ),
          ],
          _ => const [LinearProgressIndicator(color: AppColors.primary)],
        },
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final distsAsync = ref.watch(ledgerDistributorsProvider);
    final dists = [
      for (final d in distsAsync.value?.data ?? const <LedgerDistributor>[])
        if (d.isActive) d,
    ];
    final d =
        dists.where((x) => x.id == _distributorId).firstOrNull ??
        (dists.length == 1 ? dists.single : null);
    final serving = d == null ? const <ServingSo>[] : _serving(d);
    final amount = normalizeAmount(_amount.text);
    final productsAsync = _collection ? null : ref.watch(saleProductsProvider);
    final lines = _lines(productsAsync?.value ?? const []);

    return PopScope(
      canPop: !_dirty || _saving,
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
              SoftHeader(
                title: _collection
                    ? 'Record collection'
                    : 'Record primary sale',
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    Space.x6,
                  ),
                  children: [
                    Text(
                      _collection
                          ? 'Money a distributor paid the company.'
                          : 'Goods the company supplied to a distributor.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x3),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Distributor', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          switch (distsAsync) {
                            AsyncValue(hasValue: true) when dists.isEmpty =>
                              Text(
                                'No active distributors in your area.',
                                style: AppText.caption,
                              ),
                            AsyncValue(hasValue: true) => _Choice(
                              text: d == null
                                  ? 'Pick a distributor'
                                  : d.code.isEmpty
                                  ? d.name
                                  : '${d.name} · ${d.code}',
                              placeholder: d == null,
                              semanticLabel: d == null
                                  ? 'Distributor: pick one'
                                  : 'Distributor ${d.name}',
                              onTap: dists.length == 1
                                  ? null
                                  : () => _pickDistributor(dists),
                            ),
                            AsyncError(:final error) => _Retry(
                              message: friendlyError(error),
                              onRetry: () =>
                                  ref.invalidate(ledgerDistributorsProvider),
                            ),
                            _ => const LinearProgressIndicator(
                              color: AppColors.primary,
                            ),
                          },
                          if (d != null) ...[
                            const SizedBox(height: Space.x2),
                            Builder(
                              builder: (_) {
                                final b = balance(d.outstanding);
                                return Text(
                                  '${b.label} now ${b.amount}',
                                  style: AppText.caption.copyWith(
                                    fontFeatures: AppText.tabular,
                                  ),
                                );
                              },
                            ),
                          ],
                          if (_err(
                                'distributorId',
                                d == null ? 'Pick a distributor.' : null,
                              )
                              case final e?) ...[
                            const SizedBox(height: Space.x2),
                            _FieldError(e),
                          ],
                          const SizedBox(height: Space.x5),
                          Text(
                            _collection ? 'Collected on' : 'Supplied on',
                            style: AppText.label,
                          ),
                          const SizedBox(height: Space.x2),
                          _Choice(
                            icon: AppIcons.calendar,
                            text: _date == _today
                                ? 'Today, ${fmt.date(_date)}'
                                : fmt.date(_date),
                            semanticLabel: 'Date ${fmt.date(_date)}, change',
                            onTap: _pickDate,
                          ),
                          if (_server['date'] case final e?) ...[
                            const SizedBox(height: Space.x2),
                            _FieldError(e),
                          ],
                          if (d != null) ...[
                            const SizedBox(height: Space.x5),
                            Text('Credit to', style: AppText.label),
                            const SizedBox(height: Space.x2),
                            if (serving.isEmpty)
                              Text(
                                'Nobody the app knows served ${d.name} on '
                                'this date. It counts toward whoever did, if '
                                'anyone.',
                                style: AppText.caption,
                              )
                            else
                              Wrap(
                                spacing: Space.x2,
                                runSpacing: Space.x2,
                                children: [
                                  for (final s in serving)
                                    PillChip(
                                      label: s.name,
                                      selected: _so(d)?.id == s.id,
                                      onTap: serving.length == 1
                                          ? () {}
                                          : () => setState(() {
                                              _picked = true;
                                              _soId = s.id;
                                              _clear('soId');
                                            }),
                                    ),
                                ],
                              ),
                            if (_err('soId', _soError(d)) case final e?) ...[
                              const SizedBox(height: Space.x2),
                              _FieldError(e),
                            ] else if (serving.isNotEmpty) ...[
                              const SizedBox(height: Space.x2),
                              Text(
                                'Their ${_collection ? 'collection' : 'primary'} '
                                'target gets the credit.',
                                style: AppText.caption,
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    if (productsAsync != null)
                      _productsCard(productsAsync, lines)
                    else
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppTextField(
                              label: 'Amount',
                              hint: '0',
                              prefixText: '${fmt.taka} ',
                              controller: _amount,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]'),
                                ),
                                TextInputFormatter.withFunction(
                                  (old, next) =>
                                      RegExp(
                                        r'^\d{0,12}(\.\d{0,2})?$',
                                      ).hasMatch(next.text)
                                      ? next
                                      : old,
                                ),
                              ],
                              helper: amount != null && amount != '0.00'
                                  ? fmt.money(amount)
                                  : null,
                              errorText: _err('amount', _amountError),
                              textInputAction: TextInputAction.next,
                              onChanged: (_) =>
                                  setState(() => _clear('amount')),
                            ),
                            const SizedBox(height: Space.x5),
                            Text('Paid by', style: AppText.label),
                            const SizedBox(height: Space.x2),
                            Wrap(
                              spacing: Space.x2,
                              runSpacing: Space.x2,
                              children: [
                                for (final m in paymentMethods.entries)
                                  PillChip(
                                    label: m.value,
                                    selected: _method == m.key,
                                    onTap: () => setState(() {
                                      _picked = true;
                                      _method = m.key;
                                      _clear('method');
                                    }),
                                  ),
                              ],
                            ),
                            if (_err(
                                  'method',
                                  _method == null
                                      ? 'Pick how it was paid.'
                                      : null,
                                )
                                case final e?) ...[
                              const SizedBox(height: Space.x2),
                              _FieldError(e),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppTextField(
                            label: 'Reference (optional)',
                            hint: _collection
                                ? 'TRX-9921 or cheque number'
                                : 'Challan CH-5531',
                            controller: _reference,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(100),
                            ],
                            errorText: _err('reference', null),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) =>
                                setState(() => _clear('reference')),
                          ),
                          const SizedBox(height: Space.x4),
                          AppTextField(
                            label: 'Note (optional)',
                            controller: _note,
                            minLines: 2,
                            maxLines: 4,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(500),
                            ],
                            errorText: _err('note', null),
                            onChanged: (_) => setState(() => _clear('note')),
                          ),
                        ],
                      ),
                    ),
                    if (_problem != null) ...[
                      const SizedBox(height: Space.x4),
                      FormErrorBox(_problem!),
                    ],
                  ],
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: Space.x4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                  child: FilledButton(
                    onPressed:
                        _saving ||
                            (productsAsync != null && !productsAsync.hasValue)
                        ? null
                        : () => _save(d, lines),
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(_saving ? 'Saving…' : 'Record ${kind.noun}'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tappable field showing the current choice.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.text,
    required this.semanticLabel,
    this.onTap,
    this.icon,
    this.placeholder = false,
  });
  final String text;
  final String semanticLabel;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool placeholder;

  @override
  Widget build(BuildContext context) => SoftCard(
    color: AppColors.panel,
    padding: const EdgeInsets.all(Space.x4),
    onTap: onTap,
    semanticLabel: semanticLabel,
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: Sizes.iconSm, color: AppColors.textSecondary),
          const SizedBox(width: Space.x3),
        ],
        Expanded(
          child: Text(
            text,
            style: placeholder
                ? AppText.body.copyWith(color: AppColors.textTertiary)
                : AppText.body,
          ),
        ),
        if (onTap != null)
          const Icon(
            AppIcons.chevronRight,
            size: Sizes.iconSm,
            color: AppColors.textTertiary,
          ),
      ],
    ),
  );
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppText.caption.copyWith(color: AppColors.danger));
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(message, style: AppText.caption)),
      TextButton(onPressed: onRetry, child: const Text('Try again')),
    ],
  );
}

/// Active distributors in scope, searchable past 8.
class _DistributorSheet extends StatefulWidget {
  const _DistributorSheet({required this.all, required this.selected});
  final List<LedgerDistributor> all;
  final String? selected;

  @override
  State<_DistributorSheet> createState() => _DistributorSheetState();
}

class _DistributorSheetState extends State<_DistributorSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final shown = [
      for (final d in widget.all)
        if (q.isEmpty ||
            d.name.toLowerCase().contains(q) ||
            d.code.toLowerCase().contains(q))
          d,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                child: Text('Distributor', style: AppText.headline),
              ),
              if (widget.all.length > 8)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x3,
                    Space.x4,
                    0,
                  ),
                  child: SearchPill(
                    hint: 'Search name or code',
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
              const SizedBox(height: Space.x2),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: Text('Nothing matches.', style: AppText.caption),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final d in shown)
                      ListTile(
                        title: Text(d.name, style: AppText.body),
                        subtitle: Text(
                          [
                            if (d.code.isNotEmpty) d.code,
                            if (d.salesOfficers.isNotEmpty)
                              d.salesOfficers.map((s) => s.name).join(', '),
                          ].join(' · '),
                          style: AppText.caption,
                        ),
                        trailing: d.id == widget.selected
                            ? const Icon(
                                AppIcons.check,
                                color: AppColors.primary,
                              )
                            : null,
                        onTap: () => Navigator.pop(context, d),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
