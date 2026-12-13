// What is this file for?
// Holds the words used by the Stage 3B Settings screen in one simple place.

/// Title of the Settings screen.
const String settingsTitle = 'Settings';

/// Label for the speech engine choice.
const String settingsEngineLabel = 'Speech engine';

/// Label for the language hint choice.
const String settingsLanguageLabel = 'Language hint';

/// Explanation shown under the language choice.
const String settingsLanguageNote =
    'Qwen3-ASR detects the language by itself. This choice only helps names '
    'and Android recognition.';

/// Title of the name teaching card.
const String settingsTeachNameTitle = 'Teach a name';

/// Explanation shown under the name teaching card.
const String settingsTeachNameNote =
    'Pick a contact, then say the name twice. The two transcripts are saved '
    'as extra names for that contact.';

/// Label for the name teaching button.
const String settingsTeachButton = 'Teach this name';

/// Button shown to refresh engine availability.
const String settingsCheckButton = 'Check availability';

/// Message shown when Android offline speech is unavailable.
const String settingsAndroidUnavailable =
    'Android offline speech data is not installed on this device.';

/// Label for the automatic pause choice.
const String settingsEndpointLabel = 'Pause before sending';

/// Explanation shown under the automatic pause choice.
const String settingsEndpointNote =
    'After you finish speaking, Pocket Jinn waits this long of quiet, then '
    'sends your command. Live words and your voice reset the wait.';

/// Title of the always-on help card.
const String settingsAlwaysOnTitle = 'Keep listening';

/// Explanation shown on the always-on help card.
const String settingsAlwaysOnNote =
    'Android may stop the listener after a swipe-away, a restart or battery '
    'saving. Open this help to allow background running.';

/// Button that opens the always-on help screen.
const String settingsAlwaysOnButton = 'Open always-on help';
