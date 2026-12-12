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
| Última versión (Release) | v0.1.1 — 2026-12-12 |
| Se conecta con | Google Drive (mismo proyecto de Google Cloud que multigdrive); Releases de GitHub |
| Dispositivos viejos (Android 5/6) | No (Android 7.0 o superior) |
| Guías del repo home que aplican | ESTANDAR-VERSIONES.md; GUIA-TECNICA.md, sección «GitHub Actions: Flutter en Windows» |

## 2. Etapa actual
**Etapa 8 de la actualización por plataforma — primera prueba real de `plantilla/actualizador_flutter.dart` e `instalador-windows.iss`**
- Objetivo: con la app abierta, avisar cuando sale una Release y actualizar desde el aviso (Windows con setup y portable, APK y web).
- En curso: v0.1.1 corrige el script de Windows antes de la prueba; falta la prueba del usuario.

## 3. Pendientes (en orden: el primero es la próxima tarea)
1. Prueba del usuario: instalar **v0.1.1** (setup, portable y APK; la web ya la tiene) y después sacar una Release de prueba (*Run workflow* → patch, sale v0.1.2). Instalar v0.1.0 no sirve: la actualización la hace el código de la versión instalada, y v0.1.0 tiene el error de Windows. Listo cuando:
   - Android: aparece el aviso (al abrir, al volver a la app o a los 30 min) y «Descargar» baja `reproductor.apk` y abre el instalador.
   - Windows instalado con el setup: «Actualizar» cierra la app, instala en silencio y la vuelve a abrir. Windows portable (.zip): lo mismo, reemplazando los archivos.
   - Web: «Recargar» trae la versión nueva.
   - La fila de Reproductor en `ESTANDAR-VERSIONES.md` del repo home queda en «probada».
   Lo que falle se corrige en la app **y** en `plantilla/actualizador_flutter.dart` del repo home.
- Dudas abiertas: si alguna vez se instaló «para todos los usuarios» (en Archivos de programa, con permiso de administrador), la actualización silenciosa instala una copia aparte para el usuario; en ese caso, desinstalar la vieja.
- Web: no tiene todavía la recarga sola al abrir (primeros 8 s) ni service worker propio; queda para cuando se trabaje la web.

## 4. Decisiones vigentes
- 2026-12-12 El aviso de versión nueva usa `lib/actualizador.dart` (copia de `plantilla/actualizador_flutter.dart`), con la versión de `Config.appVersion` (`--dart-define=APP_VERSION`), sin `package_info_plus`. El Changelog del número de versión sigue en `lib/updates.dart`.
- 2026-12-12 El `.ps1` que actualiza en Windows se guarda con BOM (si no, Windows PowerShell 5.1 rompe rutas con tildes o ñ) y, si el setup falla, vuelve a abrir la versión que estaba y la página del Release.
- 2026-12-12 Cada Release suma copias con nombre fijo: `reproductor.apk`, `reproductor-setup.exe` y `reproductor-windows.zip` (además de las que llevan el número).

## 5. Datos técnicos de esta app
- Archivos principales: `lib/main.dart` (pantalla principal y aviso), `lib/actualizador.dart`, `lib/updates.dart` (Changelog), `lib/config.dart`; `tool/patch_platforms.py` (ajustes tras `flutter create`); `installer/reproductor.iss` (setup de Windows).
- Configuración / servicios: IDs de cliente de Google en `lib/config.dart`; Secrets del repo: `WEB_CLIENT_SECRET`, `DESKTOP_CLIENT_SECRET`, `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`.
- Cómo se publica: push a `main` → `ci.yml` compila web (rama `gh-pages`), APK y Windows; con `[patch]`/`[minor]`/`[major]` crea la Release.
- Cómo se prueba: no hay Flutter en el entorno de Claude; se compila en GitHub Actions y se prueba en el equipo.
- Releases: según `ESTANDAR-VERSIONES.md` del repo home (`[major]` / `[minor]` / `[patch]` / `[skip release]` en el commit; cambios que no tocan la app van sin release).
