import 'cast_common.dart';
import 'chromecast_io.dart';
import 'discovery_io.dart';
import 'server_io.dart';
import 'upnp_io.dart';

/// Android y Windows: se buscan y controlan los dispositivos desde la app.
const bool castSupported = true;

Stream<CastDevice> discoverCastDevices({Duration time = const Duration(seconds: 5)}) =>
    discover(time);

Future<RemoteSession> connectCastDevice(CastDevice d) async {
  if (d.kind == CastKind.chromecast) return ChromecastSession.connect(d);
  return UpnpSession.connect(d);
}

/// Dirección del audio (y de la tapa) que el dispositivo [d] puede abrir.
Future<(String, String?)> serveForCast(MediaSource s, CastDevice d) =>
    CastMediaServer.instance.serve(s, d);
