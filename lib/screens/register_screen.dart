import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../widgets/custom_header.dart';

class _PasswordChecks {
  final bool minLength;
  final bool hasUpper;
  final bool hasLower;
  final bool hasNumber;
  final bool hasSpecial;

  const _PasswordChecks({
    required this.minLength,
    required this.hasUpper,
    required this.hasLower,
    required this.hasNumber,
    required this.hasSpecial,
  });

  bool get isStrong =>
      minLength && hasUpper && hasLower && hasNumber && hasSpecial;
}

class RegisterScreen extends StatefulWidget {
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onNavigateToLogin;
  final VoidCallback? onRegisterSuccess;

  const RegisterScreen({
    super.key,
    this.onHeaderProfilePressed,
    this.onNavigateToLogin,
    this.onRegisterSuccess,
  });

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  static const String _registerApi = 'http://localhost:5000/api/auth/register';

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _nationalIdController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  String _registrationType = 'personal';
  String? _base64Image;
  bool _showPassword = false;
  bool _showConfirmPassword = false;
  bool _isLoading = false;
  String? _errorMessage;

  _PasswordChecks _getPasswordChecks(String password) {
    return _PasswordChecks(
      minLength: password.length >= 8,
      hasUpper: RegExp(r'[A-Z]').hasMatch(password),
      hasLower: RegExp(r'[a-z]').hasMatch(password),
      hasNumber: RegExp(r'\d').hasMatch(password),
      hasSpecial: RegExp(r'''[!@#$%^&*(),.?":{}|<>_\-\\\[\]/~`+=;]''')
          .hasMatch(password),
    );
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _base64Image = 'data:image/png;base64,${base64Encode(bytes)}';
      });
    }
  }

  String? _validateForm() {
    final checks = _getPasswordChecks(_passwordController.text);

    if (_firstNameController.text.trim().isEmpty ||
        _lastNameController.text.trim().isEmpty) {
      return 'Please enter your first and last name.';
    }
    if (_nationalIdController.text.trim().length != 14) {
      return 'National ID must be exactly 14 digits.';
    }
    if (_registrationType.isEmpty) {
      return 'Please select your registration type.';
    }
    if (_addressController.text.trim().isEmpty) {
      return 'Please enter your address.';
    }
    if (_phoneController.text.trim().isEmpty) {
      return 'Please enter your phone number.';
    }
    if (_emailController.text.trim().isEmpty ||
        !_emailController.text.contains('@')) {
      return 'Please enter a valid email address.';
    }
    if (!checks.isStrong) {
      return 'Password must be at least 8 characters and include uppercase, lowercase, a number, and a special character.';
    }
    if (_passwordController.text != _confirmPasswordController.text) {
      return 'Passwords do not match! Please check and try again.';
    }
    return null;
  }

  Future<(int, String)?> _postRegister(Map<String, dynamic> body) {
    final completer = Completer<(int, String)?>();
    try {
      final xhr = web.XMLHttpRequest();
      xhr.open('POST', _registerApi);
      xhr.setRequestHeader('Content-Type', 'application/json');

      late final JSFunction onLoadEndFn;
      late final JSFunction onErrorFn;

      onLoadEndFn = ((web.Event _) {
        xhr.removeEventListener('loadend', onLoadEndFn);
        xhr.removeEventListener('error', onErrorFn);
        if (!completer.isCompleted) {
          completer.complete((xhr.status, xhr.responseText));
        }
      }).toJS;

      onErrorFn = ((web.Event _) {
        xhr.removeEventListener('loadend', onLoadEndFn);
        xhr.removeEventListener('error', onErrorFn);
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      }).toJS;

      xhr.addEventListener('loadend', onLoadEndFn);
      xhr.addEventListener('error', onErrorFn);
      xhr.send(jsonEncode(body).toJS);
    } catch (_) {
      if (!completer.isCompleted) completer.complete(null);
    }
    return completer.future;
  }

  Future<void> _saveSession(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    final token = data['token']?.toString();
    if (token != null && token.isNotEmpty) {
      await prefs.setString('authToken', token);
      await prefs.setString('token', token);
    }
    if (data['user'] != null) {
      await prefs.setString('user', jsonEncode(data['user']));
    }
  }

  void _handleSubmit() async {
    setState(() => _errorMessage = null);

    if (_formKey.currentState == null || !_formKey.currentState!.validate()) {
      return;
    }

    final validationError = _validateForm();
    if (validationError != null) {
      setState(() => _errorMessage = validationError);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final res = await _postRegister({
        'firstName': _firstNameController.text.trim(),
        'lastName': _lastNameController.text.trim(),
        'nationalId': _nationalIdController.text.trim(),
        'registrationType': _registrationType,
        'address': _addressController.text.trim(),
        'phone': _phoneController.text.trim(),
        'email': _emailController.text.trim(),
        'password': _passwordController.text,
        'avatarUrl': _base64Image ?? '',
      });

      if (!mounted) return;

      if (res == null) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Cannot connect to server. Please make sure the backend is running.';
        });
        return;
      }

      dynamic data;
      try {
        data = jsonDecode(res.$2);
      } catch (_) {
        data = null;
      }

      if (res.$1 < 200 || res.$1 >= 300 || data is! Map<String, dynamic>) {
        final msg = data is Map ? data['message'] : null;
        final formatted = msg is List
            ? msg.join(', ')
            : (msg?.toString() ?? 'Failed to create account.');
        setState(() {
          _isLoading = false;
          _errorMessage = formatted;
        });
        return;
      }

      await _saveSession(data);
      if (!mounted) return;
      setState(() => _isLoading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Account created successfully! Welcome to EcoCycle.'),
        ),
      );

      if (widget.onRegisterSuccess != null) {
        widget.onRegisterSuccess!();
      } else {
        widget.onNavigateToLogin?.call();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Cannot connect to server. Please make sure the backend is running.';
      });
    }
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _nationalIdController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double screenWidth = MediaQuery.of(context).size.width;
    final bool isSmallScreen = screenWidth < 360;
    final checks = _getPasswordChecks(_passwordController.text);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.symmetric(
                  horizontal: isSmallScreen ? 14 : 20,
                  vertical: 20,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: Container(
                    padding: EdgeInsets.all(isSmallScreen ? 18 : 28),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'CREATE ACCOUNT',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0D5C46),
                              letterSpacing: 0.5,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 18),
                          if (_errorMessage != null &&
                              _errorMessage!.trim().isNotEmpty)
                            Container(
                              margin: const EdgeInsets.only(bottom: 16),
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFE4E6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _errorMessage!,
                                style: const TextStyle(
                                  color: Color(0xFFE11D48),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          Center(
                            child: GestureDetector(
                              onTap: _pickImage,
                              child: Column(
                                children: [
                                  Stack(
                                    children: [
                                      Container(
                                        width: 90,
                                        height: 90,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: const Color(0xFFE6F4EA),
                                          border: Border.all(
                                            color: const Color(0xFF0D5C46),
                                            width: 3,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withOpacity(
                                                0.06,
                                              ),
                                              blurRadius: 10,
                                              offset: const Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        child: ClipOval(
                                          child: _base64Image != null
                                              ? Image.memory(
                                                  base64Decode(
                                                    _base64Image!
                                                        .split(',')
                                                        .last,
                                                  ),
                                                  fit: BoxFit.cover,
                                                )
                                              : const Icon(
                                                  Icons.person_rounded,
                                                  size: 52,
                                                  color: Color(0xFF0D5C46),
                                                ),
                                        ),
                                      ),
                                      Positioned(
                                        bottom: 0,
                                        right: 0,
                                        child: Container(
                                          width: 28,
                                          height: 28,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0D5C46),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white,
                                              width: 2,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.add,
                                            color: Colors.white,
                                            size: 16,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Upload Profile Photo',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0D5C46),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              if (constraints.maxWidth > 380) {
                                return Row(
                                  children: [
                                    Expanded(
                                      child: _buildInputField(
                                        label: 'FIRST NAME',
                                        controller: _firstNameController,
                                        hintText: 'First name',
                                        prefixIcon: Icons.person_outline,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _buildInputField(
                                        label: 'LAST NAME',
                                        controller: _lastNameController,
                                        hintText: 'Last name',
                                        prefixIcon: Icons.person_outline,
                                      ),
                                    ),
                                  ],
                                );
                              }
                              return Column(
                                children: [
                                  _buildInputField(
                                    label: 'FIRST NAME',
                                    controller: _firstNameController,
                                    hintText: 'First name',
                                    prefixIcon: Icons.person_outline,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildInputField(
                                    label: 'LAST NAME',
                                    controller: _lastNameController,
                                    hintText: 'Last name',
                                    prefixIcon: Icons.person_outline,
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildInputField(
                            label: 'NATIONAL ID (14 DIGITS)',
                            controller: _nationalIdController,
                            hintText: 'Enter 14-digit National ID',
                            prefixIcon: Icons.badge_outlined,
                            keyboardType: TextInputType.number,
                            maxLength: 14,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                          ),
                          const SizedBox(height: 12),
                          _buildAccountTypeDropdown(),
                          const SizedBox(height: 12),
                          _buildInputField(
                            label: 'ADDRESS',
                            controller: _addressController,
                            hintText: 'Street, City, Governorate',
                            prefixIcon: Icons.home_outlined,
                          ),
                          const SizedBox(height: 12),
                          _buildInputField(
                            label: 'PHONE NUMBER',
                            controller: _phoneController,
                            hintText: '01xxxxxxxxx',
                            prefixIcon: Icons.phone_outlined,
                            keyboardType: TextInputType.phone,
                          ),
                          const SizedBox(height: 12),
                          _buildInputField(
                            label: 'EMAIL ADDRESS',
                            controller: _emailController,
                            hintText: 'example@email.com',
                            prefixIcon: Icons.email_outlined,
                            keyboardType: TextInputType.emailAddress,
                            validator: (val) {
                              final text = val ?? '';
                              if (text.trim().isEmpty) {
                                return 'Email is required';
                              }
                              if (!text.contains('@')) {
                                return 'Enter a valid email';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildInputField(
                            label: 'PASSWORD',
                            controller: _passwordController,
                            hintText: 'Create a strong password',
                            prefixIcon: Icons.lock_outline,
                            isPassword: true,
                            showPassword: _showPassword,
                            onChanged: (_) => setState(() {}),
                            onTogglePassword: () =>
                                setState(() => _showPassword = !_showPassword),
                          ),
                          if (_passwordController.text.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            _buildPasswordRules(checks),
                          ],
                          const SizedBox(height: 12),
                          _buildInputField(
                            label: 'CONFIRM PASSWORD',
                            controller: _confirmPasswordController,
                            hintText: 'Re-enter password',
                            prefixIcon: Icons.shield_outlined,
                            isPassword: true,
                            showPassword: _showConfirmPassword,
                            onTogglePassword: () => setState(
                              () =>
                                  _showConfirmPassword = !_showConfirmPassword,
                            ),
                          ),
                          const SizedBox(height: 22),
                          ElevatedButton(
                            onPressed: _isLoading ? null : _handleSubmit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0D5C46),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            child: _isLoading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    'CREATE ACCOUNT',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text(
                                'Already have an account? ',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              GestureDetector(
                                onTap: widget.onNavigateToLogin,
                                child: const Text(
                                  'Login here',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0D5C46),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountTypeDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'ACCOUNT TYPE',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFF334155),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 5),
        DropdownButtonFormField<String>(
          value: _registrationType,
          style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A)),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(
                color: Color(0xFF0D5C46),
                width: 1.5,
              ),
            ),
          ),
          items: const [
            DropdownMenuItem(
              value: 'personal',
              child: Text('Personal account'),
            ),
            DropdownMenuItem(
              value: 'delivery',
              child: Text('Delivery account'),
            ),
            DropdownMenuItem(
              value: 'business',
              child: Text('Business / Corporate account'),
            ),
          ],
          onChanged: (val) {
            if (val != null) {
              setState(() => _registrationType = val);
            }
          },
        ),
      ],
    );
  }

  Widget _buildPasswordRules(_PasswordChecks checks) {
    Widget ruleRow(bool ok, String text) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(
          children: [
            Icon(
              ok ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 14,
              color: ok ? const Color(0xFF0D5C46) : const Color(0xFF94A3B8),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: ok ? FontWeight.w600 : FontWeight.normal,
                  color: ok ? const Color(0xFF0D5C46) : const Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ruleRow(checks.minLength, 'At least 8 characters'),
          ruleRow(checks.hasUpper, 'One uppercase letter (A-Z)'),
          ruleRow(checks.hasLower, 'One lowercase letter (a-z)'),
          ruleRow(checks.hasNumber, 'One number (0-9)'),
          ruleRow(
            checks.hasSpecial,
            'One special character (@, #, \$, %, etc.)',
          ),
        ],
      ),
    );
  }

  Widget _buildInputField({
    required String label,
    required TextEditingController controller,
    required String hintText,
    required IconData prefixIcon,
    TextInputType keyboardType = TextInputType.text,
    int? maxLength,
    List<TextInputFormatter>? inputFormatters,
    bool isPassword = false,
    bool showPassword = false,
    VoidCallback? onTogglePassword,
    ValueChanged<String>? onChanged,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFF334155),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 5),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          obscureText: isPassword && !showPassword,
          maxLength: maxLength,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          validator:
              validator ??
              (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'This field is required';
                }
                return null;
              },
          decoration: InputDecoration(
            counterText: '',
            hintText: hintText,
            hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            prefixIcon: Icon(
              prefixIcon,
              color: const Color(0xFF0D5C46),
              size: 20,
            ),
            suffixIcon: isPassword
                ? IconButton(
                    icon: Icon(
                      showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: const Color(0xFF0D5C46),
                      size: 20,
                    ),
                    onPressed: onTogglePassword,
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(
                color: Color(0xFF0D5C46),
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
