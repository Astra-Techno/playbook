import 'dart:async';
import 'package:flutter/material.dart';

enum ToastType { success, error, info, warning }

class ToastItem {
  final String message;
  final ToastType type;
  final String id;

  /// Optional button on the toast, e.g. "Select".
  final String? actionLabel;
  final VoidCallback? onAction;

  ToastItem({required this.message, required this.type, this.actionLabel, this.onAction})
      : id = DateTime.now().millisecondsSinceEpoch.toString();
}

class ToastProvider extends ChangeNotifier {
  final List<ToastItem> _toasts = [];
  List<ToastItem> get toasts => List.unmodifiable(_toasts);

  void show(String message, {ToastType type = ToastType.info, String? actionLabel, VoidCallback? onAction}) {
    // The API interceptor and the calling screen often report the same failure.
    if (_toasts.any((t) => t.message == message && t.type == type)) return;
    final toast = ToastItem(message: message, type: type, actionLabel: actionLabel, onAction: onAction);
    _toasts.add(toast);
    notifyListeners();

    // A toast with a button stays a little longer so there is time to tap it.
    Timer(Duration(milliseconds: onAction == null ? 3500 : 6000), () {
      _toasts.removeWhere((t) => t.id == toast.id);
      notifyListeners();
    });
  }

  void success(String message) => show(message, type: ToastType.success);
  void error(String message) => show(message, type: ToastType.error);
  void warning(String message) => show(message, type: ToastType.warning);
  void info(String message) => show(message, type: ToastType.info);

  void dismiss(String id) {
    _toasts.removeWhere((t) => t.id == id);
    notifyListeners();
  }
}
