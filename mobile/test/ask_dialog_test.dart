import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam/main.dart';

void main() {
  testWidgets('ask dialog keeps its controller alive through dismissal', (
    tester,
  ) async {
    String? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await ask(context, 'URL del backend', '');
                  },
                  child: const Text('Abrir'),
                ),
              ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'http://127.0.0.1:8080');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(result, 'http://127.0.0.1:8080');
    expect(tester.takeException(), isNull);
  });
}
