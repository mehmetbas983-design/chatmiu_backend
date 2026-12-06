import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/demo_presence.dart';
import 'package:sohbet_app/live_demo_chat_store.dart';

Finder presenceLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is Tooltip && widget.message == label,
);

void main() {
  test('Chrome odak kaybı açık oturumu kapatmaz', () {
    for (final state in [
      AppLifecycleState.resumed,
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      expect(demoPresenceRunsIn(state, isWeb: true), isTrue);
    }
    expect(demoPresenceRunsIn(AppLifecycleState.detached, isWeb: true), isFalse);
    expect(demoPresenceRunsIn(AppLifecycleState.hidden, isWeb: false), isFalse);
    expect(demoPresenceRunsIn(AppLifecycleState.paused, isWeb: false), isFalse);
    expect(demoPresenceRunsIn(AppLifecycleState.resumed, isWeb: false), isTrue);
  });

  testWidgets('Durum anlık güncellenir ve bağlantı kesilince süresi dolar', (
    tester,
  ) async {
    final seen = StreamController<List<DateTime>?>(sync: true);
    addTearDown(seen.close);
    var now = DateTime.utc(2026, 1, 1);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DemoPresenceDot(watch: () => seen.stream, now: () => now),
      ),
    ));
    seen.add([]);
    await tester.pump();
    expect(presenceLabel('Çevrim dışı'), findsOneWidget);

    const halfSecond = Duration(milliseconds: 500);
    now = now.add(halfSecond);
    await tester.pump(halfSecond);
    seen.add([now]);
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsOneWidget);

    final beforeExpiry = demoPresenceLifetime - const Duration(milliseconds: 1);
    now = now.add(beforeExpiry);
    await tester.pump(beforeExpiry);
    expect(presenceLabel('Çevrim içi'), findsOneWidget);
    now = now.add(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(presenceLabel('Çevrim dışı'), findsOneWidget);

    seen.add([now]);
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsOneWidget);

    seen.add([]);
    await tester.pump();
    expect(presenceLabel('Çevrim dışı'), findsOneWidget);
  });

  testWidgets('Pencere tekrar görünür olduğunda süresi geçmiş kayıt gri olur', (
    tester,
  ) async {
    final seen = StreamController<List<DateTime>?>(sync: true);
    addTearDown(seen.close);
    var now = DateTime.utc(2026, 1, 1);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DemoPresenceDot(watch: () => seen.stream, now: () => now),
      ),
    ));
    seen.add([now]);
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    now = now.add(const Duration(seconds: 90));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(presenceLabel('Çevrim dışı'), findsOneWidget);
    seen.add([now]);
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsOneWidget);
  });

  testWidgets('Gizli veya sunucudan doğrulanamayan durumun noktası görünmez', (
    tester,
  ) async {
    final first = StreamController<List<DateTime>?>(sync: true);
    final second = StreamController<List<DateTime>?>(sync: true);
    addTearDown(first.close);
    addTearDown(second.close);
    var now = DateTime.utc(2026, 1, 1);
    var subscriptions = 0;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DemoPresenceDot(
          watch: () => subscriptions++ == 0 ? first.stream : second.stream,
          now: () => now,
        ),
      ),
    ));
    first.add([now]);
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsOneWidget);

    first.addError(StateError('permission-denied'));
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsNothing);
    expect(presenceLabel('Çevrim dışı'), findsNothing);

    now = now.add(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 10));
    expect(subscriptions, 2);
    second.add([now]);
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsOneWidget);
    second.add(null);
    await tester.pump();
    expect(presenceLabel('Çevrim içi'), findsNothing);
    expect(presenceLabel('Çevrim dışı'), findsNothing);
  });
}
