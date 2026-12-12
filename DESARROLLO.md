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
| Última versión (Release) | v0.1.4 — 2026-12-12 |
| Se conecta con | Google Drive (mismo proyecto de Google Cloud que multigdrive); Releases de GitHub; parlantes Google Cast y UPnP/DLNA (Sonos) |
| Dispositivos viejos (Android 5/6) | No (Android 7.0 o superior) |
| Guías del repo home que aplican | ESTANDAR-VERSIONES.md; GUIA-TECNICA.md, secciones «GitHub Actions: Flutter en Windows» y «Flutter: elegir archivos o carpetas (file_picker) y detalles de Android» |

## 2. Etapa actual
**Etapa 9 — Actualizar, Subir, archivos locales, reproductor al pie, Sonos e inicio de sesión (v0.1.4)**
- Objetivo: botón Actualizar por cuenta y para todas; subir audios (archivos o carpeta) a cualquier carpeta de una cuenta; mapear audios del dispositivo como «archivo Local»; reproductor compacto al pie de todas las pantallas; transmitir a Sonos (UPnP/DLNA).
- En curso: v0.1.4 publicada (corrige lo que salió de la primera prueba de v0.1.3); falta la prueba del usuario. Sirve también como prueba del actualizador de la Etapa 8 (actualizar a v0.1.4 desde el aviso).

## 3. Pendientes (en orden: el primero es la próxima tarea)
1. Prueba del usuario de **v0.1.4**. Listo cuando:
   - **Agregar cuenta en Android** cuando Chrome no la muestra en la lista ("Esta cuenta ya existe en el dispositivo"): en el aviso «Esperando la autorización de Google…», «Abrir con otro navegador» o «Copiar enlace» (pegar en incógnito) → la cuenta llega a la app.
   - **Subir**: desde una carpeta de una cuenta, «Subir aquí» → archivos o carpeta (Android/Windows; en la web, solo archivos). La primera vez pide en Google el permiso para modificar archivos (elegir la misma cuenta). Lo subido aparece y suena.
   - **Archivos locales**: Biblioteca → Carpetas → «Archivos locales» → Agregar carpeta o archivos; suenan, se suman a listas y se ven marcados «archivo Local». No hay en la web.
   - **Actualizar**: dentro de una cuenta actualiza solo esa (también en el menú de la cuenta); fuera (botón de arriba en Biblioteca o Cuentas) actualiza todas y vuelve a leer las carpetas locales. Muestra el resultado.
   - **Reproductor al pie** en todas las pantallas (carpetas, artista, álbum, listas, descargas, archivos locales), entero y arriba de los botones de Android.
   - **Sonos Move 2** conecta y suena; la barra muestra la duración, se puede mover y los botones ±10 s andan (también en Google Cast).
   - **Actualizador (Etapa 8)**: con una versión anterior instalada, el aviso ofrece v0.1.4 y actualiza (setup, portable, APK, web). Si funciona, la fila de Reproductor en `ESTANDAR-VERSIONES.md` del repo home pasa a «probada»; lo que falle se corrige en la app **y** en `plantilla/actualizador_flutter.dart`.
- Dudas abiertas: si alguna vez se instaló «para todos los usuarios», la actualización silenciosa instala una copia aparte; en ese caso, desinstalar la vieja.
- Archivos locales: no se leen sus etiquetas ni carátulas (título del nombre del archivo, álbum de la carpeta); queda para más adelante si hace falta.
- Web: no tiene todavía la recarga sola al abrir (primeros 8 s) ni service worker propio; queda para cuando se trabaje la web.

## 4. Decisiones vigentes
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
