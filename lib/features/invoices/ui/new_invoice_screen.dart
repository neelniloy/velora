import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/format/money_math.dart';
import '../../../core/network/api_exception.dart' show ShortProduct;
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/qty_control.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/order_repository.dart';
import '../data/stock.dart';
import 'outlet_picker_screen.dart';
import 'review_order_sheet.dart';
import 'short_products.dart';
import '../../../core/widgets/clock_warning.dart';

/// New Invoice (outlets-invoices.md "App implementation"): pick the
/// distributor (when there are several) and outlet, then quantities from the
/// offline catalog, up to what the distributor holds (stock.md). Works with
/// no network; totals are estimates until the server prices the invoice.
class NewInvoiceScreen extends ConsumerStatefulWidget {
  const NewInvoiceScreen({super.key, this.initialOutlet, this.editId});

  /// Start with this outlet (and its distributor) chosen.
  final OutletRow? initialOutlet;

  /// Edit this failed invoice (the server turned it down) and send it
  /// again: same outlet, lines and note to start with.
  final String? editId;

  @override
  ConsumerState<NewInvoiceScreen> createState() => _NewInvoiceScreenState();
}

class _NewInvoiceScreenState extends ConsumerState<NewInvoiceScreen> {
  String? _distributorId;
  OutletRow? _outlet;
  final Map<String, int> _qty = {};
  String? _categoryId; // null = all
  String _search = '';
  bool _loadingCatalog = false;
  bool _loadingStock = false;

  /// Review was tapped: the stock is being read again.
  bool _checking = false;

  // Editing a failed invoice.
  bool get _editing => widget.editId != null;
  LocalInvoiceRow? _original;
  List<Map<String, dynamic>> _originalLines = const [];
  Map<String, int> _originalQty = const {};

  /// Editing: still loading, or the invoice is no longer failed here.
  late bool _editLoading = _editing;
  bool _editGone = false;

  @override
  void initState() {
    super.initState();
    if (_editing) {
      _loadForEdit();
      return;
    }
    final session = ref.read(sessionProvider);
    if (session is SignedIn && session.me.distributors.isNotEmpty) {
      _distributorId = session.me.distributors.first.id;
      final o = widget.initialOutlet;
      if (o != null &&
          session.me.distributors.any((d) => d.id == o.distributorId)) {
        _distributorId = o.distributorId;
        _outlet = o;
      }
    }
    _ensureCatalog();
    _loadStock();
  }

  bool get _seesStock {
    final s = ref.read(sessionProvider);
    return s is SignedIn && s.me.can('stock.view');
  }

  /// Reads the distributor's stock again; offline, the saved figures stay.
  Future<void> _loadStock() async {
    final id = _distributorId;
    if (id == null || !_seesStock) return;
    _loadingStock = true;
    await ref.read(syncEngineProvider).refreshStock(id);
    if (mounted && id == _distributorId) setState(() => _loadingStock = false);
  }

  Future<void> _refresh() async {
    final engine = ref.read(syncEngineProvider);
    await Future.wait([
      engine.reference.syncAll().catchError((_) {}),
      _loadStock(),
    ]);
  }

