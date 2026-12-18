import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/format/money_math.dart'
    show amountForField, normalizeAmount, normalizePct, toPaisa;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../../invoices/data/order_repository.dart' show categoriesProvider;
import '../../territory/ui/assign_so_screen.dart' show ChoiceField;
import '../data/product_admin.dart';

/// A percentage as the API takes it (`"15.00"`), 0 to 100 with up to 2
/// decimals; null when it isn't one. Empty is null too.
/// Create a product, or edit one ([id]) (`products.manage`,
/// docs/api/products.md): category, name, brand, SKU, unit, MRP and the
/// TP / DP overrides; Active when editing. The server works out the
/// prices. Online only; the offline catalog is refreshed after saving.
/// Pops with the saved product.
class ProductFormScreen extends ConsumerWidget {
  const ProductFormScreen({super.key, this.id});
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (id == null) return const _Form(initial: null);
    final p = ref.watch(adminProductProvider(id!));
    return switch (p) {
      AsyncData(:final value) => _Form(initial: value),
      AsyncError(:final error) => _Shell(
        title: 'Product',
        child: Center(
          child: RetryMessage(
            message: friendlyError(error),
            onRetry: () => ref.invalidate(adminProductProvider(id!)),
          ),
        ),
      ),
      _ => const _Shell(title: 'Product', child: LoadingBlock()),
    };
  }
}

