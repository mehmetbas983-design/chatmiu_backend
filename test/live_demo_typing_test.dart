import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/live_demo_typing.dart';

void main() {
  testWidgets('Her tuş süreyi yeniler ve son tuştan üç saniye sonra temizlenir', (
    tester,
  ) async {
    final writes = <bool>[];
    final session = LiveDemoTypingSession((typing) async => writes.add(typing));

    session.changed('T');
    await tester.pump(const Duration(seconds: 2));
    session.changed('Te');
    await tester.pump(const Duration(milliseconds: 2999));
    expect(writes, [true, true]);
    await tester.pump(const Duration(milliseconds: 1));
    expect(writes, [true, true, false]);
  });

  testWidgets('Gönderme veya sohbetten çıkma etkin durumu hemen temizler', (
    tester,
  ) async {
    final writes = <bool>[];
    final session = LiveDemoTypingSession((typing) async => writes.add(typing));

    session.changed('Bir mesaj');
    session.stop();
    expect(writes, [true, false]);
    await tester.pump(liveDemoTypingLifetime);
    expect(writes, [true, false]);

    session.changed('Sonra başka bir mesaj');
    session.stop();
    expect(writes, [true, false, true, false]);
  });

  testWidgets('Gelen yazıyor durumu yenilemeden görünür ve kaybolur', (
    tester,
  ) async {
    final activity = StreamController<DateTime?>(sync: true);
    addTearDown(activity.close);
    var now = DateTime.utc(2026, 1, 1);
    final label = find.text('Yazıyor...');

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LiveDemoTypingIndicator(watch: () => activity.stream, now: () => now),
      ),
    ));
    expect(label, findsNothing);

    activity.add(now);
    await tester.pump();
    expect(label, findsOneWidget);

    now = now.add(liveDemoTypingLifetime);
    await tester.pump(liveDemoTypingLifetime);
    expect(label, findsNothing);

    activity.add(now);
    await tester.pump();
    expect(label, findsOneWidget);
    activity.add(null);
    await tester.pump();
    expect(label, findsNothing);
  });
}
