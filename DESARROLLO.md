# DESARROLLO — Reproductor

> Se carga solo en cada chat (lo importa `CLAUDE.md`). Por eso: **corto**, idealmente menos de una página.
> Solo lo vigente: ficha, etapa, pendientes y decisiones que siguen en pie. Lo terminado y el historial van a `CHANGELOG.md` (no se lee salvo necesidad).
> Lecciones que sirven para otras apps: `plantilla/GUIA-TECNICA.md` del repo home, no acá.

---

## 1. Ficha rápida
| Campo | Valor |
|---|---|
| App | Reproductor (música desde varias cuentas de Google Drive) |
| Repo | luchorcompartidos/reproductor |
| URL publicada | https://luchorcompartidos.github.io/reproductor/ |
| Tipo | Flutter: APK (Android 7.0+) + Windows (.exe) + web |
| Estado | Prototipo (MVP completo en v0.0.10) |
| Última versión (Release) | v0.1.10 — 2026-12-20 |
| Se conecta con | Google Drive (mismo proyecto de Google Cloud que multigdrive); Releases de GitHub; parlantes Google Cast y UPnP/DLNA (Sonos) |
| Dispositivos viejos (Android 5/6) | No (Android 7.0 o superior) |
| Guías del repo home que aplican | ESTANDAR-VERSIONES.md; GUIA-TECNICA.md, secciones «GitHub Actions: Flutter en Windows» y «Flutter: elegir archivos o carpetas (file_picker) y detalles de Android» |

## 2. Etapa actual
**Etapa 11 — Renombrar y mover; marcas a la vista (v0.1.8)**
- Objetivo: renombrar y mover audios y carpetas (misma cuenta y entre cuentas); en cada lista de canciones y carpetas, la marca de Favorito / Marcador siempre visible.
- En curso: v0.1.10 publicada (Listas: Favoritas arriba, arrastrar para ordenar y criterios de orden); falta la prueba del usuario (incluye lo pendiente de v0.1.9, v0.1.8, v0.1.7, v0.1.6 y v0.1.5).

## 3. Pendientes (en orden: el primero es la próxima tarea)
1. Prueba del usuario de **v0.1.10**, v0.1.9, v0.1.8 y v0.1.7. Listo cuando:
   - En la pestaña Listas, la estrella de cada lista la marca o desmarca como Favorita (también desde el menú ⋮ dentro de la lista). Las Favoritas quedan arriba de todo, bajo «Favoritas», de la marcada más recientemente a la más vieja, sin importar el criterio elegido. Al desmarcarla vuelve a su lugar.
   - Con el ícono ≡ se arrastra una lista (que no sea Favorita) y queda donde se suelta; si el orden elegido no era «Manual (arrastrar)», pasa a ese criterio (con un aviso) tomando el orden que se veía. Una lista nueva va al final del orden manual. El orden manual y las Favoritas se ven igual en otro equipo después de sincronizar.
   - El botón de orden (al lado de «Nueva lista») ofrece Manual, Nombre A-Z y Z-A, Más nuevas / Más viejas primero, Modificadas recientemente, Más canciones y Menos canciones; el elegido se recuerda al volver a abrir la app. «Agregar a lista» muestra las listas en el mismo orden, con la estrella en las Favoritas.
   - Transmitiendo a un parlante (Sonos por DLNA o Google Cast), las teclas físicas de volumen suben y bajan el volumen del parlante (de a 5 %), con la app abierta, en segundo plano y con la pantalla bloqueada; el control que muestra Android es el del parlante. El deslizador de la hoja «Transmitir» se mueve igual. Al dejar de transmitir, las teclas vuelven a manejar el volumen del teléfono.
   - Un título de canción que no entra en una línea (Biblioteca, carpetas, álbumes, Recientes, Favoritos, Descargas, Listas y la cola de «Reproduciendo») sigue en una 2.ª línea; la 1.ª queda fija. Si lo que sigue tampoco entra, solo la 2.ª línea se desplaza hasta el final del título, hace una pausa y vuelve al principio. Las líneas de abajo (artista, formato, ruta, estrella) se ven como antes.
   - El detalle de una canción (ⓘ o mantener apretada) muestra todos los botones (Reproducir, Favoritos, Agregar a lista, Descargar, Renombrar, Mover, Abrir en Drive) sin que la barra de Android tape ninguno; si no entran, la hoja se desliza hacia arriba. Lo mismo con las opciones de una carpeta.
   - En toda lista de canciones (Biblioteca, carpetas, álbumes, Recientes, Favoritos, Listas, Descargas, archivos locales y la cola de «Reproduciendo»), a la derecha de la última línea debajo del título se ve la estrella: llena si es Favorito, vacía si no; cambia al instante al agregar o quitar.
   - En las carpetas (dentro de una cuenta, la lista de cuentas en Carpetas y Marcadores), en el mismo lugar se ve el marcador lleno o vacío.
   - Dentro de una Lista, mantener apretada una canción abre su detalle con los botones (Reproducir, Favoritos, Agregar a lista, Descargar, Renombrar, Mover, Abrir en Drive); arrastrar para ordenar sigue andando con el ícono ≡. También anda en Descargas y en la cola.
