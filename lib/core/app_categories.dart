// What is this file for?
// Gives every installed app one friendly category. Android's own
// ApplicationInfo.category wins when an app declares one; otherwise a
// small keyword/package map below decides. This is the one easy-to-edit
// file for category rules — no other place guesses a category.

/// One friendly category choice, with the words and packages that mean it.
class AppCategoryRule {
  const AppCategoryRule(
    this.key,
    this.label, {
    this.keywords = const [],
    this.packages = const [],
  });

  /// Stable key used in tools and settings (music, maps, …).
  final String key;

  /// Words shown to the user.
  final String label;

  /// Lowercase words that suggest this category in a label or package.
  final List<String> keywords;

  /// Exact package names that always mean this category.
  final List<String> packages;
}

/// Category rules in priority order: the first match wins, so keep the
/// specific buckets (banking, browser) before broad ones (social, tools).
const List<AppCategoryRule> appCategoryRules = [
  AppCategoryRule(
    'banking',
    'Banking',
    keywords: [
      'bank',
      'paytm',
      'phonepe',
      'gpay',
      'google pay',
      'upi',
      'wallet',
    ],
    packages: ['com.google.android.apps.nbu.paisa.user'],
  ),
  AppCategoryRule(
    'music',
    'Music',
    keywords: [
      'music',
      'spotify',
      'song',
      'audio',
      'radio',
      'soundcloud',
      'wynk',
      'gaana',
      'jiosaavn',
    ],
    packages: [
      'com.spotify.music',
      'com.google.android.apps.youtube.music',
      'com.google.android.music',
    ],
  ),
  AppCategoryRule(
    'video',
    'Video',
    keywords: [
      'video',
      'youtube',
      'stream',
      'netflix',
      'hotstar',
      'prime video',
      'ott',
    ],
    packages: ['com.google.android.youtube', 'com.netflix.mediaclient'],
  ),
  AppCategoryRule(
    'browser',
    'Browser',
    keywords: ['browser', 'chrome', 'firefox', 'opera', 'brave'],
    packages: ['com.android.chrome', 'org.mozilla.firefox'],
  ),
  AppCategoryRule(
    'maps',
    'Maps',
    keywords: ['map', 'navigation', 'gps'],
    packages: ['com.google.android.apps.maps'],
  ),
  AppCategoryRule(
    'shopping',
    'Shopping',
    keywords: ['shop', 'amazon', 'flipkart', 'myntra', 'store', 'shopping'],
    packages: ['in.amazon.mShop.android.shopping', 'com.flipkart.android'],
  ),
  AppCategoryRule(
    'messages',
    'Messages',
    keywords: ['message', 'messaging', 'sms', 'chat'],
    packages: [
      'com.google.android.apps.messaging',
      'com.samsung.android.messaging',
    ],
  ),
  AppCategoryRule(
    'social',
    'Social',
    keywords: [
      'whatsapp',
      'telegram',
      'instagram',
      'facebook',
      'twitter',
      'social',
      'snapchat',
      'linkedin',
    ],
    packages: [
      'com.whatsapp',
      'com.whatsapp.w4b',
      'org.telegram.messenger',
      'com.instagram.android',
    ],
  ),
  AppCategoryRule(
    'mail',
    'Mail',
    keywords: ['mail', 'gmail', 'outlook', 'inbox'],
    packages: ['com.google.android.gm'],
  ),
  AppCategoryRule(
    'camera',
    'Camera & photos',
    keywords: ['camera', 'photo', 'gallery'],
    packages: [
      'com.android.camera2',
      'com.google.android.GoogleCamera',
      'com.sec.android.gallery3d',
      'com.google.android.apps.photos',
    ],
  ),
  AppCategoryRule(
    'games',
    'Games',
    keywords: ['game', 'pubg', 'freefire', 'candy', 'racing', 'battle'],
  ),
  AppCategoryRule('news', 'News', keywords: ['news', 'newspaper', 'headline']),
  AppCategoryRule(
    'productivity',
    'Productivity',
    keywords: [
      'note',
      'office',
      'document',
      'drive',
      'calendar',
      'task',
      'clock',
    ],
  ),
];

/// Label for a category key, or the generic "Other apps" label.
String appCategoryLabel(String key) {
  for (final rule in appCategoryRules) {
    if (rule.key == key) return rule.label;
  }
  return 'Other apps';
}

/// Android ApplicationInfo category values mapped to our keys.
/// Values are the documented constants (GAME=0, AUDIO=1, VIDEO=2,
/// IMAGE=3, SOCIAL=4, NEWS=5, MAPS=6, PRODUCTIVITY=7); -1 is undefined.
const Map<int, String> _nativeCategoryKeys = {
  0: 'games',
  1: 'music',
  2: 'video',
  3: 'camera',
  4: 'social',
  5: 'news',
  6: 'maps',
  7: 'productivity',
};

/// Picks the friendly category for one app: the declared Android category
/// when present, then exact packages, then label/package keywords.
String appCategoryKeyFor({
  required String label,
  required String packageName,
  required int nativeCategory,
}) {
  final declared = _nativeCategoryKeys[nativeCategory];
  if (declared != null) return declared;
  for (final rule in appCategoryRules) {
    if (rule.packages.contains(packageName)) return rule.key;
  }
  final haystack = '${label.toLowerCase()} ${packageName.toLowerCase()}';
  for (final rule in appCategoryRules) {
    for (final keyword in rule.keywords) {
      if (haystack.contains(keyword)) return rule.key;
    }
  }
  return 'other';
}

/// Every category key the UI may offer, plus the fallback bucket.
const List<String> appCategoryKeys = [
  'music',
  'video',
  'social',
  'messages',
  'maps',
  'browser',
  'mail',
  'camera',
  'shopping',
  'banking',
  'games',
  'news',
  'productivity',
  'other',
];
