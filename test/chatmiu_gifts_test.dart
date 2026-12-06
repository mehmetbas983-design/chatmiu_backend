import 'package:flutter_test/flutter_test.dart';
import 'package:sohbet_app/chatmiu_gifts.dart';

void main() {
  test('Hediye kataloğu benzersiz kimlikler ve artan fiyatlar içerir', () {
    expect(chatmiuGifts.length, 120);
    expect(chatmiuGifts.map((gift) => gift.id).toSet(), hasLength(120));
    expect(chatmiuGifts.map((gift) => gift.name).toSet(), hasLength(120));
    final prices = chatmiuGifts.map((gift) => gift.price).toList();
    expect(prices, [...prices]..sort());
    expect(prices.first, 1);
    expect(prices.last, 2500);
  });
}
