/// Android shows one permission box at a time. An ask made while another box is open fails at once
/// (geolocator: "a request for permissions is already running"), so on first launch the business app
/// asked for notifications and never for location. Every permission ask in both apps goes through
/// [askInTurn], so each box waits for the one before it to close.
Future<void> _last = Future<void>.value();

Future<T> askInTurn<T>(Future<T> Function() ask) {
  final next = _last.then((_) => ask());
  // A failed ask must not stop the next one.
  _last = next.then<void>((_) {}, onError: (Object _) {});
  return next;
}
