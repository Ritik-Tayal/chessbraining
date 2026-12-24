import 'package:chessbraining_app/src/api/chessbraining_api.dart';
import 'package:chessbraining_app/src/session/account.dart';
import 'package:chessbraining_app/src/session/guest_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('sends the session only to the configured game API', () async {
    final account = Account(
      const GuestSession(playerId: 'acct_test', playerName: 'Knight'),
      'test-session',
      DateTime.now().add(const Duration(hours: 2)),
    );
    var requests = 0;
    final client = AccountClient(
      account,
      client: MockClient((request) async {
        requests++;
        expect(request.headers['Authorization'], 'Bearer test-session');
        return http.Response('{}', 200);
      }),
    );
    await client.get(Uri.parse('${ChessbrainingApi.defaultBaseUrl}/auth/me'));
    await expectLater(
      client.get(Uri.parse('https://other.example/api/v1/auth/me')),
      throwsStateError,
    );
    expect(requests, 1);
    client.close();
  });
}
