// What is this file for?
// Keeps the Stage 3B speech model details and voice messages together, so the
// main constants file stays short and easy to scan.

/// Text on the microphone button while it is recording.
const String voiceStopButtonLabel = 'Stop listening';

/// Folder under app support storage that holds the offline speech model.
const String voiceModelFolderName = 'qwen3_asr_0_6b_int8';

/// Base URL for the Qwen3-ASR int8 model files, verified in the sherpa-onnx docs.
const String voiceModelBaseUrl =
    'https://huggingface.co/csukuangfj2/'
    'sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25/resolve/main';

/// Silero VAD model URL, verified from the sherpa-onnx asr-models release.
const String voiceVadUrl =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
    'asr-models/silero_vad.onnx';

/// The model files, including the three tokenizer files in their subfolder.
const List<String> voiceModelFileNames = [
  'conv_frontend.onnx',
  'encoder.int8.onnx',
  'decoder.int8.onnx',
  'tokenizer/merges.txt',
  'tokenizer/tokenizer_config.json',
  'tokenizer/vocab.json',
];

/// Name of the voice activity detection model file.
const String voiceVadFileName = 'silero_vad.onnx';

/// Sample rate the speech model expects.
const int voiceSampleRate = 16000;

/// Seconds of audio kept while waiting for the user to stop talking.
const double voiceVadBufferSeconds = 30;

/// Maximum length of one voice command before recording stops itself.
const Duration voiceMaxListeningDuration = Duration(seconds: 30);

/// How long to wait for the first word after a wake. When nothing is said the
/// microphone closes quickly and the wake word starts listening again.
const Duration voiceNoSpeechTimeout = Duration(seconds: 4);

/// How long one wake-started conversation may stay open. Saying a goodbye
/// word ends it sooner; this is only the safety stop for a forgotten session.
const Duration voiceConversationMaxDuration = Duration(minutes: 10);

/// Silent listens in a row allowed inside a conversation before it closes.
/// The second silence asks "are you still there?" first.
const int voiceConversationMaxEmptyTurns = 3;

/// Shown while a wake-started conversation is listening for the next turn.
const String voiceConversationHint =
    'Listening... speak your command, or say "bye" to stop.';

/// Spoken when a conversation hears silence twice in a row.
const String voiceStillTherePrompt = 'Are you still there?';

/// Spoken when a conversation closes without a goodbye word.
const String voiceConversationClosingPrompt =
    'I will stop listening for now. Say Hey Jinn when you need me.';

/// Shown after a conversation closes, back at the one-shot hints.
const String voiceConversationEndedMessage =
    'Conversation ended. Say "Hey Jinn" when you need me again.';

/// Pause after speaking before the command is sent automatically. This is the
/// fast endpoint borrowed from the reference app: once real speech has been
/// heard, that much quiet ends the recording with no extra tap.
const Duration voiceEndpointSilenceDefault = Duration(milliseconds: 1000);

/// The pause choices shown in Settings, shortest first.
const List<Duration> voiceEndpointSilenceOptions = [
  Duration(milliseconds: 700),
  Duration(milliseconds: 1000),
  Duration(milliseconds: 1600),
];

/// Labels for [voiceEndpointSilenceOptions], in the same order.
const List<String> voiceEndpointSilenceLabels = [
  'Fast - pause 0.7s',
  'Balanced - pause 1s',
  'Relaxed - pause 1.6s',
];

/// Window RMS at or above this counts as real speech energy. It matches the
/// reference app's amplitude threshold and the quietest speech frames Pocket
/// Jinn has measured, so normal voices arm the endpoint but room tone does not.
const double voiceEndpointSpeechRms = 0.02;

/// Window RMS at or above this counts as speech continuing. It sits below the
/// speech level, so soft word endings and breaths reset the pause countdown.
const double voiceEndpointSilenceRms = 0.008;

