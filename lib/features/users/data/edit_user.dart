import 'package:dio/dio.dart' show DioMediaType, FormData, MultipartFile;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/env.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import 'user_detail.dart';

/// Editing people and photos (docs/api/users-roles.md): `PATCH /users/:id`
/// (`users.update`; `phone` only for the Super Admin), `PATCH /users/me`
/// (the Super Admin's own details), the profile photos, a temporary
/// password and (de)activation. Online only.
class EditUserRepository {
  EditUserRepository(this._api);
  final ApiClient _api;

  static String _user(String id) => '/users/${Uri.encodeComponent(id)}';

  /// Only the fields that change; `email` and `employeeCode` take null.
  Future<UserDetail> update(String id, Map<String, Object?> changes) async =>
      UserDetail.fromJson(
        (await _api.patch<Map<String, dynamic>>(_user(id), body: changes)).data,
      );

  /// The Super Admin's own name, phone, email, employee code; a new phone
  /// needs `currentPassword` and signs out their other devices.
  Future<UserDetail> updateMe(Map<String, Object?> changes) async =>
      UserDetail.fromJson(
        (await _api.patch<Map<String, dynamic>>(
          '/users/me',
          body: changes,
        )).data,
      );

  /// Sets a temporary password, clears a lockout and ends their sessions;
  /// they change it at their next sign-in.
  Future<void> resetPassword(String id, String password) => _api.post<void>(
    '${_user(id)}/reset-password',
    body: {'password': password},
  );

  Future<UserDetail> setActive(String id, {required bool active}) async =>
      UserDetail.fromJson(
        (await _api.post<Map<String, dynamic>>(
          '${_user(id)}/${active ? 'activate' : 'deactivate'}',
        )).data,
      );

  /// [id] null: your own photo. The file is already shrunk on the phone;
  /// the server makes a 512×512 WebP of it.
  Future<UserDetail> setPhoto(String? id, String path) async {
    final ext = path.split('.').last.toLowerCase();
    final type = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final form = FormData.fromMap({
      'photo': await MultipartFile.fromFile(
        path,
        filename: 'photo.${type.split('/').last}',
        contentType: DioMediaType.parse(type),
      ),
    });
    return UserDetail.fromJson(
      (await _api.put<Map<String, dynamic>>(
        '${id == null ? '/users/me' : _user(id)}/avatar',
        body: form,
      )).data,
    );
  }

  Future<void> removePhoto(String? id) =>
      _api.delete<void>('${id == null ? '/users/me' : _user(id)}/avatar');
}

final editUserRepositoryProvider = Provider(
  (ref) => EditUserRepository(ref.watch(apiClientProvider)),
);

/// The photo's full address: `avatarUrl` is a path under the API base,
/// public, and never changes for one photo (cache it for good).
String? avatarAddress(String? avatarUrl) =>
    avatarUrl == null || avatarUrl.isEmpty
    ? null
    : avatarUrl.startsWith('http')
    ? avatarUrl
    : '${Env.apiBaseUrl}$avatarUrl';

/// What to tell the user when a photo couldn't be saved.
String? photoErrorText(Object e) => switch (e) {
  ApiException(statusCode: 413) => 'Choose a smaller photo.',
  ApiException(statusCode: 400, :final details) when details.isNotEmpty =>
    details.first.message,
  _ => null,
};
