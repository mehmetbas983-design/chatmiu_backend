import 'package:flutter_test/flutter_test.dart';
import 'package:sohbet_app/chatmiu_environment.dart';

void main() {
  test('Yerel Firebase ayarları varsayılan olarak korunur', () {
    expect(ChatmiuEnvironment.options().projectId, anyOf('demo-sohbet-app', 'chatmiu'));
  });

  test('Eşleşme yalnızca kalıcı HTTPS girişini kullanır', () {
    final parse = ChatmiuEnvironment.parseCloudMatchOrigin;
    expect(parse('https://api.example.com/').toString(), 'https://api.example.com');
    const function = 'https://europe-west3-chatmiu.cloudfunctions.net/chatmiuMatch';
    expect(parse(function).toString(), function);
    expect(parse(''), isNull);
    expect(parse('https://temporary.trycloudflare.com'), isNull);
    expect(parse('http://api.example.com'), isNull);
    expect(parse('https://user@europe-west3-chatmiu.cloudfunctions.net/chatmiuMatch'), isNull);
  });

  test('Bulut adresi güvenli bir kaynak olmalıdır', () {
    final good = ChatmiuEnvironment.secureOrigin('https://api.example.invalid/', 'https');
    expect(good?.origin, 'https://api.example.invalid');
    for (final bad in [
      'http://api.example.invalid', 'https://127.0.0.1',
      'https://user@api.example.invalid', 'https://api.example.invalid/other',
      'https://api.example.invalid?x=1',
    ]) {
      expect(ChatmiuEnvironment.secureOrigin(bad, 'https'), isNull);
    }
  });
}