class _Shell extends StatelessWidget {
  const _Shell({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bg,
    body: WarmBackground(
      child: Column(
        children: [
          SoftHeader(title: title),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.initial});
  final AdminProduct? initial;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final AdminProduct? _p = widget.initial;
  late final _name = TextEditingController(text: _p?.name);
  late final _brand = TextEditingController(text: _p?.brand);
  late final _sku = TextEditingController(text: _p?.sku);
  late final _unit = TextEditingController(text: _p?.unit);
  late final _mrp = TextEditingController(
    text: _p == null ? null : amountForField(_p.mrp),
  );
  late final _tp = TextEditingController(
    text: _p?.tpPctOverride == null ? null : amountForField(_p!.tpPctOverride!),
  );
  late final _dp = TextEditingController(
    text: _p?.dpPctOverride == null ? null : amountForField(_p!.dpPctOverride!),
  );
  late String? _categoryId = _p?.categoryId;
  late String? _categoryName = _p?.categoryName;
  late bool _active = _p?.isActive ?? true;

  bool _submitted = false;
  bool _saving = false;
  String? _problem;
  Map<String, String> _server = const {};

  bool get _editing => _p != null;

  @override
  void dispose() {
    for (final c in [_name, _brand, _sku, _unit, _mrp, _tp, _dp]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  /// What the API gets: every field (create) or only those that changed.
  Map<String, Object?> get _body {
    final all = <String, Object?>{
      'categoryId': _categoryId,
      'name': _text(_name),
      'brand': _text(_brand),
      'sku': _text(_sku),
      'unit': _text(_unit),
      'mrp': normalizeAmount(_mrp.text),
      'tpPctOverride': normalizePct(_tp.text),
      'dpPctOverride': normalizePct(_dp.text),
      if (_editing) 'isActive': _active,
    };
    final p = _p;
    if (p == null) return all;
    final before = <String, Object?>{
      'categoryId': p.categoryId,
      'name': p.name,
      'brand': p.brand,
      'sku': p.sku,
      'unit': p.unit,
      'mrp': normalizeAmount(p.mrp),
      'tpPctOverride': p.tpPctOverride == null
          ? null
          : normalizePct(p.tpPctOverride!),
      'dpPctOverride': p.dpPctOverride == null
          ? null
          : normalizePct(p.dpPctOverride!),
      'isActive': p.isActive,
    };
    return {
      for (final e in all.entries)
        if (e.value != before[e.key]) e.key: e.value,
    };
  }

  bool get _dirty => _body.isNotEmpty && (_editing || _anyTyped);
  bool get _anyTyped =>
      _categoryId != null ||
      [
        _name,
        _brand,
        _sku,
        _unit,
        _mrp,
        _tp,
        _dp,
      ].any((c) => c.text.isNotEmpty);

  String? get _mrpError {
    if (_mrp.text.isEmpty) return 'Enter the MRP.';
    final n = normalizeAmount(_mrp.text);
    if (n == null) return 'Enter an amount like 120 or 120.50.';
    if (n == '0.00') return 'Enter an MRP above 0.';
    return null;
  }

  String? _pctError(TextEditingController c) =>
      c.text.isEmpty || normalizePct(c.text) != null
      ? null
      : 'Enter 0 to 100, up to 2 decimals.';

  Map<String, String?> get _local => {
    'categoryId': _categoryId == null ? 'Pick a category.' : null,
    'name': _text(_name) == null ? 'Enter the name.' : null,
    'unit': _text(_unit) == null ? 'Enter the unit, like pcs or box.' : null,
    'mrp': _mrpError,
    'tpPctOverride': _pctError(_tp),
    'dpPctOverride': _pctError(_dp) ?? _dpBelowTp,
  };

  /// DP is never above TP (BR-3.9): the effective DP % (this product's, or
  /// the global one) must be at least the effective TP %. Checked, as on
  /// the server, only when an override changes.
  String? get _dpBelowTp {
    final pricing = ref.read(pricingSettingsProvider).value;
    final body = _body;
    if (pricing == null ||
        !(body.containsKey('tpPctOverride') ||
            body.containsKey('dpPctOverride'))) {
      return null;
    }
    final tp = _tp.text.isEmpty ? pricing.tpPct : normalizePct(_tp.text);
    final dp = _dp.text.isEmpty ? pricing.dpPct : normalizePct(_dp.text);
    if (tp == null || dp == null || toPaisa(dp) >= toPaisa(tp)) return null;
    return 'DP % must be at least the TP % (${amountForField(tp)} %), '
        'so DP is never above TP.';
  }

  String? _err(String f) => _server[f] ?? (_submitted ? _local[f] : null);

  void _clear(String f) {
    if (_server.containsKey(f)) _server = {..._server}..remove(f);
  }

  Future<void> _pickCategory(List<CategoryRow> all) async {
    final picked = await showModalBottomSheet<CategoryRow>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(c).height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                child: Text('Category', style: AppText.headline),
              ),
              const SizedBox(height: Space.x2),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final cat in all)
                      ListTile(
                        title: Text(cat.name, style: AppText.body),
                        trailing: cat.id == _categoryId
                            ? const Icon(
                                AppIcons.check,
                                color: AppColors.primary,
                              )
                            : null,
                        onTap: () => Navigator.pop(c, cat),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _categoryId = picked.id;
      _categoryName = picked.name;
      _clear('categoryId');
      _clear('name');
    });
  }

  /// Price or status changes reach new invoices at once: ask first.
  Future<bool> _confirm(Map<String, Object?> body) async {
    final p = _p;
    if (p == null) return true;
    final priced = [
      'mrp',
      'tpPctOverride',
      'dpPctOverride',
    ].any(body.containsKey);
    final status = body.containsKey('isActive');
    if (!priced && !status) return true;
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Save ${_text(_name) ?? p.name}?'),
            content: Text(
              [
                if (priced)
                  'New invoices use the new price at once. Invoices already '
                      'made keep theirs.',
                if (status && !_active)
                  'Inactive: SOs can no longer pick it for new invoices.',
                if (status && _active) 'Active: SOs can pick it again.',
              ].join('\n\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Check again'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Save'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _problem = null;
      _server = const {};
    });
    if (_local.values.any((e) => e != null)) {
      setState(() => _problem = 'Check the fields marked in red.');
      return;
    }
    final body = _body;
    if (body.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    if (!await _confirm(body) || !mounted) return;
    setState(() => _saving = true);
    final repo = ref.read(productAdminRepositoryProvider);
    try {
      final saved = _p == null
          ? await repo.create(body)
          : await repo.update(_p.id, body);
      // The catalog on the phone (price list, order screen) catches up.
      await ref.read(syncEngineProvider).refreshReference();
      if (_p != null) ref.invalidate(adminProductProvider(_p.id));
      ref.invalidate(inactiveProductsProvider);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      final conflict = e.code == 'CONFLICT';
      setState(() {
        _server = {
          for (final f in e.fieldErrors.entries)
            f.key: switch (f.key) {
              'name' when conflict =>
                'Another product in this category has this name.',
              'sku' when conflict => 'Another product has this SKU.',
              'categoryId' when conflict => 'This category is inactive.',
              'isActive' when conflict =>
                'Its category is inactive, so it can’t be active.',
              _ => f.value,
            },
        };
        _problem = _server.isNotEmpty
            ? 'Not saved. Check the fields marked in red.'
            : 'Not saved. ${friendlyError(e)}';
      });
    } catch (e) {
      if (mounted) setState(() => _problem = 'Not saved. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            _editing ? 'Discard your changes?' : 'Discard this product?',
          ),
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

  static final _moneyInput = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
    TextInputFormatter.withFunction(
      (old, next) =>
          RegExp(r'^\d{0,10}(\.\d{0,2})?$').hasMatch(next.text) ? next : old,
    ),
  ];
  static final _pctInput = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
    TextInputFormatter.withFunction(
      (old, next) =>
          RegExp(r'^\d{0,3}(\.\d{0,2})?$').hasMatch(next.text) ? next : old,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final pricing = ref.watch(pricingSettingsProvider).value;
    final p = _p;
    final mrp = normalizeAmount(_mrp.text);

    Widget field(
      String key,
      String label,
      TextEditingController c, {
      String? hint,
      String? helper,
      int max = 100,
      List<TextInputFormatter>? formatters,
      TextInputType? keyboard,
      String? prefix,
      String? suffix,
    }) => AppTextField(
      label: label,
      controller: c,
      hint: hint,
      helper: helper,
      prefixText: prefix,
      suffixText: suffix,
      keyboardType: keyboard,
      inputFormatters: formatters ?? [LengthLimitingTextInputFormatter(max)],
      textInputAction: TextInputAction.next,
      errorText: _err(key),
      onChanged: (_) => setState(() => _clear(key)),
    );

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
              SoftHeader(title: _editing ? 'Edit product' : 'New product'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    Space.x6,
                  ),
                  children: [
                    if (p != null) ...[
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('PRICES NOW', style: AppText.overline),
                            const SizedBox(height: Space.x2),
                            for (final line in [
                              'TP ${fmt.money(p.tp)} · ${p.tpPct} % below MRP',
                              'DP ${fmt.money(p.dp)} · ${p.dpPct} % below MRP',
                              'Invoices use ${fmt.money(p.invoicePrice)}',
                            ])
                              Text(
                                line,
                                style: AppText.caption.copyWith(
                                  fontFeatures: AppText.tabular,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.x4),
                    ],
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Category', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          ChoiceField(
                            text: _categoryName ?? 'Pick a category',
                            placeholder: _categoryName == null,
                            semanticLabel: _categoryName == null
                                ? 'Category: pick one'
                                : 'Category $_categoryName, change',
                            onTap: _saving || categories.isEmpty
                                ? null
                                : () => _pickCategory(categories),
                          ),
                          if (_err('categoryId') case final e?) ...[
                            const SizedBox(height: Space.x2),
                            Text(
                              e,
                              style: AppText.caption.copyWith(
                                color: AppColors.danger,
                              ),
                            ),
                          ],
                          const SizedBox(height: Space.x4),
                          field('name', 'Name', _name, max: 150),
                          const SizedBox(height: Space.x4),
                          field('brand', 'Brand (optional)', _brand),
                          const SizedBox(height: Space.x4),
                          field('sku', 'SKU (optional)', _sku, max: 50),
                          const SizedBox(height: Space.x4),
                          field(
                            'unit',
                            'Unit',
                            _unit,
                            hint: 'pcs, box, pack',
                            max: 20,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          field(
                            'mrp',
                            'MRP',
                            _mrp,
                            prefix: '${fmt.taka} ',
                            keyboard: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            formatters: _moneyInput,
                            helper: mrp != null && mrp != '0.00'
                                ? fmt.money(mrp)
                                : null,
                          ),
                          const SizedBox(height: Space.x4),
                          field(
                            'tpPctOverride',
                            'TP % below MRP (optional)',
                            _tp,
                            suffix: '%',
                            keyboard: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            formatters: _pctInput,
                            helper: pricing == null
                                ? 'Blank uses the global percentage.'
                                : 'Blank uses the global ${pricing.tpPct} %.',
                          ),
                          const SizedBox(height: Space.x4),
                          field(
                            'dpPctOverride',
                            'DP % below MRP (optional)',
                            _dp,
                            suffix: '%',
                            keyboard: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            formatters: _pctInput,
                            helper: pricing == null
                                ? 'Blank uses the global percentage.'
                                : 'Blank uses the global ${pricing.dpPct} %.',
                          ),
                        ],
                      ),
                    ),
                    if (_editing) ...[
                      const SizedBox(height: Space.x4),
                      SoftCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.x2,
                          vertical: Space.x1,
                        ),
                        child: SwitchListTile(
                          value: _active,
                          activeTrackColor: AppColors.primary,
                          onChanged: _saving
                              ? null
                              : (v) => setState(() {
                                  _active = v;
                                  _clear('isActive');
                                }),
                          title: Text('Active', style: AppText.body),
                          subtitle: Text(
                            _err('isActive') ??
                                (_active
                                    ? 'SOs can pick it for new invoices.'
                                    : 'Hidden from new invoices and the '
                                          'price list.'),
                            style: AppText.caption.copyWith(
                              color: _err('isActive') != null
                                  ? AppColors.danger
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ],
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
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(
                      _saving
                          ? 'Saving…'
                          : _editing
                          ? 'Save product'
                          : 'Add product',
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
}

/// Inactive products (`products.manage`): the offline catalog drops them,
/// so they're read from the server. A product opens its form, where it can
/// be made active again.
class InactiveProductsScreen extends ConsumerWidget {
  const InactiveProductsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(inactiveProductsProvider);
    return _Shell(
      title: 'Inactive products',
      child: switch (list) {
        AsyncData(:final value) when value.isEmpty => const Center(
          child: RetryMessage(message: 'No inactive products.'),
        ),
        AsyncData(:final value) => RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () => ref
              .refresh(inactiveProductsProvider.future)
              .then((_) {}, onError: (_) {}),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              Space.x4,
              Space.x2,
              Space.x4,
              MediaQuery.paddingOf(context).bottom + Space.x8,
            ),
            children: [
              for (final p in value) ...[
                SoftCard(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ProductFormScreen(id: p.id),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name, style: AppText.bodyStrong),
                            Text(
                              [
                                p.categoryName,
                                p.unit,
                                ?p.sku,
                              ].where((s) => s.isNotEmpty).join(' · '),
                              style: AppText.caption,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'MRP ${fmt.money(p.mrp)}',
                        style: AppText.caption.copyWith(
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.x2),
              ],
            ],
          ),
        ),
        AsyncError(:final error) => Center(
          child: RetryMessage(
            message: friendlyError(error),
            onRetry: () => ref.invalidate(inactiveProductsProvider),
          ),
        ),
        _ => const LoadingBlock(),
      },
    );
  }
}