/// How far above the measured room noise a window must be to count as speech.
const double voiceEndpointNoiseMultiplier = 3;

/// Loud sound needed (by energy or live words) before the pause countdown is
/// armed. One click or a door slam alone can never end a command.
const Duration voiceEndpointMinSpeech = Duration(milliseconds: 250);

/// Reference RMS shown as a full microphone level in the interface.
const double voiceEndpointLevelReference = 0.08;

/// Audio kept before the first detected speech, so the detector can never
/// clip the first word when it trims the recording.
const Duration voiceTrimPreRoll = Duration(milliseconds: 350);

/// Audio kept after the last detected speech when a recording is trimmed.
const Duration voiceTrimTail = Duration(milliseconds: 200);

/// How often a stalled microphone stream is checked for a finished command.
const Duration voiceEndpointWatchdogInterval = Duration(milliseconds: 100);

/// Endpoint levels for the Android recognizer, whose RMS is reported on a
/// 0 to 1 scale mapped from its -2 to 10 dB range, not as PCM.
const double androidEndpointSpeechLevel = 0.30;
const double androidEndpointSilenceLevel = 0.18;
const double androidEndpointNoiseMultiplier = 1.6;
const double androidEndpointLevelReference = 0.8;

/// Quietest average volume of a detected segment treated as real speech.
const double voiceMinSpeechLevel = 0.01;

/// Quietest single peak accepted when the user stops the microphone by hand.
const double voiceMinSpeechPeak = 0.05;

/// Engine names shown in Settings.
const String sherpaEngineName = 'Sherpa offline (Qwen3-ASR)';
const String androidEngineName = 'Android offline recognizer';

/// The language choices shown in Settings. The model auto-detects by itself.
const List<String> speechLanguages = [
  'Auto',
  'Hindi (hi)',
  'English (en)',
  'Chinese (zh)',
  'Cantonese (yue)',
  'Arabic (ar)',
  'German (de)',
  'French (fr)',
  'Spanish (es)',
  'Portuguese (pt)',
  'Indonesian (id)',
  'Italian (it)',
  'Korean (ko)',
  'Russian (ru)',
  'Thai (th)',
  'Vietnamese (vi)',
  'Japanese (ja)',
  'Turkish (tr)',
  'Malay (ms)',
  'Dutch (nl)',
  'Swedish (sv)',
  'Danish (da)',
  'Finnish (fi)',
  'Polish (pl)',
  'Czech (cs)',
  'Filipino (fil)',
  'Persian (fa)',
  'Greek (el)',
  'Hungarian (hu)',
  'Macedonian (mk)',
  'Romanian (ro)',
];

/// Shown while the offline voice model downloads or loads.
const String voicePreparingMessage = 'Preparing offline voice...';

/// Shown while the microphone is listening for speech.
const String voiceListeningHint =
    'Listening... pause when done, or tap Stop to send now.';

/// Shown when a pause is building towards sending the command automatically.
const String voiceSendingSoonMessage =
    'Pause detected - sending soon. Tap the mic to send now.';

/// Screen-reader label for the live microphone level bar.
const String voiceLevelSemanticsLabel = 'Microphone level';

/// Shown while the recorded speech is being turned into text.
const String voiceFinishingMessage = 'Understanding your speech...';

/// Shown while the model files download, before the percentage.
const String voiceDownloadingMessage = 'Downloading the offline voice';

/// Shown when the user speaks before preparing the offline brain.
const String voiceBrainNotReadyMessage =
    'Prepare the offline brain first, then speak a command.';

/// Shown when the user denies the microphone permission.
const String voicePermissionDeniedMessage =
    'Microphone permission is needed for voice commands.';

/// Shown when the microphone heard no speech.
const String voiceNoSpeechMessage = 'I did not catch that. Please try again.';

/// Shown when the offline voice model cannot start.
const String voiceUnavailableMessage = 'Offline voice is not ready.';
