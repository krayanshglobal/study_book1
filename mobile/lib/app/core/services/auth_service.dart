import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../api/dio_client.dart';
import '../api/api_endpoints.dart';
import '../models/user_model.dart';
import 'storage_service.dart';
import 'firebase_phone_auth_service.dart';

class AuthService {
  final FirebasePhoneAuthService _firebasePhoneAuth =
      FirebasePhoneAuthService();

  Future<Map<String, dynamic>?> _loadMobileAccountStatus(String phone) async {
    try {
      final response = await dioClient.post(ApiEndpoints.mobileAccountStatus,
          data: {'phone': phone}).timeout(const Duration(seconds: 10));
      return Map<String, dynamic>.from(response.data as Map);
    } catch (error) {
      debugPrint('[OTP] Account-status lookup unavailable: $error');
      return null;
    }
  }

  // Uses the global dioClient (cookie & bearer token enabled)
  Future<UserModel> getCurrentUser() async {
    final resp = await dioClient.get(ApiEndpoints.me);
    final user = UserModel.fromJson(resp.data as Map<String, dynamic>);
    final accessToken = resp.data['access_token']?.toString();
    final refreshToken = resp.data['refresh_token']?.toString();
    await StorageService.saveSession(
      user: user,
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    return user;
  }

  Future<UserModel> login(String identifier, String password) async {
    final resp = await dioClient.post(
      ApiEndpoints.login,
      // The backend keeps the historical `email` key for compatibility while
      // accepting either an email address or a mobile number as its value.
      data: {'email': identifier, 'password': password},
    );
    final user = UserModel.fromJson(resp.data as Map<String, dynamic>);
    final accessToken = resp.data['access_token']?.toString();
    final refreshToken = resp.data['refresh_token']?.toString();

    debugPrint(
        '[AUTH DIAGNOSTICS] Login success for user: ${user.email}, role: ${user.role}');
    await StorageService.saveSession(
      user: user,
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    return user;
  }

  Future<UserModel> loginWithGoogle(
    String idToken, {
    String? classLevel,
    String? referralCode,
  }) async {
    final body = <String, dynamic>{'id_token': idToken};
    if (classLevel != null) body['class_level'] = classLevel;
    if (referralCode != null && referralCode.isNotEmpty) {
      body['referral_code'] = referralCode;
    }

    final resp = await dioClient.post(ApiEndpoints.googleLogin, data: body);
    final user = UserModel.fromJson(resp.data as Map<String, dynamic>);
    final accessToken = resp.data['access_token']?.toString();
    final refreshToken = resp.data['refresh_token']?.toString();

    debugPrint(
        '[AUTH DIAGNOSTICS] Google login success for user: ${user.email}, role: ${user.role}');
    await StorageService.saveSession(
      user: user,
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    return user;
  }

  Future<Map<String, dynamic>> sendMobileOtp(String phone) async {
    // Start the backend lookup and Firebase challenge together. A cold or
    // temporarily slow backend must not prevent Firebase's OTP UI from
    // advancing after codeSent/instant verification succeeds.
    final accountStatusFuture = _loadMobileAccountStatus(phone);

    final automaticallyVerified = await _firebasePhoneAuth.sendOtp(phone);
    Map<String, dynamic> result = <String, dynamic>{
      'ok': true,
      'exists': null,
      'account_status_unavailable': true,
    };
    final accountStatus = await accountStatusFuture.timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
    if (accountStatus != null) {
      result = accountStatus;
      result['account_status_unavailable'] = false;
    }
    result['auto_verified'] = automaticallyVerified;
    return result;
  }

  Future<Map<String, dynamic>> verifyOtpForRegistration({
    required String phone,
    required String otp,
  }) async {
    final idToken = await _firebasePhoneAuth.verifyOtp(otp);
    final resp = await dioClient.post(
      ApiEndpoints.firebasePhoneAuth,
      data: {
        'id_token': idToken,
        'verification_only': true,
      },
    );
    return resp.data as Map<String, dynamic>;
  }

  Future<UserModel> verifyMobileOtp({
    required String phone,
    required String otp,
    String? name,
    String? email,
    String? classLevel,
    String? referralCode,
  }) async {
    final idToken = await _firebasePhoneAuth.verifyOtp(otp);
    final body = <String, dynamic>{
      'id_token': idToken,
    };
    if (name != null && name.isNotEmpty) body['name'] = name;
    if (email != null && email.isNotEmpty) body['email'] = email;
    if (classLevel != null && classLevel.isNotEmpty) {
      body['class_level'] = classLevel;
    }
    if (referralCode != null && referralCode.isNotEmpty) {
      body['referral_code'] = referralCode;
    }

    final resp =
        await dioClient.post(ApiEndpoints.firebasePhoneAuth, data: body);
    final user = UserModel.fromJson(resp.data as Map<String, dynamic>);
    final accessToken = resp.data['access_token']?.toString();
    final refreshToken = resp.data['refresh_token']?.toString();

    debugPrint(
        '[AUTH DIAGNOSTICS] Mobile OTP verify success for user: ${user.email}, role: ${user.role}');
    await StorageService.saveSession(
      user: user,
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    return user;
  }

  Future<UserModel> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String classLevel,
    String? referralCode,
    String? verificationToken,
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'email': email,
      'phone': phone,
      'password': password,
      'class_level': classLevel,
    };
    if (referralCode != null && referralCode.isNotEmpty) {
      body['referral_code'] = referralCode;
    }
    if (verificationToken != null && verificationToken.isNotEmpty) {
      body['verification_token'] = verificationToken;
    }

    final resp = await dioClient.post(ApiEndpoints.register, data: body);
    final user = UserModel.fromJson(resp.data as Map<String, dynamic>);
    final accessToken = resp.data['access_token']?.toString();
    final refreshToken = resp.data['refresh_token']?.toString();

    debugPrint(
        '[AUTH DIAGNOSTICS] Registration success for user: ${user.email}, role: ${user.role}');
    await StorageService.saveSession(
      user: user,
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    return user;
  }

  Future<void> logout() async {
    try {
      await dioClient.post(ApiEndpoints.logout);
    } catch (_) {}
    await StorageService.clearSession();
    await dioClient.clearCookies();
    dioClient.clearResponseCache();
  }

  Future<void> forgotPassword(String email) async {
    await dioClient.post(ApiEndpoints.forgotPassword, data: {'email': email});
  }

  /// Extracts error message from DioException, matching React's formatApiError()
  static String formatError(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-phone-number':
          return 'Enter a valid mobile number.';
        case 'invalid-verification-code':
          return 'The OTP code is incorrect.';
        case 'too-many-requests':
          return 'Too many OTP requests. Please try again later.';
        case 'quota-exceeded':
          return 'The OTP service quota has been reached. Please try later.';
        case 'session-expired':
          return 'The OTP has expired. Please request a new code.';
        case 'network-request-failed':
          return 'Phone verification could not reach Firebase. Check internet access and try again.';
        case 'app-not-authorized':
        case 'operation-not-allowed':
          return 'Phone login is not enabled for this app. Contact the administrator.';
        case 'invalid-app-credential':
        case 'missing-client-identifier':
          return 'This app build is not authorized for phone login. Update the app or contact support.';
        case 'web-context-cancelled':
          return 'Phone verification was cancelled.';
        default:
          return e.message ?? 'Firebase phone verification failed.';
      }
    }
    if (e is FormatException || e is StateError || e is TimeoutException) {
      return e.toString().replaceFirst(RegExp(r'^[^:]+:\s*'), '');
    }
    if (e is DioException) {
      final path = e.requestOptions.path;
      final isMobileOtpBackend = path.contains('/api/auth/mobile/');
      final isPasswordReset =
          path.contains('/forgot-password') || path.contains('/reset-password');
      final isConnectionTimeout = e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout;

      if (isPasswordReset && isConnectionTimeout) {
        return 'The server is taking longer than expected to wake up. '
            'Please wait one minute and try again.';
      }
      if (isMobileOtpBackend && e.response?.statusCode == 404) {
        return 'Mobile OTP login is not available on the backend yet. '
            'Deploy the updated backend and try again.';
      }
      if (isMobileOtpBackend && isConnectionTimeout) {
        return 'Unable to connect to the login server. Check your internet '
            'connection and try again.';
      }
    }
    return formatApiError(e);
  }
}