  /// Checks the order against the stock as it is now (it may have changed
  /// since the quantities were picked). True when it can go on.
  Future<bool> _stockAllows(List<OrderLine> lines) async {
    final id = _distributorId;
    if (id == null || !_seesStock) return true;
    setState(() => _checking = true);
    // Not worth waiting for on a bad connection: the server checks too.
    await ref
        .read(syncEngineProvider)
        .refreshStock(id)
        .timeout(const Duration(seconds: 4), onTimeout: () => false);
    final stock = await AvailableStock.read(
      ref.read(databaseProvider),
      id,
      editing: widget.editId,
    );
    if (!mounted) return false;
    setState(() => _checking = false);
    final short = [
      for (final l in lines)
        if (stock?.of(l.product.id) case final a? when a < l.qty)
          ShortProduct(
            productId: l.product.id,
            productName: l.product.name,
            available: a,
            requested: l.qty,
          ),
    ];
    if (short.isEmpty) return true;
    final lower = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Not enough stock'),
        content: ShortProductsList(short),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Lower to available'),
          ),
        ],
      ),
    );
    if (lower == true && mounted) {
      setState(() {
        for (final p in short) {
          p.available <= 0
              ? _qty.remove(p.productId)
              : _qty[p.productId] = p.available;
        }
      });
    }
    return false;
  }

  Future<void> _loadForEdit() async {
    final found = await ref
        .read(orderRepositoryProvider)
        .failedInvoice(widget.editId!);
    final inv = found?.$1;
    if (inv == null) {
      if (mounted) {
        setState(() {
          _editLoading = false;
          _editGone = true;
        });
      }
      return;
    }
    final outlet =
        found!.$2 ??
        OutletRow(
          id: inv.outletId,
          distributorId: inv.distributorId,
          name: inv.outletName,
          ownerName: null,
          phone: null,
          address: null,
          areaName: null,
          lat: null,
          lng: null,
          pendingSync: false,
        );
    final lines = (jsonDecode(inv.linesJson) as List)
        .cast<Map<String, dynamic>>();
    if (!mounted) return;
    setState(() {
      _original = inv;
      _originalLines = lines;
      _distributorId = inv.distributorId;
      _outlet = outlet;
      _originalQty = {
        for (final l in lines)
          l['productId'] as String: (l['qty'] as num).toInt(),
      };
      _qty.addAll(_originalQty);
      _editLoading = false;
    });
    _loadStock();
    // A product the server called inactive leaves the catalog on the next
    // refresh, and with it this order. Refresh now rather than wait.
    setState(() => _loadingCatalog = true);
    await ref.read(syncEngineProvider).refreshReference();
    if (mounted) setState(() => _loadingCatalog = false);
  }

  /// First use with an empty catalog: try to download it now.
  Future<void> _ensureCatalog() async {
    final engine = ref.read(syncEngineProvider);
    if (await engine.reference.hasCatalog) return;
    if (!mounted) return;
    setState(() => _loadingCatalog = true);
    await engine.refreshReference();
    if (mounted) setState(() => _loadingCatalog = false);
  }

  bool get _dirty {
    if (_editing) {
      return _qty.length != _originalQty.length ||
          _qty.entries.any((e) => _originalQty[e.key] != e.value);
    }
    return _qty.isNotEmpty ||
        (_outlet != null && _outlet != widget.initialOutlet);
  }

  void _setQty(ProductRow p, int q) {
    setState(() {
      if (q <= 0) {
        _qty.remove(p.id);
      } else {
        _qty[p.id] = q.clamp(1, _maxQty);
      }
    });
  }

  Future<void> _pickOutlet() async {
    final id = _distributorId;
    if (id == null) return;
    final picked = await Navigator.of(context).push<OutletRow>(
      MaterialPageRoute(builder: (_) => OutletPickerScreen(distributorId: id)),
    );
    if (picked != null) setState(() => _outlet = picked);
  }

  Future<bool> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_editing ? 'Discard your changes?' : 'Discard this order?'),
        content: Text(
          _editing
              ? 'The invoice stays as it was, and still needs fixing.'
              : 'The outlet and quantities you entered will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _reviewEdit(List<OrderLine> lines) async {
    final inv = _original;
    final outlet = _outlet;
    if (inv == null || outlet == null) return;
    if (!await _stockAllows(lines) || !mounted) return;
    var stale = false;
    final saved = await showReviewOrderSheet(
      context,
      distributorName: inv.distributorName,
      outlet: outlet,
      lines: lines,
      initialNote: inv.note,
      saveLabel: 'Save and send',
      onSave: (note) async {
        stale = !await ref
            .read(orderRepositoryProvider)
            .resendEdited(id: inv.id, lines: lines, note: note);
      },
    );
    if (saved != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    // Saved, or nothing left to fix: either way this screen is done.
    _originalQty = Map.of(_qty);
    Navigator.of(context).pop(!stale);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            stale
                ? 'This invoice was already sent or deleted.'
                : 'Invoice updated. It will sync automatically.',
          ),
        ),
      );
  }

  Future<void> _review(List<OrderLine> lines) async {
    if (_editing) return _reviewEdit(lines);
    final session = ref.read(sessionProvider);
    if (session is! SignedIn) return;
    final outlet = _outlet;
    if (outlet == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Choose the outlet first.')),
        );
      await _pickOutlet();
      return;
    }
    if (!await _stockAllows(lines) || !mounted) return;
    final dist = session.me.distributors.firstWhere(
      (d) => d.id == _distributorId,
    );
    String? savedId;
    final saved = await showReviewOrderSheet(
      context,
      distributorName: dist.name,
      outlet: outlet,
      lines: lines,
      onSave: (note) async => savedId = await ref
          .read(orderRepositoryProvider)
          .saveInvoice(
            userId: session.me.id,
            distributorId: dist.id,
            distributorName: dist.name,
            outlet: outlet,
            lines: lines,
            note: note,
          ),
    );
    if (saved == true && mounted) {
      final messenger = ScaffoldMessenger.of(context);
      // Design guide §13.5: after saving, the invoice's detail.
      if (savedId != null) {
        context.pushReplacement(Routes.invoice(savedId!));
      } else {
        Navigator.of(context).pop(true);
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Invoice saved. It will sync automatically.'),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final products = ref.watch(productsProvider).value ?? const [];
    final categories = ref.watch(categoriesProvider).value ?? const [];

    final lines = [
      for (final p in products)
        if (_qty[p.id] != null) OrderLine(p, _qty[p.id]!),
    ];
    // Editing: products in the order that the catalog no longer has.
    final known = {for (final p in products) p.id};
    final dropped = _editing && products.isNotEmpty && !_loadingCatalog
        ? [
            for (final l in _originalLines)
              if (!known.contains(l['productId'])) l['name'] as String,
          ]
        : const <String>[];
    final q = _search.trim().toLowerCase();
    final visible = products.where((p) {
      if (_categoryId != null && p.categoryId != _categoryId) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          (p.brand?.toLowerCase().contains(q) ?? false) ||
          (p.sku?.toLowerCase().contains(q) ?? false);
    }).toList();
    final counts = <String, int>{};
    for (final p in products) {
      counts[p.categoryId] = (counts[p.categoryId] ?? 0) + 1;
    }

    final distId = _distributorId;
    final stockNow = distId == null || !me.can('stock.view')
        ? null
        : ref.watch(
            availableStockProvider((
              distributorId: distId,
              editing: widget.editId,
            )),
          );
    final stock = stockNow?.value;
    final stockUnknown =
        stockNow != null &&
        stockNow.hasValue &&
        stock == null &&
        !_loadingStock;

    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return PopScope(
      canPop: !_dirty,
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
              SoftHeader(title: _editing ? 'Edit Invoice' : 'New Invoice'),
              Expanded(
                child: _editLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      )
                    : _editGone
                    ? const _Empty(
                        icon: AppIcons.invoices,
                        title: 'Nothing to fix',
                        body:
                            'This invoice was already sent or deleted. Check Sync status.',
                      )
                    : !_editing && me.distributors.isEmpty
                    ? const _Empty(
                        icon: AppIcons.distributors,
                        title: 'No distributor assigned',
                        body:
                            'Ask your manager to assign you a distributor before taking orders.',
                      )
                    : RefreshIndicator(
                        color: AppColors.primary,
                        onRefresh: _refresh,
                        child: CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(
                                Space.x4,
                                Space.x2,
                                Space.x4,
                                0,
                              ),
                              sliver: SliverList.list(
                                children: [
                                  const ClockWarning(
                                    padding: EdgeInsets.only(bottom: Space.x4),
                                  ),
                                  if (_original?.errorMessage
                                      case final why?) ...[
                                    _Notice(text: why, danger: true),
                                    const SizedBox(height: Space.x3),
                                  ],
                                  if (dropped.isNotEmpty) ...[
                                    _Notice(
                                      text:
                                          'No longer sold, so taken off this order: ${dropped.join(', ')}.',
                                    ),
                                    const SizedBox(height: Space.x3),
                                  ],
                                  if (!_editing &&
                                      me.distributors.length > 1) ...[
                                    Text('Distributor', style: AppText.label),
                                    const SizedBox(height: Space.x2),
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          for (final d in me.distributors)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                right: Space.x2,
                                              ),
                                              child: PillChip(
                                                label: d.name,
                                                selected:
                                                    d.id == _distributorId,
                                                onTap: () {
                                                  if (d.id == _distributorId) {
                                                    return;
                                                  }
                                                  // An outlet belongs to one
                                                  // distributor: choose again.
                                                  setState(() {
                                                    _distributorId = d.id;
                                                    _outlet = null;
                                                  });
                                                  _loadStock();
                                                },
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: Space.x4),
                                  ],
                                  _OutletCard(
                                    outlet: _outlet,
                                    // The outlet can't change on an edit.
                                    onTap: _editing ? null : _pickOutlet,
                                  ),
                                  const SectionHeader(title: 'Products'),
                                  if (stockUnknown) ...[
                                    const _Notice(
                                      text:
                                          "This distributor's stock isn't on "
                                          'this phone yet. You can still take '
                                          'the order: the server checks the '
                                          'quantities when it syncs.',
                                    ),
                                    const SizedBox(height: Space.x3),
                                  ] else if (stock != null) ...[
                                    Text(
                                      'Stock checked '
                                      '${fmt.relative(stock.readAt)}. Your '
                                      'unsent orders are already taken off.',
                                      style: AppText.caption,
                                    ),
                                    const SizedBox(height: Space.x3),
                                  ],
                                  SearchPill(
                                    hint: 'Search products',
                                    onChanged: (v) =>
                                        setState(() => _search = v),
                                  ),
                                  const SizedBox(height: Space.x3),
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    clipBehavior: Clip.none,
                                    child: Row(
                                      children: [
                                        PillChip(
                                          label: 'All',
                                          count: products.length,
                                          selected: _categoryId == null,
                                          onTap: () => setState(
                                            () => _categoryId = null,
                                          ),
                                        ),
                                        for (final c in categories)
                                          if ((counts[c.id] ?? 0) > 0)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: Space.x2,
                                              ),
                                              child: PillChip(
                                                label: c.name,
                                                count: counts[c.id],
                                                selected: _categoryId == c.id,
                                                onTap: () => setState(
                                                  () => _categoryId = c.id,
                                                ),
                                              ),
                                            ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: Space.x4),
                                ],
                              ),
                            ),
                            if (products.isEmpty)
                              SliverToBoxAdapter(
                                child: _loadingCatalog
                                    ? const Padding(
                                        padding: EdgeInsets.all(Space.x12),
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      )
                                    : const _Empty(
                                        icon: AppIcons.offline,
                                        title: 'Product list not downloaded',
                                        body:
                                            'Connect to the internet once to download the product list. After that, orders work offline.',
                                      ),
                              )
                            else if (visible.isEmpty)
                              const SliverToBoxAdapter(
                                child: _Empty(
                                  icon: AppIcons.search,
                                  title: 'No products match',
                                  body: 'Try another name, or choose All.',
                                ),
                              )
                            else
                              SliverPadding(
                                padding: EdgeInsets.fromLTRB(
                                  Space.x4,
                                  0,
                                  Space.x4,
                                  bottomInset +
                                      (lines.isEmpty ? Space.x6 : 120),
                                ),
                                sliver: SliverList.separated(
                                  itemCount: visible.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: Space.x3),
                                  itemBuilder: (_, i) {
                                    final p = visible[i];
                                    return _ProductRow(
                                      product: p,
                                      qty: _qty[p.id] ?? 0,
                                      available: stock?.of(p.id),
                                      onChanged: (v) => _setQty(p, v),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: lines.isEmpty
            ? null
            : _SummaryBar(
                lines: lines,
                busy: _checking,
                onReview: () => _review(lines),
              ),
      ),
    );
  }
}

// ----------------------------------------------------------------- pieces

/// A tinted line above the order when editing: why it was turned down, and
/// what was taken off.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.danger = false});
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? AppColors.danger : AppColors.fg;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Space.x3),
      decoration: BoxDecoration(
        color: danger ? AppColors.dangerTint : AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.tile),
        border: danger ? null : Border.all(color: AppColors.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            danger ? AppIcons.syncFailed : AppIcons.warning,
            size: Sizes.icon,
            color: fg,
          ),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Text(text, style: AppText.caption.copyWith(color: fg)),
          ),
        ],
      ),
    );
  }
}

