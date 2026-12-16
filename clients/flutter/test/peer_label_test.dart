import 'package:flutter_test/flutter_test.dart';
import 'package:np4_client/app/peer_label.dart';

void main() {
  test('shortPeerId keeps a distinctive head and tail', () {
    expect(
      shortPeerId('12D3KooWPeerOneExampleAddress1234567890abcd'),
      '12D3KooWPee…abcd',
    );
    expect(
      shortPeerId(
        '12D3KooWPeerOneExampleAddress1234567890abcd',
        max: 28,
      ),
      '12D3KooWPeerOneExampleA…abcd',
    );
  });

  test('shortPeerId leaves short ids untouched', () {
    expect(shortPeerId('PEER_1'), 'PEER_1');
  });
}
