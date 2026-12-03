import 'package:flutter/services.dart';

class PhoneFieldError implements Exception {
  final String message;
  const PhoneFieldError(this.message);
}

/// 10-digit Indian mobile. Strips +91, spaces, and a leading 0.
String normalizeIndianMobile(String phone, {bool required = true}) {
  final trimmed = phone.trim();
  if (trimmed.isEmpty) {
    if (required) {
      throw const PhoneFieldError('Enter a 10-digit mobile number');
    }
    return '';
  }
  var digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 12 && digits.startsWith('91')) {
    digits = digits.substring(digits.length - 10);
  }
  if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  if (!RegExp(r'^\d{10}$').hasMatch(digits)) {
    throw const PhoneFieldError('Enter a 10-digit mobile number');
  }
  return digits;
}

bool isTenDigitMobile(String phone) {
  try {
    return normalizeIndianMobile(phone).length == 10;
  } on PhoneFieldError {
    return false;
  }
}

/// Keeps a phone field to the 10-digit number however it arrives: typed, or pasted
/// as "+91 98765 43210", "098765 43210" or "91-9876543210". Extra digits are refused.
class IndianMobileFormatter extends TextInputFormatter {
  const IndianMobileFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 10) {
      final rest = digits.replaceFirst(RegExp(r'^0+'), '');
      if (rest.length == 10) {
        digits = rest;
      } else if (rest.length == 12 && rest.startsWith('91')) {
        digits = rest.substring(2);
      } else {
        return oldValue;
      }
    }
    if (digits == newValue.text) return newValue;
    return TextEditingValue(text: digits, selection: TextSelection.collapsed(offset: digits.length));
  }
}
