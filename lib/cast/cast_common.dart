/// Tipos comunes de «Transmitir» (Chromecast / Google Nest y UPnP-DLNA, como Sonos).
library;

enum CastKind { chromecast, upnp }

/// Un parlante, TV o Chromecast encontrado en la red WiFi.
class CastDevice {
  final String id;
  final String name;
  final CastKind kind;
  final String host; // IPv4
  final int port;
  final String? model;

  /// Solo UPnP: direcciones de control de AVTransport y RenderingControl (volumen).
  final String? avControl;
  final String? rcControl;

  const CastDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.host,
    required this.port,
    this.model,
    this.avControl,
    this.rcControl,
  });

  String get kindLabel => kind == CastKind.chromecast ? 'Google Cast' : 'UPnP / DLNA';
}

enum RemoteState { idle, loading, playing, paused, finished, error }

class RemoteStatus {
  final RemoteState state;
  final Duration position;
  final Duration? duration;
  final String? error;
  const RemoteStatus(this.state, this.position, this.duration, [this.error]);
  static const idle = RemoteStatus(RemoteState.idle, Duration.zero, null);
}

/// Lo que la app manda a reproducir en el dispositivo.
class RemoteMedia {
  final String url;
  final String mime;
  final String title;
  final String artist;
  final String album;
  final String? coverUrl;
  const RemoteMedia({
    required this.url,
    required this.mime,
    required this.title,
    required this.artist,
    required this.album,
    this.coverUrl,
    this.duration,
  });

  /// Duración, si se conoce (algunos parlantes, como Sonos, no la informan solos).
  final Duration? duration;
}

/// Conexión abierta con un dispositivo.
abstract class RemoteSession {
  CastDevice get device;
  Future<void> load(RemoteMedia media, {Duration? at});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration d);
  Future<void> stop();

  /// Estado actual (lo pregunta la app cada segundo).
  Future<RemoteStatus> status();

  /// Volumen del dispositivo, de 0 a 1 (null si no se pudo leer).
  Future<double?> volume();
  Future<void> setVolume(double v);

  /// Deja de transmitir y cierra la conexión.
  Future<void> close();
}

/// Cómo pedirle a Drive (o al equipo) el audio de una canción.
class MediaSource {
  /// Archivo descargado en el equipo (sin conexión), o null.
  final String? localPath;

  /// Dirección y cabeceras (con acceso vigente) para leerla de Drive.
  final Future<(Uri, Map<String, String>)> Function()? remote;
  final String mime;
  final String ext; // extensión (Sonos la necesita en la dirección)
  final String? coverPath;
  const MediaSource({this.localPath, this.remote, required this.mime, required this.ext, this.coverPath});
}
