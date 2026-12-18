import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../data/edit_user.dart';

/// Initials from a name: first and last word.
String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  final first = parts.first.isEmpty ? '' : parts.first[0];
  final last = parts.length > 1 ? parts.last[0] : '';
  return (first + last).toUpperCase();
}

/// A person's photo in a circle, or their initials when they have none or
/// it can't load. Photos are kept on disk: one URL never changes.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    required this.avatarUrl,
    this.size = 56,
  });

  final String name;
  final String? avatarUrl;
  final double size;

  /// Kept on disk by URL. Replaced in tests (no plugins there).
  @visibleForTesting
  static ImageProvider Function(String url) imageFor =
      CachedNetworkImageProvider.new;

  @override
  Widget build(BuildContext context) {
    final initials = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Text(
          initialsOf(name),
          style: (size >= 56 ? AppText.cardTitle : AppText.bodyStrong).copyWith(
            color: Colors.white,
          ),
        ),
      ),
    );
    final url = avatarAddress(avatarUrl);
    return ExcludeSemantics(
      child: url == null
          ? initials
          : ClipOval(
              child: Image(
                image: imageFor(url),
                width: size,
                height: size,
                fit: BoxFit.cover,
                frameBuilder: (_, child, frame, sync) =>
                    frame == null && !sync ? initials : child,
                errorBuilder: (_, _, _) => initials,
              ),
            ),
    );
  }
}

/// Picks a photo, already shrunk to about 1024 px and JPEG 80 % (a 3–5 MB
/// camera photo becomes 150–300 KB; users-roles.md "Photos"). Returns the
/// file path, or null when cancelled. Replaced in tests.
typedef PhotoPicker = Future<String?> Function(ImageSource source);

final photoPickerProvider = Provider<PhotoPicker>(
  (ref) => (source) async {
    final f = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 80,
      requestFullMetadata: false,
      preferredCameraDevice: CameraDevice.front,
    );
    return f?.path;
  },
);

/// A big photo with Change photo and Remove, saved as soon as it's picked
/// (not with any form). [userId] null: your own photo. [onSaved] gets the
/// new `avatarUrl` (null once removed).
class EditablePhoto extends ConsumerStatefulWidget {
  const EditablePhoto({
    super.key,
    required this.name,
    required this.avatarUrl,
    required this.userId,
    required this.onSaved,
  });

  final String name;
  final String? avatarUrl;
  final String? userId;
  final ValueChanged<String?> onSaved;

  @override
  ConsumerState<EditablePhoto> createState() => _EditablePhotoState();
}

class _EditablePhotoState extends ConsumerState<EditablePhoto> {
  late String? _url = widget.avatarUrl;
  bool _busy = false;

  @override
  void didUpdateWidget(EditablePhoto old) {
    super.didUpdateWidget(old);
    if (old.avatarUrl != widget.avatarUrl) _url = widget.avatarUrl;
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _change() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.bg,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(AppIcons.camera),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(c, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(AppIcons.image),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(c, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final String? path;
    try {
      path = await ref.read(photoPickerProvider)(source);
    } catch (e) {
      if (mounted) {
        _say("Couldn't open the ${source.name}. ${friendlyError(e)}");
      }
      return;
    }
    if (path == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final u = await ref
          .read(editUserRepositoryProvider)
          .setPhoto(widget.userId, path);
      if (!mounted) return;
      setState(() => _url = u.avatarUrl);
      widget.onSaved(u.avatarUrl);
      _say('Photo saved.');
    } catch (e) {
      if (mounted) {
        _say(photoErrorText(e) ?? 'Photo not saved. ${friendlyError(e)}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Remove the photo?'),
            content: const Text('Initials show in its place.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(editUserRepositoryProvider).removePhoto(widget.userId);
      if (!mounted) return;
      setState(() => _url = null);
      widget.onSaved(null);
      _say('Photo removed.');
    } catch (e) {
      if (mounted) _say('Not removed. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            UserAvatar(name: widget.name, avatarUrl: _url, size: 96),
            if (_busy)
              const SizedBox(
                width: 96,
                height: 96,
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
          ],
        ),
        const SizedBox(height: Space.x2),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Space.x2,
          children: [
            TextButton.icon(
              onPressed: _busy ? null : _change,
              icon: const Icon(AppIcons.camera, size: 18),
              label: Text(_url == null ? 'Add photo' : 'Change photo'),
            ),
            if (_url != null)
              TextButton(
                onPressed: _busy ? null : _remove,
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                child: const Text('Remove'),
              ),
          ],
        ),
      ],
    );
  }
}
