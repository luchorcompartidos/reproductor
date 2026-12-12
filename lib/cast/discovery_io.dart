import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'cast_common.dart';

/// Direcciones IPv4 de la red local de este equipo (WiFi / cable).
Future<List<InternetAddress>> localIPv4() async {
  try {
    final ifs = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false, includeLinkLocal: false);
    final out = <InternetAddress>[];
    for (final i in ifs) {
      final n = i.name.toLowerCase();
      // Adaptadores virtuales que no llevan a la red de la casa
      if (n.contains('vethernet') || n.contains('virtualbox') || n.contains('vmware') ||
          n.startsWith('docker') || n.startsWith('tun') || n.startsWith('rmnet') ||
          n.contains('wsl')) {
        continue;
      }
      out.addAll(i.addresses.where((a) => isPrivate(a.address)));
    }
    return out;
  } catch (_) {
    return [];
  }
}

bool isPrivate(String ip) {
  final p = ip.split('.').map((e) => int.tryParse(e) ?? -1).toList();
  if (p.length != 4) return false;
  return p[0] == 10 ||
      (p[0] == 172 && p[1] >= 16 && p[1] <= 31) ||
      (p[0] == 192 && p[1] == 168);
}

/// Busca Chromecast / Google Nest (mDNS) y parlantes UPnP-DLNA como Sonos (SSDP).
/// Cada dispositivo sale una sola vez.
Stream<CastDevice> discover(Duration time) {
  final ctrl = StreamController<CastDevice>();
  final seen = <String>{};
  void add(CastDevice d) {
    final key = '${d.kind.name}|${d.id}';
    if (ctrl.isClosed || !seen.add(key)) return;
    ctrl.add(d);
  }

  final sockets = <RawDatagramSocket>[];
  Future<void> run() async {
    final addrs = await localIPv4();
    final binds = addrs.isEmpty ? [InternetAddress.anyIPv4] : addrs;
    for (final a in binds) {
      // Un socket por red: uno para Google Cast (mDNS) y otro para UPnP (SSDP).
      final m = await _bind(a);
      if (m != null) {
        sockets.add(m);
        m.listen((e) {
          if (e != RawSocketEvent.read) return;
          final dg = m.receive();
          if (dg == null) return;
          final d = _parseMdns(dg.data, dg.address.address);
          for (final x in d) {
            add(x);
          }
        });
      }
      final s = await _bind(a);
      if (s != null) {
        sockets.add(s);
        final locs = <String>{};
        s.listen((e) {
          if (e != RawSocketEvent.read) return;
          final dg = s.receive();
          if (dg == null) return;
          final loc = _ssdpLocation(dg.data);
          if (loc != null && locs.add(loc)) {
            _describe(loc).then((d) {
              if (d != null) add(d);
            });
          }
        });
      }
    }
    // Además, escuchar en el puerto de mDNS (por si responden a todos y no solo a nosotros).
    try {
      final l = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 5353,
          reuseAddress: true, reusePort: false);
      for (final a in binds) {
        try {
          final ni = await _interfaceOf(a);
          l.joinMulticast(_mdnsGroup, ni);
        } catch (_) {}
      }
      sockets.add(l);
      l.listen((e) {
        if (e != RawSocketEvent.read) return;
        final dg = l.receive();
        if (dg == null) return;
        for (final x in _parseMdns(dg.data, dg.address.address)) {
          add(x);
        }
      });
    } catch (_) {}

    final mq = _mdnsQuery();
    for (var round = 0; round < 3 && !ctrl.isClosed; round++) {
      for (var i = 0; i < sockets.length; i++) {
        final so = sockets[i];
        try {
          so.send(mq, _mdnsGroup, 5353);
          for (final st in _ssdpTargets) {
            so.send(_ssdpQuery(st), _ssdpGroup, 1900);
          }
        } catch (_) {}
      }
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    }
  }

  run().catchError((Object _) {});
  Timer(time, () {
    for (final s in sockets) {
      s.close();
    }
    // Damos un momento a las descripciones UPnP que todavía se están leyendo.
    Timer(const Duration(seconds: 2), () {
      if (!ctrl.isClosed) ctrl.close();
    });
  });
  return ctrl.stream;
}