class _OutletCard extends StatelessWidget {
  const _OutletCard({required this.outlet, required this.onTap});
  final OutletRow? outlet;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final o = outlet;
    final sub = o == null
        ? 'Search, or add a new one'
        : [
            o.areaName,
            o.ownerName,
            o.address,
          ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return SoftCard(
      onTap: onTap,
      semanticLabel: o == null
          ? 'Choose outlet'
          : onTap == null
          ? 'Outlet ${o.name}'
          : 'Outlet ${o.name}. Change',
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        children: [
          if (!isLargeText(context)) ...[
            IconCircle(
              icon: AppIcons.outlets,
              color: o == null ? AppColors.fg : AppColors.primary,
              background: o == null
                  ? AppColors.surface
                  : AppColors.primarySubtle,
            ),
            const SizedBox(width: Space.x3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  o?.name ?? 'Choose outlet',
                  maxLines: isLargeText(context) ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.cardTitle.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: isLargeText(context) ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption,
                  ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: Space.x2),
            // At large text the chevron alone says "tap to change"; the
            // outlet name needs the width (the label is still read out).
            if (!isLargeText(context))
              Text(
                o == null ? '' : 'Change',
                style: AppText.label.copyWith(color: AppColors.primary),
              ),
            const Icon(
              AppIcons.chevronRight,
              size: Sizes.icon,
              color: AppColors.mutedFg,
            ),
          ],
        ],
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.qty,
    required this.onChanged,
    this.available,
  });

