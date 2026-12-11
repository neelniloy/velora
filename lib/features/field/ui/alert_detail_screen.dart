import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/field_alerts.dart';
import 'field_activity_screen.dart' show alertIcon;

/// One field alert: who, where (map), the escalation timeline, and the
/// manager's Acknowledge (`tracking.respond`).
class AlertDetailScreen extends ConsumerWidget {
  const AlertDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alert = ref.watch(alertDetailProvider(id));
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Field alert'),
            Expanded(
              child: switch (alert) {
                AsyncValue(:final value?) => _Body(alert: value),
                AsyncError(:final error) => Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: SoftCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          "Couldn't load this alert",
                          style: AppText.cardTitle,
                        ),
                        const SizedBox(height: Space.x1),
                        Text(
                          friendlyError(error),
                          style: AppText.caption,
                          textAlign: TextAlign.center,
                        ),
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(alertDetailProvider(id)),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                ),
                _ => const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.alert});
  final FieldAlert alert;

  Future<void> _launch(BuildContext context, Uri uri) async {
    final ok = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text("Couldn't open an app for this.")),
        );
    }
  }

  Future<void> _acknowledge(BuildContext context, WidgetRef ref) async {
    // The note, or null when cancelled ('' = no note).
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _AckDialog(),
    );
    if (text == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(fieldRepositoryProvider)
          .acknowledge(alert.id, text.isEmpty ? null : text);
      ref.invalidate(alertDetailProvider(alert.id));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Alert acknowledged')));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = alert;
    final session = ref.watch(sessionProvider);
    final canRespond =
        session is SignedIn && session.me.can('tracking.respond') && a.open;
    final now = DateTime.now();
    final lasted = fmt.duration(a.lasted(now));
    final phone = a.so.phone;
    final steps = timelineOf(a);

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => ref.refresh(alertDetailProvider(a.id).future),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          Space.x4,
          Space.x2,
          Space.x4,
          MediaQuery.paddingOf(context).bottom + Space.x8,
        ),
        children: [
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (!isLargeText(context)) ...[
                      IconCircle(
                        icon: alertIcon(a.type),
                        color: a.open
                            ? AppColors.danger
                            : AppColors.textTertiary,
                        background: a.open
                            ? AppColors.dangerTint
                            : AppColors.panel,
                      ),
                      const SizedBox(width: Space.x3),
                    ],
                    Expanded(
                      child: AdaptiveTrailing(
                        main: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.so.name, style: AppText.headline),
                            Text(
                              [a.typeLabel, ?a.zoneName].join(' · '),
                              style: AppText.caption,
                            ),
                          ],
                        ),
                        trailing: StatusPill(
                          label: a.open ? 'Open' : 'Resolved',
                          tone: a.open ? StatusTone.danger : StatusTone.success,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.x4),
                StatTileRow(
                  tiles: [
                    StatTile(label: 'Started', value: fmt.time(a.startedAt)),
                    StatTile(
                      label: a.open ? 'Open for' : 'Lasted',
                      value: lasted,
                      highlight: a.open,
                    ),
                    StatTile(label: 'Level', value: '${a.currentLevel}'),
                  ],
                ),
                const SizedBox(height: Space.x2),
                Text(
                  fmt.dateTime(a.startedAt),
                  style: AppText.caption.copyWith(fontSize: 12),
                ),
                if (phone != null && phone.isNotEmpty || canRespond) ...[
                  const SizedBox(height: Space.x4),
                  Row(
                    children: [
                      if (phone != null && phone.isNotEmpty)
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _launch(
                              context,
                              Uri(scheme: 'tel', path: phone),
                            ),
                            style: OutlinedButton.styleFrom(
                              shape: const StadiumBorder(),
                              minimumSize: const Size(0, Sizes.buttonLg),
                            ),
                            icon: const Icon(AppIcons.call, size: Sizes.icon),
                            label: const Text('Call SO'),
                          ),
                        ),
                      if (phone != null && phone.isNotEmpty && canRespond)
                        const SizedBox(width: Space.x3),
                      if (canRespond)
                        Expanded(
                          child: FilledButton(
                            onPressed: () => _acknowledge(context, ref),
                            style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                              minimumSize: const Size(0, Sizes.buttonLg),
                            ),
                            child: const Text('Acknowledge'),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.x4),
          if (a.located)
            _MapCard(
              lat: a.lat!,
              lng: a.lng!,
              open: a.open,
              onOpenMaps: () => _launch(
                context,
                Uri.https('www.google.com', '/maps/search/', {
                  'api': '1',
                  'query': '${a.lat},${a.lng}',
                }),
              ),
            )
          else
            SoftCard(
              child: Row(
                children: [
                  const Icon(AppIcons.gpsOff, color: AppColors.textTertiary),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Text(
                      'No location with this alert.',
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SectionHeader(title: 'Timeline'),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(
              Space.x4,
              Space.x4,
              Space.x4,
              Space.x2,
            ),
            child: Column(
              children: [
                for (final (i, s) in steps.indexed)
                  _Step(step: s, last: i == steps.length - 1),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AckDialog extends StatefulWidget {
  const _AckDialog();

  @override
  State<_AckDialog> createState() => _AckDialogState();
}

class _AckDialogState extends State<_AckDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Acknowledge this alert?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'It stops the escalation and closes the alert for everyone.',
              style: AppText.body,
            ),
            const SizedBox(height: Space.x4),
            TextField(
              controller: _note,
              maxLength: 500,
              maxLines: 3,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: "e.g. Called him, he's at a shop",
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _note.text.trim()),
          child: const Text('Acknowledge'),
        ),
      ],
    );
  }
}

class _MapCard extends StatelessWidget {
  const _MapCard({
    required this.lat,
    required this.lng,
    required this.open,
    required this.onOpenMaps,
  });
  final double lat;
  final double lng;
  final bool open;
  final VoidCallback onOpenMaps;

  @override
  Widget build(BuildContext context) {
    final at = LatLng(lat, lng);
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 200,
            child: Semantics(
              label: 'Map of where the alert started',
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: at,
                  initialZoom: 16,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.velora.app',
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: at,
                        width: 24,
                        height: 24,
                        child: Container(
                          decoration: BoxDecoration(
                            color: open ? AppColors.danger : AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: Shadows.card,
                          ),
                        ),
                      ),
                    ],
                  ),
                  // The credit OpenStreetMap requires. Our own, not
                  // SimpleAttributionWidget: its one-line row overflowed at
                  // large text sizes; this one wraps.
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Container(
                      margin: const EdgeInsets.only(left: Space.x8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      color: Colors.white.withValues(alpha: 0.85),
                      child: Text(
                        '© OpenStreetMap contributors',
                        textAlign: TextAlign.right,
                        style: AppText.caption.copyWith(
                          fontSize: 11,
                          color: AppColors.fg,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x2,
              vertical: Space.x1,
            ),
            child: AdaptiveTrailing(
              main: Padding(
                padding: const EdgeInsets.only(left: Space.x2),
                child: Text(
                  '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                  style: AppText.caption.copyWith(
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
              trailing: TextButton.icon(
                onPressed: onOpenMaps,
                icon: const Icon(AppIcons.arrowUpRight, size: Sizes.iconSm),
                label: const Text('Open in Google Maps'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.step, required this.last});
  final TimelineStep step;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final s = step;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: s.done ? AppColors.primary : AppColors.surface,
                    border: Border.all(
                      color: s.done ? AppColors.primary : AppColors.warning,
                      width: 2,
                    ),
                  ),
                ),
                if (!last)
                  Expanded(child: Container(width: 2, color: AppColors.border)),
              ],
            ),
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: Space.x4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.title, style: AppText.bodyStrong),
                  if (s.detail != null && s.detail!.isNotEmpty)
                    Text(s.detail!, style: AppText.caption),
                  if (!s.done)
                    Text(
                      'Not answered yet',
                      style: AppText.caption.copyWith(color: AppColors.warning),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Space.x2),
          Text(
            s.at == null ? '' : fmt.time(s.at),
            style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
          ),
        ],
      ),
    );
  }
}
