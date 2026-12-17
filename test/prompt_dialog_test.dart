// What is this file for?
// Checks that the ask-for-text dialog closes cleanly (Cancel and OK) and
// keeps its text controllers alive until the closing animation is done.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_jinn/widgets/app_prompt_dialog.dart';

void main() {
  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  showDialog<Map<String, String>>(
                    context: context,
                    builder: (_) => const AppPromptDialog(
                      title: 'Teach Jinn',
                      message: 'What name should I use?',
                      fields: [AppPromptField(key: 'value', hint: 'Name')],
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Cancel closes the text dialog without framework errors', (
    tester,
  ) async {
    await openDialog(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Teach Jinn'), findsNothing);
  });

  testWidgets('OK closes the text dialog without framework errors', (
    tester,
  ) async {
    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'amount');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Teach Jinn'), findsNothing);
  });
}