  final ProductRow product;
  final int qty;

  /// The most that can be ordered; null when the stock isn't known.
  final int? available;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final selected = qty > 0;
    final a = available;
    final tooMany = a != null && qty > a;
    final stacked = selected && isLargeText(context);
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.cardLg),
        border: Border.all(
          color: tooMany
              ? AppColors.danger
              : selected
              ? AppColors.primary
              : AppColors.hairline,
          width: selected ? 1.5 : 1,
        ),
        boxShadow: Shadows.card,
      ),
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x3,
        Space.x2,
        Space.x3,
      ),
      child: Flex(
        // Large text with the stepper showing: stepper under the name.
        direction: stacked ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: stacked
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.center,
        children: [
          _Grow(
            grow: !stacked,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: isLargeText(context) ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong.copyWith(
                    fontSize: 14,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: fmt.money(p.invoicePrice),
                        style: AppText.label.copyWith(
                          color: AppColors.fg,
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                      TextSpan(text: ' / ${p.unit}', style: AppText.caption),
                      if (selected)
                        TextSpan(
                          text:
                              '  ·  ${fmt.money(fromPaisa(toPaisa(p.invoicePrice) * qty))}',
                          style: AppText.caption.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w500,
                            fontFeatures: AppText.tabular,
                          ),
                        ),
                    ],
                  ),
                ),
                if (a != null)
                  Text(
                    a == 0 ? 'None available' : 'Available: ${fmt.number(a)}',
                    style: AppText.caption.copyWith(
                      fontFeatures: AppText.tabular,
                      color: tooMany ? AppColors.danger : null,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Space.x2, height: Space.x2),
          Semantics(
            container: true,
            child: QtyControl(
              name: p.name,
              qty: qty,
              onChanged: onChanged,
              max: a == null || a > _maxQty ? _maxQty : a,
              maxText: a == null || a > _maxQty
                  ? null
                  : a == 0
                  ? 'None available.'
                  : 'Only ${fmt.number(a)} available.',
            ),
          ),
        ],
      ),
    );
  }
}

