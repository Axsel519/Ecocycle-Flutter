import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );

  static String get baseUrl {
    if (_configuredBaseUrl.isNotEmpty) {
      return _configuredBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    }
    if (kIsWeb) {
      return 'http://localhost:5000/api';
    } else {
      return 'http://10.0.2.2:5000/api';
    }
  }

  static final http.Client _client = http.Client();

  static Future<dynamic> request({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final request = http.Request(
      method.toUpperCase(),
      Uri.parse('$baseUrl$normalizedPath'),
    );
    request.headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    final streamedResponse = await _client
        .send(request)
        .timeout(const Duration(seconds: 20));
    final response = await http.Response.fromStream(streamedResponse);
    dynamic data;
    if (response.body.trim().isNotEmpty) {
      try {
        data = jsonDecode(response.body);
      } on FormatException {
        data = response.body;
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = data is Map<String, dynamic>
          ? data['message']?.toString() ?? 'Request failed'
          : data?.toString().isNotEmpty == true
          ? data.toString()
          : 'Request failed';
      throw ApiException(response.statusCode, message);
    }
    return data;
  }

  static Future<Map<String, dynamic>?> getStoredUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userStr = prefs.getString('user');
    if (userStr == null) return null;

    final user = jsonDecode(userStr) as Map<String, dynamic>;
    if (user['isDemo'] == true) {
      await prefs.remove('user');
      await prefs.remove('token');
      return null;
    }
    return user;
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    try {
      final data = await request(
        method: 'POST',
        path: '/auth/login',
        body: {'email': email, 'password': password},
      );
      if (data is Map<String, dynamic>) {
        final prefs = await SharedPreferences.getInstance();
        if (data['token'] != null) {
          await prefs.setString('token', data['token']);
        }
        if (data['user'] != null) {
          await prefs.setString('user', jsonEncode(data['user']));
        }
        return {'success': true, 'data': data};
      }
      return {'success': false, 'message': 'Invalid server response'};
    } on ApiException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Cannot connect to server: $e'};
    }
  }

  static Future<Map<String, dynamic>> register({
    required String firstName,
    required String lastName,
    required String nationalId,
    required String address,
    required String phone,
    required String email,
    required String password,
    String? avatarUrl,
    required String role,
  }) async {
    try {
      final data = await request(
        method: 'POST',
        path: '/auth/register',
        body: {
          'firstName': firstName,
          'lastName': lastName,
          'nationalId': nationalId,
          'address': address,
          'phone': phone,
          'email': email,
          'password': password,
          'avatarUrl': avatarUrl ?? '',
          'role': role,
        },
      );
      if (data is Map<String, dynamic>) {
        final prefs = await SharedPreferences.getInstance();
        if (data['token'] != null) {
          await prefs.setString('token', data['token']);
        }
        if (data['user'] != null) {
          await prefs.setString('user', jsonEncode(data['user']));
        }
        return {'success': true, 'data': data};
      }
      return {'success': false, 'message': 'Invalid server response'};
    } on ApiException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Cannot connect to server: $e'};
    }
  }
}

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => 'API request failed ($statusCode): $message';
}
