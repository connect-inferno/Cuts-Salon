/// What went wrong and what to do about it, in plain words, from an error's
/// own text. Text it doesn't know comes back as it was, tidied.
String plainError(String message) {
  final m = message.replaceAll('Exception: ', '').trim();
  final code = RegExp(r'\[[\w-]+/([\w-]+)\].*', dotAll: true).firstMatch(m);
  if (code == null) return m;
  final fix = switch (code.group(1)) {
    'permission-denied' => "This account isn't allowed to do that. Ask the owner, or sign out and in again.",
    'unavailable' || 'network-request-failed' || 'deadline-exceeded' =>
      'No internet right now. Check the connection and try again.',
    'not-found' => "It isn't there any more. Pull down to refresh and try again.",
    'unauthenticated' || 'user-token-expired' => 'You have been signed out. Sign in again.',
    'resource-exhausted' => 'Too much at once. Wait a minute and try again.',
    'aborted' => 'Someone else changed it at the same moment. Try again.',
    _ => 'Something went wrong. Try again, and tell us from Help & support if it keeps happening.',
  };
  return '${m.substring(0, code.start)}$fix'.trim();
}
