import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/announcements.dart';

/// Send an announcement (`announcements.send`): title, message, then
/// Everyone, or roles and/or zones. Pops with the recipient count.
class NewAnnouncementScreen extends ConsumerStatefulWidget {
  const NewAnnouncementScreen({super.key});

  @override
  ConsumerState<NewAnnouncementScreen> createState() => _State();
}

class _State extends ConsumerState<NewAnnouncementScreen> {
  static const titleMax = 120;
  static const bodyMax = 2000;

  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _all = true;
  final _roles = <String>{};
  final _zones = <String>{};
  bool _submitted = false;
  bool _sending = false;

  /// Shown above the button, e.g. nobody matches the audience.
  String? _problem;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Audience get _audience =>
      Audience(all: _all, roleIds: _roles.toList(), zoneIds: _zones.toList());

  String? get _titleError =>
      _title.text.trim().isEmpty ? 'Give it a title' : null;
  String? get _bodyError =>
      _body.text.trim().isEmpty ? 'Write the message' : null;
  String? get _audienceError =>
      _audience.valid ? null : 'Pick at least one role or zone';

  bool get _dirty =>
      _title.text.trim().isNotEmpty ||
      _body.text.trim().isNotEmpty ||
      !_all ||
      _roles.isNotEmpty ||
      _zones.isNotEmpty;

  String _who(List<Named> roles, List<Named> zones) => audienceLabel(
    _audience,
    roleNames: {for (final r in roles) r.id: r.name},
    zoneNames: {for (final z in zones) z.id: z.name},
  );

  Future<void> _send(List<Named> roles, List<Named> zones) async {
    setState(() {
      _submitted = true;
      _problem = null;
    });
    if (_titleError != null || _bodyError != null || _audienceError != null) {
      return;
    }
    // Sending reaches many phones and can't be taken back: ask once.
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Send this announcement?'),
        content: Text(
          'To: ${_who(roles, zones)}\n\n'
          "Everyone it reaches gets a notification. It can't be taken back.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _sending = true);
    try {
      final (_, count) = await ref
          .read(announcementsRepositoryProvider)
          .send(
            title: _title.text.trim(),
            body: _body.text.trim(),
            audience: _audience,
          );
      if (!mounted) return;
      // Close the keyboard first, or it covers the "Sent to …" message.
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.of(context).pop(count);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(
        () => _problem = e.code == 'NO_RECIPIENTS'
            ? 'Nobody matches this audience. Pick other roles or zones.'
            : friendlyError(e),
      );
    } catch (e) {
      if (mounted) setState(() => _problem = friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Discard this announcement?'),
          content: const Text("What you've written will be lost."),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep writing'),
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
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    // Roles need users.view; without it the audience is everyone or zones.
    final canRoles = session.me.can('users.view');
    final rolesAsync = canRoles
        ? ref.watch(announcementRolesProvider)
        : const AsyncData(<Named>[]);
    final zonesAsync = ref.watch(announcementZonesProvider);
    final roles = rolesAsync.value ?? const <Named>[];
    final zones = zonesAsync.value ?? const <Named>[];

    return PopScope(
      canPop: !_dirty || _sending,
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
              const SoftHeader(title: 'New announcement'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    Space.x6,
                  ),
                  children: [
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppTextField(
                            label: 'Title',
                            controller: _title,
                            errorText: _submitted ? _titleError : null,
                            helper: '${_title.text.length} / $titleMax',
                            textInputAction: TextInputAction.next,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(titleMax),
                            ],
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: Space.x4),
                          AppTextField(
                            label: 'Message',
                            controller: _body,
                            errorText: _submitted ? _bodyError : null,
                            helper: '${_body.text.length} / $bodyMax',
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            minLines: 5,
                            maxLines: 12,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(bodyMax),
                            ],
                            onChanged: (_) => setState(() {}),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SEND TO', style: AppText.overline),
                          const SizedBox(height: Space.x2),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('Everyone', style: AppText.bodyStrong),
                            subtitle: Text(
                              'Every active user',
                              style: AppText.caption,
                            ),
                            value: _all,
                            activeTrackColor: AppColors.primary,
                            onChanged: (v) => setState(() => _all = v),
                          ),
                          if (!_all) ...[
                            if (canRoles) ...[
                              const SizedBox(height: Space.x3),
                              Text('Roles', style: AppText.label),
                              const SizedBox(height: Space.x2),
                              _Choices(
                                async: rolesAsync,
                                selected: _roles,
                                empty: 'No roles',
                                onRetry: () =>
                                    ref.invalidate(announcementRolesProvider),
                                onToggle: (id) => setState(
                                  () => _roles.contains(id)
                                      ? _roles.remove(id)
                                      : _roles.add(id),
                                ),
                              ),
                            ],
                            const SizedBox(height: Space.x4),
                            Text('Zones', style: AppText.label),
                            const SizedBox(height: Space.x2),
                            _Choices(
                              async: zonesAsync,
                              selected: _zones,
                              empty: 'No zones in your area',
                              onRetry: () =>
                                  ref.invalidate(announcementZonesProvider),
                              onToggle: (id) => setState(
                                () => _zones.contains(id)
                                    ? _zones.remove(id)
                                    : _zones.add(id),
                              ),
                            ),
                            const SizedBox(height: Space.x3),
                            Text(
                              canRoles
                                  ? 'People with any picked role, and in any '
                                        'picked zone if you pick zones. A '
                                        "zone's managers get it too."
                                  : "Everyone in any picked zone, including "
                                        "the zone's managers.",
                              style: AppText.caption,
                            ),
                            if (_submitted && _audienceError != null) ...[
                              const SizedBox(height: Space.x2),
                              Text(
                                _audienceError!,
                                style: AppText.caption.copyWith(
                                  color: AppColors.danger,
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                    if (_problem != null) ...[
                      const SizedBox(height: Space.x4),
                      Container(
                        padding: const EdgeInsets.all(Space.x4),
                        decoration: BoxDecoration(
                          color: AppColors.dangerTint,
                          borderRadius: BorderRadius.circular(Radii.card),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              AppIcons.warning,
                              color: AppColors.danger,
                              size: Sizes.icon,
                            ),
                            const SizedBox(width: Space.x3),
                            Expanded(
                              child: Text(
                                _problem!,
                                style: AppText.body.copyWith(
                                  color: AppColors.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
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
                    onPressed: _sending ? null : () => _send(roles, zones),
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(_sending ? 'Sending…' : 'Send'),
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

class _Choices extends StatelessWidget {
  const _Choices({
    required this.async,
    required this.selected,
    required this.empty,
    required this.onToggle,
    required this.onRetry,
  });
  final AsyncValue<List<Named>> async;
  final Set<String> selected;
  final String empty;
  final ValueChanged<String> onToggle;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return switch (async) {
      AsyncData(:final value) when value.isEmpty => Text(
        empty,
        style: AppText.caption,
      ),
      AsyncData(:final value) => Wrap(
        spacing: Space.x2,
        runSpacing: Space.x2,
        children: [
          for (final n in value)
            PillChip(
              label: n.name,
              selected: selected.contains(n.id),
              onTap: () => onToggle(n.id),
            ),
        ],
      ),
      AsyncError(:final error) => Row(
        children: [
          Expanded(child: Text(friendlyError(error), style: AppText.caption)),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
      _ => const LinearProgressIndicator(color: AppColors.primary),
    };
  }
}
