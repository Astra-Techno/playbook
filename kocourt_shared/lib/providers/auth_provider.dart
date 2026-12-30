import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api.dart';

class AuthProvider extends ChangeNotifier {
  Map<String, dynamic>? _user;
  String? _token;
  bool _isLoading = false;

  Map<String, dynamic>? get user => _user;
  String? get token => _token;
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _token != null && _user != null;
  bool get isAdmin => _user?['role'] == 'admin';
  /// Full admins and admin staff. What staff may do comes from GET /admin/me; the server
  /// checks every call.
  bool get isAdminTeam => _user?['role'] == 'admin' || _user?['role'] == 'admin_staff';
  String get userName => _user?['name'] ?? '';
  String get userPhone => _user?['phone'] ?? '';
  String? get avatarUrl => _user?['avatar_url'];
  int? get userId {
    final id = _user?['id'];
    if (id is int) return id > 0 ? id : null;
    final parsed = int.tryParse('${id ?? ''}');
    if (parsed == null || parsed < 1) return null;
    return parsed;
  }
  String? get userBio => _user?['bio'];
  String? get skillLevel => _user?['skill_level'];

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    final userStr = prefs.getString('user');
    if (userStr != null) {
      try {
        _user = jsonDecode(userStr);
      } catch (_) {
        _user = null;
      }
    }
    if (_token != null && _token!.isNotEmpty) {
      Api().setToken(_token);
    }
    notifyListeners();
  }

  Future<void> setAuth(Map<String, dynamic> userData, String tokenData) async {
    _user = userData;
    _token = tokenData;
    Api().setToken(tokenData);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user', jsonEncode(userData));
    await prefs.setString('token', tokenData);
    notifyListeners();
  }

  /// Signs out here and, unless [revoke] is false, ends the session on the server so the
  /// old token stops working. Pass revoke: false when the server already dropped it (a 401,
  /// a deleted account).
  /// This phone's push token (set by AppPush), sent with sign-out so only this phone stops
  /// getting the account's pushes.
  static String? pushToken;

  Future<void> logout({bool revoke = true}) async {
    final oldToken = _token;
    final oldPushToken = pushToken;
    _user = null;
    _token = null;
    Api().setToken(null);

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user');
    await prefs.remove('token');
    notifyListeners();

    if (revoke && oldToken != null && oldToken.isNotEmpty) {
      // A bare client: no 401 hook and no error toast if the phone is offline.
      final dio = Dio(BaseOptions(
        baseUrl: Api().dio.options.baseUrl,
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ));
      try {
        await dio.post('/auth/logout', data: oldPushToken != null ? {'push_token': oldPushToken} : null, options: Options(headers: {
          'Authorization': 'Bearer $oldToken',
          'X-Authorization': 'Bearer $oldToken',
          'X-Auth-Token': oldToken,
        }));
      } catch (_) {
        // Signed out locally either way.
      } finally {
        dio.close();
      }
    }
  }

  Future<void> updateAvatar(String url) async {
    if (_user != null) {
      _user!['avatar_url'] = url;
      _saveUser();
      notifyListeners();
    }
  }

  /// Merge a profile payload into the cached session without rotating the token.
  Future<void> replaceCachedUser(Map<String, dynamic> user) async {
    _user = {...?_user, ...user};
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user', jsonEncode(_user));
    notifyListeners();
  }

  Future<void> refreshUser() async {
    if (_user?['id'] == null) return;
    try {
      final res = await Api().get('/auth/profile', params: {'user_id': _user!['id']});
      final fresh = res.data['user'];
      if (fresh != null) {
        _user = Map<String, dynamic>.from(fresh);
        _saveUser();
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<String?> sendOtp(String phone) async {
    _isLoading = true;
    notifyListeners();
    try {
      await Api().post('/auth/send-otp', data: {'phone': phone});
      return null;
    } catch (e) {
      return _extractError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Returns: { 'success': true, 'new_user': false } or { 'error': '...' }
  Future<Map<String, dynamic>> verifyOtp(String phone, String otp, {String? name}) async {
    _isLoading = true;
    notifyListeners();
    try {
      final payload = {'phone': phone, 'otp': otp};
      if (name != null) {
        payload['name'] = name;
        payload['role'] = 'user';
      }
      final res = await Api().post('/auth/verify-otp', data: payload);
      final data = res.data;

      if (data['new_user'] == true) {
        return {'new_user': true};
      }

      await setAuth(Map<String, dynamic>.from(data['user']), data['token']);
      return {'success': true};
    } catch (e) {
      if (e is DioException && (e.response?.statusCode == 404 || e.response?.data?['new_user'] == true)) {
        return {'new_user': true};
      }
      return {'error': _extractError(e)};
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _saveUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user', jsonEncode(_user));
  }

  String _extractError(dynamic e) {
    if (e is DioException) {
      final msg = e.response?.data;
      if (msg is Map) return msg['message'] ?? 'Something went wrong. Try again.';
    }
    return 'Something went wrong. Try again.';
  }
}
