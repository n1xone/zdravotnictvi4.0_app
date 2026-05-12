import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/main.dart';

void main() {
  testWidgets('chat sends a message and shows a response', (tester) async {
    await tester.pumpWidget(const NisAiAgentApp());

    expect(find.text('Chat with NIS AI Agent'), findsOneWidget);
    expect(find.text('Patient symptoms'), findsNothing);
    expect(find.text('Lab results'), findsNothing);

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();

    expect(find.text('hello'), findsWidgets);
    expect(find.text('Demo AI response: "hello"'), findsOneWidget);
  });

  testWidgets('chat can be renamed from the history menu', (tester) async {
    await tester.pumpWidget(const NisAiAgentApp());

    await tester.enterText(find.byType(TextField), 'first title');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'Renamed chat');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Renamed chat'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact layout opens chat history drawer', (tester) async {
    tester.view.physicalSize = const Size(430, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const NisAiAgentApp());

    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    expect(find.text('Chat history'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
