import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/blocked_users_page.dart';
import 'package:sohbet_app/chat_page.dart';
import 'package:sohbet_app/demo_block_list.dart';

class _TestAccountBlockList implements DemoBlockList {
  final _blocked = <DemoContact>{};
  final _changes = StreamController<Set<DemoContact>>.broadcast();

  @override
  Stream<Set<DemoContact>> watch() async* {
    yield Set.of(_blocked);
    yield* _changes.stream;
  }

  @override
  Future<void> setBlocked(DemoContact contact, {required bool blocked}) async {
    if (blocked) {
      _blocked.add(contact);
    } else {
      _blocked.remove(contact);
    }
    _changes.add(Set.of(_blocked));
  }

  Future<void> dispose() => _changes.close();
}

void main() {
  testWidgets('Engelleme ve engeli kaldırma hesaba özeldir', (tester) async {
    final first = _TestAccountBlockList();
    final second = _TestAccountBlockList();
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    Future<void> open(_TestAccountBlockList account) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BlockedUsersPage(key: ObjectKey(account), blockList: account),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(first);
    expect(find.text('Engellenen kullanıcı bulunmuyor.'), findsOneWidget);
    expect(find.text('Deniz'), findsNothing);
    expect(find.text('Örnek test kullanıcıları'), findsNothing);
    expect(find.text('Engelle'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: MessagePage(contact: DemoContact.deniz, blockList: first),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Diğer Seçenekler'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profili Görüntüle'));
    await tester.pumpAndSettle();
    expect(find.text('Örnek profil'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Engelle'));
    await tester.pumpAndSettle();
    expect(find.text('Engellendi'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    await open(second);
    expect(find.text('Deniz'), findsNothing);
    await open(first);
    expect(find.text('Deniz'), findsOneWidget);
    expect(find.text('Ece'), findsNothing);
    expect(find.text('Mert'), findsNothing);
    expect(find.byType(ListTile), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Engeli Kaldır'));
    await tester.pumpAndSettle();
    expect(find.text('Deniz'), findsNothing);
    expect(find.text('Engellenen kullanıcı bulunmuyor.'), findsOneWidget);
  });

  testWidgets('Engel açık sohbetin mesaj alanını kapatır', (tester) async {
    final account = _TestAccountBlockList();
    addTearDown(account.dispose);
    await account.setBlocked(DemoContact.deniz, blocked: true);

    await tester.pumpWidget(
      MaterialApp(
        home: MessagePage(contact: DemoContact.deniz, blockList: account),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bu kullanıcıya mesaj gönderemezsiniz.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.send_rounded), findsNothing);

    await account.setBlocked(DemoContact.deniz, blocked: false);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Örnek mesaj');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Örnek mesaj'), findsOneWidget);

    await tester.tap(find.byTooltip('Diğer Seçenekler'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();
    expect(find.text('Bu kullanıcıya mesaj gönderemezsiniz.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.send_rounded), findsNothing);
  });
}
