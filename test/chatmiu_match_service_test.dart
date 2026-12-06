import 'package:flutter_test/flutter_test.dart';
import 'package:sohbet_app/chatmiu_match_service.dart';

void main() {
  test('HTTPS erişim ve hizmet hatalarında proxy içeriği gösterilmez', () {
    for (final status in [401, 403, 502]) {
      expect(
        () => MatchService.decodeResponse(status, 'proxy details'),
        throwsA(isA<MatchServiceError>().having(
          (error) => error.message, 'message', isNot(contains('proxy details')),
        )),
      );
    }
  });

  test('Eksik eşleşme izni doğrulanmış sunucu koduyla açıklanır', () {
    expect(
      () => MatchService.decodeResponse(403, '{"error":"match-access-required"}'),
      throwsA(isA<MatchServiceError>().having(
        (error) => error.message, 'message', contains('eşleşme erişimi verilmemiş'),
      )),
    );
  });

  test('Kapalı hazırlık sunucusunun 503 yanıtı açıkça belirtilir', () {
    expect(
      () => MatchService.decodeResponse(503, '{"error":"match-service-disabled"}'),
      throwsA(isA<MatchServiceError>().having(
        (error) => error.message, 'message', 'Eşleşme hizmeti henüz etkin değil.',
      )),
    );
  });

  test('202 yalnızca bekleyen hesap silme talebinde kabul edilir', () {
    const body = '{"status":"pending"}';
    expect(MatchService.decodeResponse(202, body, path: '/account-deletion-request')['status'], 'pending');
    expect(() => MatchService.decodeResponse(202, body, path: '/match'), throwsA(isA<MatchServiceError>()));
    expect(() => MatchService.decodeResponse(202, '{}', path: '/account-deletion-request'), throwsA(isA<MatchServiceError>()));
  });

  test('Eşleşme yanıtı JSON nesnesi olmalıdır', () {
    expect(MatchService.decodeResponse(200, '{"state":"waiting"}')['state'], 'waiting');
    expect(() => MatchService.decodeResponse(200, '[]'), throwsA(isA<MatchServiceError>()));
  });
}