2. Prueba del usuario de **v0.1.6**. Dónde está: detalle de una canción (ⓘ) → «Renombrar» / «Mover»; carpeta → mantener apretada (Marcadores, Renombrar, Mover) o, adentro, menú ⋮ → «Renombrar carpeta» / «Mover carpeta». La primera vez pide el permiso para modificar Drive (como Subir). Listo cuando:
   - **Renombrar** un audio y una carpeta: cambia al instante en la app y en Drive; las listas, Favoritos, Marcadores y Recientes que los tenían siguen abriendo/sonando.
   - **Mover en la misma cuenta**: la pantalla de destino deja entrar y subir por las carpetas (no deja elegir la misma carpeta que se mueve); el aviso muestra cuenta y ruta de origen y destino; se ve al instante en la app y en Drive.
   - **Mover a otra cuenta** (cambiar la cuenta arriba en la pantalla de destino): aviso con origen, destino, cantidad y tamaño; barra de avance con Cancelar; al terminar, el archivo o la carpeta completa (con subcarpetas y también lo que no es audio) queda en la otra cuenta y el original en la papelera de la primera; listas, Favoritos, Marcadores, Recientes y descargas apuntan al nuevo. Si se cancela, el original queda intacto y al reintentar no copia de nuevo lo ya copiado.
   - Sigue en pie lo de v0.1.5 sin confirmar (6 pestañas en todas las pantallas, Recientes, Favoritos, Marcadores, cuenta y ruta) y de v0.1.4 (agregar cuenta en Android, Subir, archivos locales, Actualizar, Sonos, actualizador → si anda, la fila de Reproductor en `ESTANDAR-VERSIONES.md` del repo home pasa a «probada»).
- Dudas abiertas: si alguna vez se instaló «para todos los usuarios», la actualización silenciosa instala una copia aparte; en ese caso, desinstalar la vieja.
- Mover entre cuentas no pasa documentos de Google (Docs, accesos directos) ni lo compartido con vos: si la carpeta tiene alguno, avisa y no mueve nada. Si en el destino ya hay una carpeta con el mismo nombre, se usa esa (se juntan). La cola de «Reproduciendo» no se actualiza: lo movido a otra cuenta se vuelve a elegir desde la biblioteca.
- La pantalla de destino no crea carpetas nuevas; sumarlo si hace falta.
- Archivos locales: no se leen sus etiquetas ni carátulas (título del nombre del archivo, álbum de la carpeta); no se renombran ni se mueven desde la app; sus carpetas no se pueden marcar.
- Web: no tiene todavía la recarga sola al abrir (primeros 8 s) ni service worker propio; queda para cuando se trabaje la web.
- Recientes, Favoritos y Marcadores se guardan solo en el dispositivo (no se sincronizan como las listas); sincronizarlos queda para más adelante si hace falta.

