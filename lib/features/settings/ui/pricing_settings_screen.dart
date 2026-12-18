import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money_math.dart'
    show amountForField, normalizePct, toPaisa;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../../products/data/product_admin.dart';
import '../data/settings.dart';
import '../data/settings_edit.dart';

/// Edit the global pricing (`PUT /settings/pricing`, `pricing.manage`,
/// docs/api/products.md "Pricing settings"): TP and DP as percentages
/// below MRP, and which price invoices use. DP is never above TP
/// (BR-3.9), so DP % must be at least TP %; the server's message is shown
/// under DP when it refuses (a product's own percentages would break it).
/// Pops with true once saved.
class PricingSettingsScreen extends ConsumerWidget {
  const PricingSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pricing = ref.watch(pricingSettingsProvider);
    return switch (pricing) {
      AsyncData(:final value) => _Form(initial: value),
      _ => Scaffold(
        backgroundColor: AppColors.bg,
        body: WarmBackground(
          child: Column(
            children: [
              const SoftHeader(title: 'Pricing'),
              Expanded(
                child: pricing.hasError
                    ? RetryMessage(
                        message: friendlyError(pricing.error!),
                        onRetry: () => ref.invalidate(pricingSettingsProvider),
                      )
                    : const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    };
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.initial});
  final PricingSettings initial;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _tp = TextEditingController(
    text: amountForField(widget.initial.tpPct),
  );
  late final _dp = TextEditingController(
    text: amountForField(widget.initial.dpPct),
  );
  late String _type = widget.initial.invoicePriceType;
  bool _submitted = false;
  bool _saving = false;
  String? _problem;
  Map<String, String> _server = const {};

  static final _pctInput = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
    TextInputFormatter.withFunction(
      (old, next) =>
          RegExp(r'^\d{0,3}(\.\d{0,2})?$').hasMatch(next.text) ? next : old,
    ),
  ];

  @override
  void dispose() {
    _tp.dispose();
    _dp.dispose();
    super.dispose();
  }

  /// Only what changed, as the API takes it.
  Map<String, Object?> get _body {
    final i = widget.initial;
    final tp = normalizePct(_tp.text);
    final dp = normalizePct(_dp.text);
    return {
      if (tp != null && tp != normalizePct(i.tpPct)) 'tpPct': tp,
      if (dp != null && dp != normalizePct(i.dpPct)) 'dpPct': dp,
      if (_type != i.invoicePriceType) 'invoicePriceType': _type,
    };
  }

  bool get _dirty => _body.isNotEmpty;

  Map<String, String?> get _local {
    String? pct(TextEditingController c) => c.text.isEmpty
        ? 'Enter a percentage.'
        : normalizePct(c.text) == null
        ? 'Enter 0 to 100, up to 2 decimals.'
        : null;
    final tp = normalizePct(_tp.text), dp = normalizePct(_dp.text);
    return {
      'tpPct': pct(_tp),
      'dpPct':
          pct(_dp) ??
          (tp != null && dp != null && toPaisa(dp) < toPaisa(tp)
              ? 'DP % must be at least the TP %, so DP is never above TP.'
              : null),
    };
  }

  String? _err(String f) => _server[f] ?? (_submitted ? _local[f] : null);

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
    setState(() => _saving = true);
    try {
      await ref.read(settingsEditRepositoryProvider).savePricing(body);
      ref.invalidate(pricingSettingsProvider);
      ref.invalidate(settingsGroupProvider('pricing'));
      // New prices on the phone's catalog (order screen, price list).
      await ref.read(syncEngineProvider).refreshReference();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _server = {
          for (final f in e.fieldErrors.entries)
            if (f.value.isNotEmpty) f.key: f.value,
        };
        // The 409 (products with their own percentages) may come without
        // a field: its message goes under DP all the same.
        if (_server.isEmpty && e.code == 'CONFLICT' && e.message != null) {
          _server = {'dpPct': e.message!};
        }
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
          title: const Text('Discard your changes?'),
          content: const Text("What you've changed will be lost."),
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

  Widget _pctField(String key, String label, TextEditingController c) =>
      AppTextField(
        label: label,
        controller: c,
        suffixText: '%',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: _pctInput,
        textInputAction: TextInputAction.next,
        errorText: _err(key),
        onChanged: (_) => setState(() {
          _server = {..._server}
            ..remove('tpPct')
            ..remove('dpPct');
        }),
      );

  @override
  Widget build(BuildContext context) {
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
              const SoftHeader(title: 'Pricing'),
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
                      'For every product without its own percentages. '
                      'Prices change for new invoices only.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x3),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _pctField('tpPct', 'TP % below MRP', _tp),
                          const SizedBox(height: Space.x4),
                          _pctField('dpPct', 'DP % below MRP', _dp),
                          const SizedBox(height: Space.x2),
                          Text(
                            'DP is never above TP: keep the DP % at or above '
                            'the TP %.',
                            style: AppText.caption,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Invoices use', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          Wrap(
                            spacing: Space.x2,
                            runSpacing: Space.x2,
                            children: [
                              for (final t in const ['TP', 'DP', 'MRP'])
                                PillChip(
                                  label: t,
                                  selected: _type == t,
                                  onTap: () => setState(() {
                                    _type = t;
                                    _server = {..._server}
                                      ..remove('invoicePriceType');
                                  }),
                                ),
                            ],
                          ),
                          if (_server['invoicePriceType'] case final e?) ...[
                            const SizedBox(height: Space.x2),
                            Text(
                              e,
                              style: AppText.caption.copyWith(
                                color: AppColors.danger,
                              ),
                            ),
                          ],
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
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(_saving ? 'Saving…' : 'Save'),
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
