/// The short notice a client gets when the salon takes their details - what
/// is kept, why, and their rights (DPDP Act 2023, s.5). Shown on Add client
/// and sent to the client on WhatsApp from there.
String privacyNoticeText(String salonName) =>
    '$salonName keeps your name, phone number and visit history (and your '
    'birthday, notes, reminder days and email if you give them) to make your bills, keep '
    'your service record and, only if you agree, send you WhatsApp messages. '
    "We don't sell or share them. You can ask us any time for a copy of your "
    'details, to correct them, to stop WhatsApp messages, or to delete them.';