## 4. Decisiones vigentes
- 2026-12-20 Orden de las Listas (`lib/playlists.dart`): cada lista guarda `p` (orden manual), `f` (cuándo se marcó Favorita, 0 = no), `c` (creación; en las viejas sale del id) y `m` (último cambio de nombre o canciones; marcar Favorita o reordenar no la cambia). Todo eso se sincroniza con las listas. Las Favoritas van siempre arriba por `f` descendente y no se arrastran; el resto sigue `PlaylistSort` (por defecto Nombre A-Z), que se guarda solo en el equipo (`rep_playlists_sort`). Arrastrar con otro criterio lo cambia a Manual tomando el orden visible. Empates: por nombre.
- 2026-12-20 Volumen al transmitir: mientras hay transmisión, el servicio de audio informa a Android volumen **remoto** (`RemoteAndroidPlaybackInfo`, absoluto 0–100, en `lib/background.dart`), así las teclas físicas y el control de Android mueven el parlante (`androidSetRemoteVolume` / `androidAdjustRemoteVolume`, paso 5 %); al dejar de transmitir vuelve a `LocalAndroidPlaybackInfo`. El volumen vive en `PlayerController.castVolume` (lo comparten la hoja «Transmitir» y Android); los pedidos al parlante van de a uno (siempre el último valor) y se relee cada 5 s por si se cambió desde el parlante. No se suma un 3.er control: el que muestra Android pasa a ser el del parlante (como Spotify).
- 2026-12-20 Títulos de canción en dos líneas: `TwoLineTitle` (`lib/two_line_title.dart`), en `TrackTile`, en Listas y en la cola. 1.ª línea fija con lo que entra (corte por palabras); la 2.ª se desplaza sola solo si no entra (pausa 1,5 s, 30 px/s, pausa y vuelve). Álbumes, artistas y carpetas siguen en una línea.
- 2026-12-14 Las hojas de detalle (canción y opciones de carpeta) usan `isScrollControlled` + `useSafeArea` y contenido con scroll: sin eso Flutter las corta a 9/16 de la pantalla. «Sin conexión» de Google Drive no se maneja desde la app (la API no lo expone y no se reflejaría en Drive); para escuchar sin datos se usa Descargar de la app.
- 2026-12-13 Marca de Favorito (canciones) y Marcador (carpetas) siempre visible, llena o vacía, al final de la última línea del subtítulo: `MarkedSubtitle` / `trackSubtitle` / `folderSubtitle` en `lib/library_page.dart`. Es solo indicador (se cambia desde el detalle, «Reproduciendo» o las opciones de la carpeta). En Favoritos y Marcadores el botón de quitar pasa a ⊖ / marcador tachado para no repetir el ícono. No va en la pantalla de destino de Mover ni en carpetas locales (no se marcan).
- 2026-12-13 Mantener apretada una canción abre su detalle en todas las listas (también Listas, Descargas y la cola); en Listas el orden se cambia solo con el ícono ≡.
- 2026-12-12 Renombrar y mover: `lib/drive_ops.dart` (`DriveOps`: Drive API) y `lib/ops_ui.dart` (diálogos, `FolderPickerPage`, `showFolderActions`). Usan el mismo permiso `drive` que Subir (se pide la primera vez). El cambio se aplica al índice local enseguida (`Library.applyChanges`) y después se leen los cambios de Drive. Solo se editan cosas propias dentro de «Mi unidad».
- 2026-12-12 Misma cuenta: renombrar = PATCH del nombre; mover = cambiar el padre (los ids no cambian, así que listas y marcas siguen solas). Entre cuentas: se revisan permisos de las dos cuentas, se lee de Drive todo el contenido (no solo audio), se baja y se sube a la vez (subida reanudable, conserva la fecha de modificación), se reusa lo ya copiado (mismo nombre, tamaño y md5) y recién al final el original va a la papelera; después `remap` en listas (se sincronizan), Marcadores/Favoritos/Recientes y descargas (la descarga se conserva).
- 2026-12-12 Mantener apretada una carpeta abre sus opciones (Marcadores, Renombrar, Mover) en lugar de marcarla directo.
- 2026-12-12 Recientes, Favoritos y Marcadores: `lib/marks.dart` (`MarksStore`, SharedPreferences `rep_marks`), comunes a todas las cuentas; Recientes guarda 50 (`recentMax`), sin repetir (la que vuelve a sonar sube). Favoritos = archivos, Marcadores = carpetas, por separado. Al quitar una cuenta se borra lo suyo.
- 2026-12-12 Pie común de todas las pantallas: `AppNavBar` (`lib/nav.dart`, reproductor compacto + 6 pestañas, pestaña elegida en `appTab`); en una pantalla secundaria, tocar una pestaña vuelve a la principal. En «Reproduciendo» va sin reproductor compacto.
- 2026-12-12 Donde la pantalla no deja clara la ubicación (se mezclan cuentas o carpetas), cada canción o carpeta muestra cuenta y ruta (`Library.locationOf`).
- 2026-12-12 Subir usa el permiso `drive` completo, pedido recién al subir por primera vez (`Config.writeScope`, con `include_granted_scopes`); las cuentas se siguen conectando solo con lectura. Subida reanudable; una carpeta se recrea con su nombre y subcarpetas, y solo se suben audios (`lib/audio_ext.dart`).
- 2026-12-12 Archivos locales: cuenta ficticia `local` (título «archivo Local», `lib/local_files.dart`); las carpetas se leen en su lugar (Android pide permiso de audio) y los archivos sueltos en Android se copian dentro de la app. No se descargan ni se suben; en las listas quedan como `e: local` (en otro equipo no aparecen).
- 2026-12-12 `file_picker` queda en 8.x: la 11 no compila en Android (Kotlin) y desde la 12 choca con `flutter_secure_storage` 9 en Windows (win32 6 contra 5); la 8 necesita que los plugins compilen con SDK 36 (`plugin_sdk()` en `tool/patch_platforms.py`).
- 2026-12-12 Inicio de sesión en Android: además de Chrome, el aviso ofrece «Abrir con otro navegador» (canal `reproductor/navegador` en `MainActivity`, sumado por `tool/patch_platforms.py`) y «Copiar enlace» (`lib/auth_help.dart`). Se descartó el inicio nativo de Android (cliente Android en Google Cloud y cambio de tokens) por ahora.
- 2026-12-12 Barra de avance al transmitir: si el parlante no informa la duración (Sonos), se usa la que se conoció al sonar en el equipo o se mide abriendo el mismo audio sin reproducirlo; también se manda en el DIDL. La barra salta al soltar (un pedido por movimiento) y hay botones de ±10 s.
- 2026-12-12 Reproductor compacto en las pantallas secundarias: dentro de `SafeArea(top: false)` (Android 15 dibuja detrás de los botones del sistema).
- 2026-12-12 UPnP: si la descripción no trae `URLBase` (Sonos), las direcciones de control se completan con la dirección del dispositivo.
- 2026-12-12 El aviso de versión nueva usa `lib/actualizador.dart` (copia de `plantilla/actualizador_flutter.dart`), con la versión de `Config.appVersion` (`--dart-define=APP_VERSION`), sin `package_info_plus`. El Changelog del número de versión sigue en `lib/updates.dart`.
- 2026-12-12 El `.ps1` que actualiza en Windows se guarda con BOM (si no, Windows PowerShell 5.1 rompe rutas con tildes o ñ) y, si el setup falla, vuelve a abrir la versión que estaba y la página del Release.
- 2026-12-12 Cada Release suma copias con nombre fijo: `reproductor.apk`, `reproductor-setup.exe` y `reproductor-windows.zip` (además de las que llevan el número).

## 5. Datos técnicos de esta app
- Archivos principales: `lib/main.dart` (pantalla principal y aviso), `lib/actualizador.dart`, `lib/updates.dart` (Changelog), `lib/config.dart`; `tool/patch_platforms.py` (ajustes tras `flutter create`); `installer/reproductor.iss` (setup de Windows).
- Configuración / servicios: IDs de cliente de Google en `lib/config.dart`; Secrets del repo: `WEB_CLIENT_SECRET`, `DESKTOP_CLIENT_SECRET`, `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`.
- Cómo se publica: push a `main` → `ci.yml` compila web (rama `gh-pages`), APK y Windows; con `[patch]`/`[minor]`/`[major]` crea la Release.
- Cómo se prueba: no hay Flutter en el entorno de Claude; se compila en GitHub Actions y se prueba en el equipo.
- Releases: según `ESTANDAR-VERSIONES.md` del repo home (`[major]` / `[minor]` / `[patch]` / `[skip release]` en el commit; cambios que no tocan la app van sin release).
