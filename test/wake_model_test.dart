// What is this file for?
// Guards the bundled wake-word model files and the "Hey Jinn" keyword tokens,
// so a renamed file or a wrong token is caught before a device test.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/core/wake_constants.dart';
import 'package:pocket_jinn/core/wake_keywords.dart';

void main() {
  test('every bundled wake model file has its verified size', () {
    for (var index = 0; index < wakeModelFileNames.length; index++) {
      final file = File('assets/wake_model/${wakeModelFileNames[index]}');
      expect(file.existsSync(), isTrue, reason: wakeModelFileNames[index]);
      expect(
        file.lengthSync(),
        wakeModelFileSizes[index],
        reason: wakeModelFileNames[index],
      );
    }
  });

  test('every "Hey Jinn" token exists in the model vocabulary', () {
    final lines = File('assets/wake_model/tokens.txt').readAsLinesSync();
    final vocabulary = <String>{};
    for (final line in lines) {
      final trimmed = line.trimRight();
      if (trimmed.isEmpty) continue;
      final space = trimmed.lastIndexOf(' ');
      vocabulary.add(trimmed.substring(0, space));
    }
    expect(wakeKeywordTokens.startsWith('\u2581'), isTrue);
    for (final token in wakeKeywordTokens.split(' ')) {
      expect(vocabulary, contains(token), reason: token);
    }
  });

  test(
    'every wake variant token and the solo name exist in the vocabulary',
    () {
      final lines = File('assets/wake_model/tokens.txt').readAsLinesSync();
      final vocabulary = <String>{};
      for (final line in lines) {
        final trimmed = line.trimRight();
        if (trimmed.isEmpty) continue;
        final space = trimmed.lastIndexOf(' ');
        vocabulary.add(trimmed.substring(0, space));
      }
      for (final entry in wakeVariantTokens.entries) {
        for (final tokenLine in entry.value) {
          for (final token in tokenLine.split(' ')) {
            expect(vocabulary, contains(token), reason: '${entry.key}: $token');
          }
        }
      }
      for (final token in wakeSoloJinnTokens.split(' ')) {
        expect(vocabulary, contains(token), reason: 'solo jinn: $token');
      }
    },
  );

  test('keyword lines include pronunciations and a stricter solo name', () {
    final lines = buildWakeKeywordLines('Hey Jinn', WakeSensitivity.medium);
    final joined = lines.join('\n');
    expect(joined, contains('▁HE Y ▁G EN')); // hey gen
    expect(joined, contains('▁HA Y ▁ J IN N')); // hay jinn
    final solo = lines.last;
    expect(solo, startsWith('$wakeSoloJinnTokens :'));
    // The solo line is deliberately less eager than a full wake phrase.
    expect(solo, contains('#0.35')); // medium threshold 0.20 + 0.15
    expect(lines.first, contains('#0.2'));
  });

  test('every wake name has keyword lines at every sensitivity', () {
    for (final name in wakeNameOptions) {
      for (final sensitivity in WakeSensitivity.values) {
        expect(
          buildWakeKeywordLines(name, sensitivity),
          isNotEmpty,
          reason: '$name at $sensitivity',
        );
      }
    }
  });
}
