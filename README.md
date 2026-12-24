# Descarga+

App para Mac, iPhone y iPad que descarga video y audio de YouTube y otros
sitios, usando [yt-dlp](https://github.com/yt-dlp/yt-dlp). Todo ocurre en el
propio aparato, sin servidor.

Descarga solo contenido que tengas derecho a guardar.

## Qué hace

- Varias direcciones en cola, que se bajan de una en una. Puedes agregar más mientras descarga, quitarlas o reintentar.
- Listas de reproducción: eliges qué videos entran en la cola.
- En iPhone y iPad aparece en el menú **Compartir** de otras apps.
- Carpeta a elegir en cada descarga, para separar por ejemplo música y videos.
- Elección de calidad o solo audio.
- Los últimos 5 descargados a la vista, y un historial de hasta 100.
- En iOS 26 o posterior sigue descargando al salir de la app.

| | Mac | iPhone y iPad |
|---|---|---|
| Calidad máxima | La del video | 4K solo si el aparato decodifica AV1; si no, 1080p |
| Carpeta | La que elijas | Archivos › Descarga+ |

## Qué necesitas

- Un Mac con macOS 14 o posterior y Xcode, abierto al menos una vez.
- [Flutter](https://docs.flutter.dev/get-started/install/macos) 3.47.9 o posterior.
- Para iPhone o iPad: un Apple ID añadido en Xcode › Settings › Accounts.

La app no está en ninguna tienda: cada persona la compila y la firma.
Probada en un Mac con Apple Silicon; la versión Intel se compila pero no se ha
ejecutado.

## 1. Descargar el proyecto

```bash
git clone https://github.com/TheFhersc/gestor-descargas.git
```

```bash
cd gestor-descargas
```

## 2. Crear la app instaladora (una sola vez)

Haz doble clic en **`Crear instalador.command`**. Aparece
**Descarga+ - Instalar.app** en la misma carpeta.

- Si bajaste el proyecto como ZIP y macOS no deja abrirlo, ve a Ajustes del
  Sistema › Privacidad y seguridad y pulsa **Abrir de todos modos**.
- Si dice que no tiene permiso para ejecutarse, corre esto en la Terminal,
  dentro de la carpeta:

```bash
bash "Crear instalador.command"
```

Repite este paso si mueves la carpeta a otro sitio.

## 3. Usar la app

1. Ábrela con doble clic.
2. Elige una opción y pulsa **Compilar e instalar**.
3. Espera sin cerrar la ventana. La primera vez tarda bastante más.

| Opción | Qué hace |
|---|---|
| **Mac** | Crea los `.dmg` (Apple Silicon e Intel) e instala la app en Aplicaciones |
| **Solo iPhone**, **Solo iPad**, **iPhone y iPad** | Compila, firma e instala en los aparatos que aparecen conectados |
| **Archivo .ipa** | Crea un `.ipa` sin firmar, para que otra persona lo firme |
| **Todo** | Las tres cosas |

Los archivos quedan en la carpeta `Instaladores` (botón **Abrir
Instaladores**). Si algo falla, **Ver el registro** muestra el motivo.

## Antes de instalar en iPhone o iPad

**Una sola vez, firma con tu cuenta:**

1. Abre `app-movil/ios/Runner.xcworkspace` en Xcode.
2. Elige el proyecto **Runner**, el objetivo **Runner** y la pestaña
   **Signing & Capabilities**.
3. En **Team** elige tu Apple ID.
4. En **Bundle Identifier** cambia `com.ejemplo.gestorDescargas` por uno tuyo,
   por ejemplo `com.tunombre.gestorDescargas`.

5. Repite los pasos 2 a 4 con el objetivo **Compartir** (el del menú
   Compartir). Su identificador debe ser el de la app más `.Compartir`, por
   ejemplo `com.tunombre.gestorDescargas.Compartir`.

Si falta este paso, la app instaladora avisa y ofrece abrir Xcode.

Además, en cada aparato:

1. La primera vez conéctalo por cable, desbloquéalo y toca «Confiar». Después
   también aparece por Wi-Fi; si no lo ves, pulsa **Buscar aparatos**.
2. Activa Ajustes › Privacidad y seguridad › **Modo de desarrollador**.
3. Si la app no abre, ve a Ajustes › General › VPN y gestión de dispositivos y
   confía en tu cuenta.

Con un Apple ID gratuito la app caduca a los 7 días: vuelve a instalarla.

## Cómo se usa Descarga+

1. Pega una o varias direcciones, separadas con `;`.
2. Elige la calidad (o **Solo audio**) y, en **Guardar en**, la carpeta. Ahí
   mismo puedes crear una nueva.
3. Toca **Descargar**. Mientras baja puedes pegar otras y tocar **Agregar a la
   cola**. La **✕** quita un video y **Cancelar todo** detiene la cola.
4. Lo terminado aparece en **Descargados**; el icono del reloj muestra el
   historial. Quitar un video de la lista no borra el archivo.

**Listas:** al pegar el enlace de una lista (YouTube, o un álbum o set de
SoundCloud y Bandcamp) se abren sus videos con casillas. Si el enlace es un
video dentro de una lista, también puedes elegir **Solo este video**. Se leen
como máximo los primeros 200.

**Desde otra app (iPhone y iPad):** toca **Compartir** y elige **Descarga+**. En apps como TikTok, toca primero **Más** para abrir el menú de
iOS. La app se abre y descarga con la última calidad y carpeta que usaste. Si no
la ves, actívala en **Más** o **Editar acciones** de ese menú. Solo aparece
donde la otra app ofrece el menú de iOS y entrega un enlace.

La cola de espera se pierde si cierras la app.

En **Ajustes** están la carpeta general (solo Mac), los sitios compatibles y
**Buscar actualización** del motor, para cuando un sitio deje de funcionar.

## Licencia

[GPL-3.0](LICENSE). Los componentes incluidos y sus licencias están en
[app-movil/licencias/AVISOS.txt](app-movil/licencias/AVISOS.txt).
