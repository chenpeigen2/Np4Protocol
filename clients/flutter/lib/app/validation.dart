/// Input validation shared by the connect screen. Mirrors the PyQt client so
/// malformed addresses and impossible hop counts are rejected before native
/// node creation begins.
final _multiaddr = RegExp(r'^/ip[46]/.+/tcp/\d+/p2p/.+$');

String? validateBootstrap(String raw) {
  final addr = raw.trim();
  if (addr.isEmpty) return '请填写 bootstrap 节点的 multiaddr';
  if (!_multiaddr.hasMatch(addr)) {
    return 'multiaddr 形如 /ip4/1.2.3.4/tcp/4000/p2p/12D3KooW...（云服务器记得换成公网 IP）';
  }
  return null;
}

String? validateHops(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null; // defaults to 1
  final hops = int.tryParse(value);
  if (hops == null || hops < 1 || hops > 25) {
    return '跳数必须是 1–25 的整数';
  }
  return null;
}
