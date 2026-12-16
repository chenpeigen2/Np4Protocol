/// Shortens a peer ID while keeping both the prefix and suffix so two IDs
/// that share libp2p's common `12D3KooW…` prefix remain distinguishable.
String shortPeerId(String peerId, {int max = 16}) {
  if (peerId.length <= max) return peerId;
  final tail = max >= 10 ? 4 : 2;
  final head = (max - tail - 1).clamp(1, max);
  return '${peerId.substring(0, head)}…${peerId.substring(peerId.length - tail)}';
}