final _mdnsGroup = InternetAddress('224.0.0.251');
final _ssdpGroup = InternetAddress('239.255.255.250');
const _ssdpTargets = [
  'urn:schemas-upnp-org:service:AVTransport:1',
  'urn:schemas-upnp-org:device:MediaRenderer:1',
];

Future<RawDatagramSocket?> _bind(InternetAddress a) async {
  try {
    final s = await RawDatagramSocket.bind(a, 0);
    s.multicastHops = 4;
    if (a != InternetAddress.anyIPv4) {
      try {
        s.setRawOption(RawSocketOption(
            RawSocketOption.levelIPv4, RawSocketOption.IPv4MulticastInterface, a.rawAddress));
      } catch (_) {}
    }
    return s;
  } catch (_) {
    return null;
  }
}

Future<NetworkInterface?> _interfaceOf(InternetAddress a) async {
  if (a == InternetAddress.anyIPv4) return null;
  final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
  for (final i in ifs) {
    if (i.addresses.any((x) => x.address == a.address)) return i;
  }
  return null;
}

// ---------- SSDP (UPnP) ----------

List<int> _ssdpQuery(String st) => utf8.encode('M-SEARCH * HTTP/1.1\r\n'
    'HOST: 239.255.255.250:1900\r\n'
    'MAN: "ssdp:discover"\r\n'
    'MX: 2\r\n'
    'ST: $st\r\n'
    'USER-AGENT: Reproductor UPnP/1.1\r\n\r\n');

String? _ssdpLocation(Uint8List data) {
  final text = utf8.decode(data, allowMalformed: true);
  if (!text.startsWith('HTTP/1.1 200') && !text.startsWith('NOTIFY')) return null;
  for (final line in const LineSplitter().convert(text)) {
    final i = line.indexOf(':');
    if (i > 0 && line.substring(0, i).trim().toLowerCase() == 'location') {
      return line.substring(i + 1).trim();
    }
  }
  return null;
}

String? _tag(String xml, String name) {
  final m = RegExp('<(?:\\w+:)?$name(?:\\s[^>]*)?>([\\s\\S]*?)</(?:\\w+:)?$name>').firstMatch(xml);
  return m == null ? null : xmlUnescape(m.group(1)!.trim());
}

String xmlUnescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// Lee la descripción del dispositivo y busca su control de reproducción.
Future<CastDevice?> _describe(String location) async {
  try {
    final loc = Uri.parse(location);
    final res = await http.get(loc).timeout(const Duration(seconds: 4));
    if (res.statusCode != 200) return null;
    final xml = utf8.decode(res.bodyBytes, allowMalformed: true);
    // URLBase es opcional (Sonos no la manda): si falta o no trae host, la base
    // es la dirección de la descripción. Uri.tryParse('') no da null: da una
    // Uri vacía, y con eso el control quedaba sin host.
    final ub = Uri.tryParse(_tag(xml, 'URLBase') ?? '');
    final base = (ub != null && ub.hasScheme && ub.host.isNotEmpty) ? ub : loc;
    String? av, rc;
    for (final m in RegExp(r'<(?:\w+:)?service>([\s\S]*?)</(?:\w+:)?service>').allMatches(xml)) {
      final s = m.group(1)!;
      final type = _tag(s, 'serviceType') ?? '';
      final ctl = _tag(s, 'controlURL');
      if (ctl == null) continue;
      final url = base.resolve(ctl).toString();
      if (type.contains(':AVTransport:') && av == null) av = url;
      if (type.contains(':RenderingControl:') && rc == null) rc = url;
    }
    if (av == null) return null;
    // Sonos: el nombre de la habitación es más claro que "192.168.x.x - Sonos One".
    final name = _tag(xml, 'roomName') ?? _tag(xml, 'friendlyName') ?? loc.host;
    final udn = _tag(xml, 'UDN') ?? location;
    return CastDevice(
      id: udn,
      name: name,
      kind: CastKind.upnp,
      host: loc.host,
      port: loc.port,
      model: _tag(xml, 'modelName'),
      avControl: av,
      rcControl: rc,
    );
  } catch (_) {
    return null;
  }
}

