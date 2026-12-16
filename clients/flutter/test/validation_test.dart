import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:np4_client/app/connect_screen.dart';

void main() {
  testWidgets('connect screen rejects a malformed bootstrap address',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const ConnectScreen(),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byType(TextField).first,
      'not-a-multiaddr',
    );
    await tester.tap(find.text('进入匿名网络'));
    await tester.pump();

    expect(find.textContaining('multiaddr 形如'), findsOneWidget);
  });

  testWidgets('connect screen rejects non-positive hop counts', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const ConnectScreen(),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byType(TextField).first,
      '/ip4/127.0.0.1/tcp/4000/p2p/12D3KooWtest',
    );
    await tester.enterText(find.byType(TextField).at(1), '0');
    await tester.tap(find.text('进入匿名网络'));
    await tester.pump();

    expect(find.textContaining('跳数必须'), findsOneWidget);
  });
}
