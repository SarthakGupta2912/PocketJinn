// What is this file for?
// Short spoken names for well-known apps ("insta", "yt", "gpay"), so the
// inventory search finds them even when the spoken words differ from the
// real label. Values are preferred label text to look for; a value with
// dots is treated as an exact package name instead. User-taught aliases
// live in the inventory service's own JSON file, not here.

/// Built-in spoken alias (lowercase words) to the label or package to find.
const Map<String, String> builtInAppAliases = {
  'insta': 'Instagram',
  'ig': 'Instagram',
  'instagram': 'Instagram',
  'yt': 'YouTube',
  'you tube': 'YouTube',
  'yt music': 'YouTube Music',
  'wa': 'WhatsApp',
  'whats app': 'WhatsApp',
  'whatsapp': 'WhatsApp',
  'tg': 'Telegram',
  'gpay': 'Google Pay',
  'google pay': 'Google Pay',
  'phone pe': 'PhonePe',
  'phonepe': 'PhonePe',
  'paytm': 'Paytm',
  'fb': 'Facebook',
  'spotify': 'Spotify',
  'chrome': 'Chrome',
  'g maps': 'Google Maps',
  'gmap': 'com.google.android.apps.maps',
  'maps': 'Google Maps',
  'play store': 'Google Play Store',
  'pubg': 'Battlegrounds Mobile India',
};
