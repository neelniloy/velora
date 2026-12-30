import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../auth/session_controller.dart';

/// "Your hours 2:00 pm – 10:00 pm · late after 2:15 pm": the person's own
/// (their shift's, or the office's), from `/auth/me`. Nothing when the
/// profile was saved before the server sent them. Only shown: late and
/// early flags are always the server's.
class WorkHoursLine extends ConsumerWidget {
  const WorkHoursLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final h = session is SignedIn ? session.me.workHours : null;
    if (h == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x1, Space.x2, Space.x1, 0),
      child: Text(
        [
          'Your hours ${fmt.clock(h.officeStart)} – ${fmt.clock(h.officeClose)}',
          'late after ${fmt.clock(h.lateThreshold)}',
          if (h.shiftName != null) '${h.shiftName} shift',
        ].join(' · '),
        style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
      ),
    );
  }
}
