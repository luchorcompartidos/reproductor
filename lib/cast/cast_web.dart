import 'cast_common.dart';

/// En el navegador no se puede buscar ni controlar parlantes desde la página:
/// se usa «Transmitir» del propio Chrome.
const bool castSupported = false;

Stream<CastDevice> discoverCastDevices({Duration time = const Duration(seconds: 5)}) =>
    const Stream.empty();

Future<RemoteSession> connectCastDevice(CastDevice d) =>
    Future.error(UnsupportedError('Transmitir no está disponible en la web'));

Future<(String, String?)> serveForCast(MediaSource s, CastDevice d) =>
    Future.error(UnsupportedError('Transmitir no está disponible en la web'));
