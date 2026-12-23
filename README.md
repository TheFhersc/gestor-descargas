# Gestor de Descargas

App para Mac, iPhone y iPad que descarga video y audio de YouTube y otros
sitios, usando [yt-dlp](https://github.com/yt-dlp/yt-dlp). Todo ocurre en el
propio aparato, sin servidor.

Descarga solo contenido que tengas derecho a guardar.

## Qué hace

- Varias direcciones en cola, que se bajan de una en una. Puedes agregar más mientras descarga, quitarlas o reintentar.
- Carpeta a elegir en cada descarga, para separar por ejemplo música y videos.
- Elección de calidad o solo audio.
- Los últimos 5 descargados a la vista, y un historial de hasta 100.
- En iOS 26 o posterior sigue descargando al salir de la app.

| | Mac | iPhone y iPad |
|---|---|---|
| Calidad máxima | La del video | 4K solo si el aparato decodifica AV1; si no, 1080p |
| Carpeta | La que elijas | Archivos › Gestor Descargas |

## Cómo se usa

1. Pega una o varias direcciones, separadas con `;`.
2. Elige la calidad (o **Solo audio**) y, en **Guardar en**, la carpeta. Ahí
   mismo puedes crear una nueva.
3. Toca **Descargar**. Mientras baja puedes pegar otras y tocar **Agregar a la
   cola**, cada una con su calidad y carpeta. La **✕** quita un video y
   **Cancelar todo** detiene la cola.
4. Lo terminado aparece en **Descargados**; desde ahí se abre. El icono del
   reloj muestra el historial completo. Quitar un video de la lista no borra el
   archivo.

La cola de espera se pierde si cierras la app.

En **Ajustes**:

- **Carpeta de destino** (solo Mac): la carpeta general.
- **Sitios compatibles**: de dónde puedes descargar.
- **Motor de descargas**: si un sitio deja de funcionar, toca **Buscar
  actualización** para actualizar yt-dlp sin reinstalar la app.

## Qué necesitas

- Un Mac con Xcode.
- [Flutter](https://docs.flutter.dev/get-started/install/macos) 3.47.9 o posterior.
- Para iPhone o iPad: un Apple ID añadido en Xcode › Settings › Accounts.

La app no está en ninguna tienda: cada persona la compila y la firma.
Probada en un Mac con Apple Silicon; la versión Intel se compila pero no se ha
ejecutado.

## Descargar el proyecto

```bash
git clone https://github.com/TheFhersc/gestor-descargas.git
```

```bash
cd gestor-descargas
```

## Mac

Desde la carpeta `app-movil`:

```bash
bash scripts/preparar_binarios.sh
```

Descarga ffmpeg, ffprobe y Deno y comprueba su suma. Solo hace falta una vez.

```bash
bash scripts/probar.sh
```

Prepara el motor de descargas y compila una versión de prueba. De paso descarga
un video corto de YouTube para comprobar que funciona.

```bash
bash scripts/crear_dmg.sh
```

Los DMG quedan en `app-movil/dist/`.

La app no está notarizada: la primera vez, macOS puede pedir que la permitas en
Ajustes del Sistema › Privacidad y seguridad.

## iPhone y iPad

**Una sola vez, firma con tu cuenta:**

1. Abre `app-movil/ios/Runner.xcworkspace` en Xcode.
2. Elige el proyecto **Runner**, el objetivo **Runner** y la pestaña
   **Signing & Capabilities**.
3. En **Team** elige tu Apple ID.
4. En **Bundle Identifier** cambia `com.ejemplo.gestorDescargas` por uno tuyo,
   por ejemplo `com.tunombre.gestorDescargas`.
5. En el aparato activa Ajustes › Privacidad y seguridad › Modo de
   desarrollador.

**Compilar e instalar:** conecta el aparato por cable, toca «Confiar» y haz
doble clic en `instalador/Instalar Gestor de Descargas.command`. La primera vez
compila la app (tarda varios minutos).

Si la app no abre, en el aparato ve a Ajustes › General › VPN y gestión de
dispositivos y confía en tu cuenta.

Con un Apple ID gratuito la app caduca a los 7 días: vuelve a ejecutar el
instalador.

Después de cambiar el código, ejecuta `bash scripts/compilar_ios.sh` antes del
instalador; si no, instala la compilación anterior. Y antes de volver a crear un
DMG, ejecuta `scripts/probar.sh`.

## Instalador en Mac

El mismo `.command` instala en el Mac el DMG que hayas creado.

## Pruebas

```bash
flutter test
```

## Licencia

[GPL-3.0](LICENSE). Los componentes incluidos y sus licencias están en
[app-movil/licencias/AVISOS.txt](app-movil/licencias/AVISOS.txt).
