import 'package:flutter/material.dart';

/// Does something that can be taken back, without an "are you sure?" pop-up.
///
/// [hide] runs at once (the row leaves the list), and a bar says what happened with an
/// Undo button for five seconds. Undo calls [restore] and nothing reaches the server;
/// otherwise [commit] runs when the bar goes. If [commit] fails, [restore] puts the row
/// back and the bar says [failed].
///
/// Only for things that are safe to delay and to take back: never for money, never for
/// something other people are told about at once.
Future<void> undoable(
  BuildContext context, {
  required String message,
  required String undoLabel,
  required String failed,
  required VoidCallback hide,
  required VoidCallback restore,
  required Future<void> Function() commit,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  hide();
  messenger.hideCurrentSnackBar();
  final reason = await messenger
      .showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(label: undoLabel, onPressed: () {}),
      ))
      .closed;
  if (reason == SnackBarClosedReason.action) {
    restore();
    return;
  }
  try {
    await commit();
  } catch (_) {
    restore();
    messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}
