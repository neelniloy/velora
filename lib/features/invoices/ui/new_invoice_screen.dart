import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/format/money_math.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/order_repository.dart';
import 'outlet_picker_screen.dart';
import 'review_order_sheet.dart';
import '../../../core/widgets/clock_warning.dart';

/// New Invoice (outlets-invoices.md "App implementation"): pick the
/// distributor (when there are several) and outlet, then quantities from the
/// offline catalog. Works with no network; totals are estimates until the
/// server prices the invoice.
class NewInvoiceScreen extends ConsumerStatefulWidget {
  const NewInvoiceScreen({super.key, this.initialOutlet});

  /// Start with this outlet (and its distributor) chosen.
  final OutletRow? initialOutlet;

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

  @override
  void initState() {
    super.initState();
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

  bool get _dirty =>
      _qty.isNotEmpty || (_outlet != null && _outlet != widget.initialOutlet);

  void _setQty(ProductRow p, int q) {
    setState(() {
      if (q <= 0) {
        _qty.remove(p.id);
      } else {
        _qty[p.id] = q.clamp(1, 100000);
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
        title: const Text('Discard this order?'),
        content: const Text(
          'The outlet and quantities you entered will be lost.',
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

  Future<void> _review(List<OrderLine> lines) async {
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
              const SoftHeader(title: 'New Invoice'),
              Expanded(
                child: me.distributors.isEmpty
                    ? const _Empty(
                        icon: AppIcons.distributors,
                        title: 'No distributor assigned',
                        body:
                            'Ask your manager to assign you a distributor before taking orders.',
                      )
                    : CustomScrollView(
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
                                if (me.distributors.length > 1) ...[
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
                                              selected: d.id == _distributorId,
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
                                  onTap: _pickOutlet,
                                ),
                                const SectionHeader(title: 'Products'),
                                SearchPill(
                                  hint: 'Search products',
                                  onChanged: (v) => setState(() => _search = v),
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
                                        onTap: () =>
                                            setState(() => _categoryId = null),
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
                                bottomInset + (lines.isEmpty ? Space.x6 : 120),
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
                                    onChanged: (v) => _setQty(p, v),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: lines.isEmpty
            ? null
            : _SummaryBar(lines: lines, onReview: () => _review(lines)),
      ),
    );
  }
}

// ----------------------------------------------------------------- pieces

class _OutletCard extends StatelessWidget {
  const _OutletCard({required this.outlet, required this.onTap});
  final OutletRow? outlet;
  final VoidCallback onTap;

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
      semanticLabel: o == null ? 'Choose outlet' : 'Outlet ${o.name}. Change',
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
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.qty,
    required this.onChanged,
  });

  final ProductRow product;
  final int qty;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final selected = qty > 0;
    final stacked = selected && isLargeText(context);
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.cardLg),
        border: Border.all(
          color: selected ? AppColors.primary : AppColors.hairline,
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
              ],
            ),
          ),
          const SizedBox(width: Space.x2, height: Space.x2),
          Semantics(
            container: true,
            child: _QtyControl(name: p.name, qty: qty, onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}

/// `+` when zero; `− qty +` once added. Tapping the number lets the SO type
/// a large quantity instead of tapping many times.
class _QtyControl extends StatelessWidget {
  const _QtyControl({
    required this.name,
    required this.qty,
    required this.onChanged,
  });

  final String name;
  final int qty;
  final ValueChanged<int> onChanged;

  Future<void> _type(BuildContext context) async {
    final ctrl = TextEditingController(text: qty == 0 ? '' : '$qty');
    final v = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: const InputDecoration(labelText: 'Quantity'),
          onSubmitted: (s) => Navigator.pop(c, int.tryParse(s) ?? 0),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, int.tryParse(ctrl.text) ?? 0),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (v != null) onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    if (qty == 0) {
      return CircleIconButton(
        icon: AppIcons.plus,
        tooltip: 'Add $name',
        onPressed: () => onChanged(1),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(
            icon: AppIcons.minus,
            tooltip: 'One less',
            onTap: () => onChanged(qty - 1),
          ),
          Semantics(
            button: true,
            label: 'Quantity $qty. Tap to type',
            excludeSemantics: true,
            child: InkWell(
              onTap: () => _type(context),
              borderRadius: BorderRadius.circular(Radii.chip),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 36, minHeight: 48),
                child: Center(
                  child: Text(
                    fmt.number(qty),
                    style: AppText.bodyStrong.copyWith(
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _StepButton(
            icon: AppIcons.plus,
            tooltip: 'One more',
            onTap: () => onChanged(qty + 1),
            filled: true,
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: filled ? AppColors.primary : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Icon(
              icon,
              size: 18,
              color: filled ? AppColors.onPrimary : AppColors.fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryBar extends StatelessWidget {
  const _SummaryBar({required this.lines, required this.onReview});
  final List<OrderLine> lines;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final total = fromPaisa(lines.fold(0, (s, l) => s + l.estimatePaisa));
    final units = lines.fold(0, (s, l) => s + l.qty);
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
                      '${lines.length} products, ${fmt.number(units)} units. Estimated total ${fmt.money(total)}',
                  excludeSemantics: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${lines.length} ${lines.length == 1 ? 'product' : 'products'} · ${fmt.number(units)} units · Estimated',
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
                onPressed: onReview,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.primary,
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 56),
                  padding: const EdgeInsets.symmetric(horizontal: Space.x6),
                ),
                child: const Text('Review'),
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