/// The most of one product an order takes.
const _maxQty = 100000;

class _SummaryBar extends StatelessWidget {
  const _SummaryBar({
    required this.lines,
    required this.onReview,
    this.busy = false,
  });
  final List<OrderLine> lines;
  final bool busy;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final total = fromPaisa(lines.fold(0, (s, l) => s + l.estimatePaisa));
    final units = lines.fold(0, (s, l) => s + l.qty);
    final products =
        '${lines.length} ${lines.length == 1 ? 'product' : 'products'}';
    final unitsText = '${fmt.number(units)} ${units == 1 ? 'unit' : 'units'}';
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: Sizes.navGap),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.x4),
        child: Container(
          // Grows with the text at large sizes instead of clipping it.
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.fromLTRB(
            Space.x5,
            Space.x2,
            Space.x2,
            Space.x2,
          ),
          decoration: BoxDecoration(
            color: AppColors.navBar,
            borderRadius: BorderRadius.circular(Radii.pill),
            boxShadow: Shadows.nav,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  label:
                      '$products, $unitsText. Estimated total ${fmt.money(total)}',
                  excludeSemantics: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$products · $unitsText · Estimated',
                        maxLines: isLargeText(context) ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(
                          fontSize: 12,
                          color: AppColors.navInactive,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          fmt.money(total),
                          style: AppText.headline.copyWith(
                            color: AppColors.onPrimary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppText.tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Space.x2),
              FilledButton(
                onPressed: busy ? null : onReview,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.primary,
                  disabledBackgroundColor: AppColors.surface,
                  disabledForegroundColor: AppColors.mutedFg,
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 56),
                  padding: const EdgeInsets.symmetric(horizontal: Space.x6),
                ),
                child: Text(busy ? 'Checking…' : 'Review'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x8,
        vertical: Space.x8,
      ),
      child: Column(
        children: [
          IconCircle(
            icon: icon,
            color: AppColors.mutedFg,
            background: AppColors.panel,
            size: 56,
          ),
          const SizedBox(height: Space.x3),
          Text(title, style: AppText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// Expanded in a row; full width (for the text to wrap) when stacked.
class _Grow extends StatelessWidget {
  const _Grow({required this.grow, required this.child});
  final bool grow;
  final Widget child;

  @override
  Widget build(BuildContext context) => grow
      ? Expanded(child: child)
      : SizedBox(width: double.infinity, child: child);
}