// ---------- mDNS (Google Cast) ----------

const _castService = '_googlecast._tcp.local';

Uint8List _mdnsQuery() {
  final b = BytesBuilder();
  b.add([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]); // id, flags, 1 pregunta
  for (final part in _castService.split('.')) {
    final bytes = utf8.encode(part);
    b.addByte(bytes.length);
    b.add(bytes);
  }
  b.addByte(0);
  b.add([0, 12, 0x80, 1]); // PTR, IN con «respuesta directa» (QU)
  return b.toBytes();
}

class _Reader {
  final Uint8List d;
  int o = 0;
  _Reader(this.d);
  int u8() => d[o++];
  int u16() => (d[o++] << 8) | d[o++];
  int u32() => (u16() << 16) | u16();

  String name() {
    final parts = <String>[];
    var pos = o;
    var jumped = false;
    var guard = 0;
    while (guard++ < 64) {
      final len = d[pos];
      if (len == 0) {
        pos++;
        break;
      }
      if (len & 0xC0 == 0xC0) {
        final ptr = ((len & 0x3F) << 8) | d[pos + 1];
        if (!jumped) o = pos + 2;
        jumped = true;
        pos = ptr;
        continue;
      }
      parts.add(utf8.decode(d.sublist(pos + 1, pos + 1 + len), allowMalformed: true));
      pos += len + 1;
    }
    if (!jumped) o = pos;
    return parts.join('.');
  }
}

List<CastDevice> _parseMdns(Uint8List data, String source) {
  try {
    final r = _Reader(data);
    r.u16(); // id
    final flags = r.u16();
    if (flags & 0x8000 == 0) return const []; // es una pregunta, no una respuesta
    final qd = r.u16(), an = r.u16(), ns = r.u16(), ar = r.u16();
    for (var i = 0; i < qd; i++) {
      r.name();
      r.u16();
      r.u16();
    }
    final instances = <String>{};
    final srv = <String, (String, int)>{};
    final txt = <String, Map<String, String>>{};
    final ips = <String, String>{};
    for (var i = 0; i < an + ns + ar; i++) {
      final name = r.name().toLowerCase();
      final type = r.u16();
      r.u16(); // clase
      r.u32(); // ttl
      final len = r.u16();
      final end = r.o + len;
      switch (type) {
        case 12: // PTR
          if (name == _castService) instances.add(r.name().toLowerCase());
        case 33: // SRV
          r.u16();
          r.u16();
          final port = r.u16();
          srv[name] = (r.name().toLowerCase(), port);
        case 16: // TXT
          final map = <String, String>{};
          while (r.o < end) {
            final l = r.u8();
            final s = utf8.decode(data.sublist(r.o, r.o + l), allowMalformed: true);
            r.o += l;
            final eq = s.indexOf('=');
            if (eq > 0) map[s.substring(0, eq).toLowerCase()] = s.substring(eq + 1);
          }
          txt[name] = map;
        case 1: // A
          if (len == 4) ips[name] = data.sublist(r.o, r.o + 4).join('.');
      }
      r.o = end;
    }
    // Algunas respuestas traen solo SRV/TXT sin el PTR.
    for (final k in [...srv.keys, ...txt.keys]) {
      if (k.endsWith('.$_castService')) instances.add(k);
    }
    final out = <CastDevice>[];
    for (final inst in instances) {
      final t = txt[inst] ?? const {};
      final s = srv[inst];
      final host = (s != null ? ips[s.$1] : null) ?? source;
      final fallback = inst.split('.').first;
      out.add(CastDevice(
        id: t['id'] ?? inst,
        name: t['fn'] ?? fallback,
        kind: CastKind.chromecast,
        host: host,
        port: s?.$2 ?? 8009,
        model: t['md'],
      ));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
