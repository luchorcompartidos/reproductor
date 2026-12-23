# CHANGELOG — Reproductor

> Una línea por versión, lo más nuevo arriba. El detalle de cada etapa (E0–E6) está en `README.md`.

- v0.1.13 — Favoritos: ordenar las canciones arrastrando con ≡; en Listas, las Favoritas también se ordenan arrastrando entre ellas.
- v0.1.12 — Desde el detalle de una canción o las opciones de una carpeta: abrir la carpeta en Reproductor, en Google Drive o (archivos locales) en el explorador de archivos, y copiar el enlace directo de Drive o la ruta local; pantalla para recorrer carpetas locales; arreglo: en Windows, quitar un archivo suelto que estaba en una carpeta llamada «locales» borraba el original.
- v0.1.11 — Selección múltiple de canciones y carpetas con acciones en lote (reproducir, cola, lista, descargar, quitar descarga, Favoritos, Marcadores, quitar de la lista); la canción que suena, señalada en la carpeta o lista de origen; mantener apretado el reproductor de abajo abre el detalle.
- v0.1.10 — Listas: marcar como Favoritas (quedan arriba, la más reciente primero), ordenar arrastrando con ≡ y criterios de orden (manual, nombre, creación, modificación, cantidad de canciones).
- v0.1.9 — Transmitiendo, las teclas de volumen de Android manejan el volumen del parlante (Sonos, Google Cast) y el control de Android es el del parlante; títulos de canción largos en dos líneas (la 2.ª se desplaza si tampoco entra).
- v0.1.8 — El detalle de una canción ya no queda cortado abajo (los botones Agregar a lista, Descargar, Renombrar, Mover y Abrir en Drive quedaban tapados): la hoja crece y se desliza; lo mismo en las opciones de una carpeta.
- v0.1.7 — Estrella de Favorito y marca de Marcadores siempre visibles (llenas o vacías) en todas las listas de canciones y carpetas; mantener apretada una canción en una Lista (y en Descargas y la cola) abre su detalle con los botones.
- v0.1.6 — Etapa 11: renombrar archivos y carpetas; moverlos a otra carpeta de la misma cuenta (pantalla para elegir el destino) o a otra cuenta (se baja y se sube recreando las subcarpetas, el original va a la papelera); listas, Favoritos, Marcadores, Recientes y descargas pasan a apuntar al archivo nuevo; origen y destino antes de confirmar.
- v0.1.5 — Etapa 10: pestañas Recientes (últimas 50), Favoritos (archivos) y Marcadores (carpetas); la tira de pestañas y el reproductor compacto en todas las pantallas (también en «Reproduciendo»); cuenta y ruta en cada canción donde se mezclan carpetas o cuentas.
- v0.1.4 — Inicio de sesión en Android con «Abrir con otro navegador» y «Copiar enlace» (cuando Chrome no muestra la cuenta); barra de avance y botones ±10 s al transmitir (Sonos sin duración: se mide); reproductor compacto arriba de los botones de Android.
- v0.1.3 — Etapa 9: botón Actualizar (por cuenta y todas, con resultado); Subir audios o carpetas a cualquier carpeta de una cuenta; archivos locales («archivo Local») reproducibles y en listas; reproductor compacto al pie de todas las pantallas; arreglo de transmisión a Sonos (UPnP sin URLBase).
- v0.1.2 — Release de prueba del actualizador (mismo código que v0.1.1).
- v0.1.1 — Etapa 8: el script de actualización de Windows se guarda con BOM (rutas con tildes o ñ) y, si el setup falla, vuelve a abrir la app y la página del Release.
- v0.1.0 — Etapa 7: aviso de versión nueva al abrir, al volver y cada 30 min (`lib/actualizador.dart`, primera prueba de `plantilla/actualizador_flutter.dart`); Android baja el APK, Windows se actualiza solo (setup o portable) y se vuelve a abrir, web recarga; copias con nombre fijo en cada Release; arreglo de `unzip` en el trabajo de Windows.
- v0.0.10 — E6 Sin conexión (MVP completo): descargar canción, álbum, artista, carpeta o lista; suena el archivo local; pantalla Descargas (Android y Windows).
- v0.0.9 — E5 Listas: crear, renombrar, borrar, ordenar; «Agregar a lista»; sincronización con la cuenta principal (carpeta oculta + respaldo visible en Mi unidad).
- v0.0.8 — E4 Artista y álbum: etiquetas y carátulas del propio archivo (MP3, FLAC, M4A, OGG/Opus); vistas Artistas y Álbumes.
- v0.0.7 — E3 Segundo plano (Android): sigue sonando con la pantalla apagada; controles en notificación, bloqueo, auriculares y Bluetooth.
- v0.0.6 — E2 Reproducir: Todo / Aleatorio, barra abajo y pantalla completa con cola.
- v0.0.5 — E1 Biblioteca: carpetas y audio de todas las cuentas, búsqueda sin acentos, actualización por cambios.
- v0.0.1 — E0 Base: varias cuentas de Google, permisos de solo lectura, número de versión, Changelog y aviso de versión nueva.
- 2026-12-12 — Repo migrado a `CLAUDE.md` (sin cambios en la app).
