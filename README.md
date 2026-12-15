# LectorIncho

Plugin de [KOReader](https://koreader.rocks/) para leer novelas ligeras y manga en el Kindle.
Busca en sitios en español, descarga capítulos y los arma como libros para leer sin conexión.

Pensado para un Kindle Paperwhite (10.ª generación) con KOReader 2026.07 o más nuevo.

<p align="center"><img src="capturas/demo.gif" width="300" alt="LectorIncho en el Kindle"></p>

> **English:** a [KOReader](https://koreader.rocks/) plugin to search, download and read light novels and manga
> offline on a Kindle (tested on a Paperwhite 10). Chapters become EPUB books with reading progress, a library,
> "continue reading" and self-update. Mostly Spanish sites, plus MangaDex, Weeb Central and Chikari in English,
> and any manga source you have in [Rakuyomi](https://github.com/hanatsumi/rakuyomi) or on a [Suwayomi](https://github.com/Suwayomi/Suwayomi-Server) server.
> Install: copy `lectorincho.koplugin` from [Releases](https://github.com/paranormalm/LIncho.koplugin/releases)
> into `koreader/plugins/` and restart KOReader. The menus are in Spanish. MIT license.
> Not related to the LNReader Android app (some novel sources are adapted from its plugins).

## Pantallas

### Inicio

<img src="capturas/1-inicio.png" width="200" align="right" alt="Inicio">

- **Continuar leyendo**: la última novela con su portada y progreso. Un toque y sigue donde quedaste; si ya leíste todo lo descargado, baja los capítulos siguientes y abre ahí.
- Cambia entre **Novelas** y **Manga**.
- **Buscar** en varios sitios a la vez (el embudo elige en cuáles).
- Accesos a **Biblioteca**, **Populares** y **Configuración**.

<br clear="right">

### Populares

<img src="capturas/2-populares.png" width="200" align="right" alt="Populares">

- Lo más leído de cada sitio, con portadas.
- Toca el título de arriba para cambiar de sitio.
- Mantén pulsado un título para buscarlo en otros sitios o copiarlo.

<br clear="right">

### Detalles de la novela

<img src="capturas/3-detalles.png" width="200" align="right" alt="Detalles">

- Portada, autor, estado, géneros y descripción.
- **Guardar** la agrega a tu biblioteca.
- **Leer** pregunta cuántos capítulos bajar (siguientes 5/10/20 o un rango) y abre el libro.

<br clear="right">

### Capítulos

<img src="capturas/4-capitulos.png" width="200" align="right" alt="Capítulos">

- Todos los capítulos, con marcas de **leído**, **abierto** y **descargado**.
- **Actualizar** busca capítulos nuevos, **Descargar** baja los que elijas, **Marcar** los da por leídos o no leídos y **Eliminar** borra los descargados que elijas.

<br clear="right">

### Lectura

<img src="capturas/5-lectura.png" width="200" align="right" alt="Lectura">

- Los capítulos se arman como un libro EPUB, con negritas, cursivas e imágenes, para leer sin conexión.
- Tu progreso marca los capítulos leídos al cerrar el libro.

<br clear="right">

### Biblioteca

<img src="capturas/6-biblioteca.png" width="200" align="right" alt="Biblioteca">

- Tus novelas y mangas guardados, con portada y capítulos descargados.
- El botón de flechas revisa **capítulos nuevos** en toda la biblioteca de una vez.
- Filtros y orden: por nombre, recientes o con nuevos.

<br clear="right">

### Manga

<img src="capturas/7-manga.png" width="200" align="right" alt="Manga">

- Lo mismo para manga: buscar, populares, biblioteca.
- Un archivo `.cbz` por capítulo, con **precarga** opcional del siguiente mientras lees.

<br clear="right">

### Configuración

<img src="capturas/8-ajustes.png" width="200" align="right" alt="Configuración">

- Opciones de **Novelas**, **Manga** y **Lectura**.
- **Fuentes**: enciende o apaga cada sitio.
- **Almacenamiento**: espacio usado, borrar restos y límite para el manga.
- **App**: versión; el plugin **se actualiza solo** desde GitHub.

<br clear="right">

## Sitios

**Novelas:** SkyNovels, Novelas Topcur, MiraiK Novels, Anslid, Novel Translations, Novelas MTL, NOVA, Chikari (en inglés), AO3 (español e inglés; cuenta opcional en Ajustes > Fuentes > Novelas > AO3 > Cuenta).

**Manga:** MangaDex (español e inglés), ManhwaWeb, Chikari (inglés), Weeb Central, Mangapill, MangaPark (inglés), ZonaTMO, ZonaTMO (.org), LectorTMO, LeerCapitulo, InManga y varios sitios Madara / MangaThemesia (Ajustes > Fuentes muestra la lista completa).

Cada sitio se puede apagar o sacar de la búsqueda en **Ajustes > Fuentes**.

### NOVA (novelasligeras.net)

NOVA está protegido por Cloudflare, que bloquea a lectores como el Kindle. Para usarlo hay que "prestarle" al Kindle el permiso de tu navegador:

1. En la computadora, conectada al **mismo Wi-Fi** que el Kindle, abre novelasligeras.net y pasa la verificación.
2. Exporta las cookies con la extensión **Get cookies.txt LOCALLY** y guarda el archivo como `koreader/lectorincho/cookies/cookies.txt` en el Kindle.
3. Copia el User-Agent de ese navegador (búscalo como "what is my user agent") en una sola línea, en `koreader/lectorincho/cookies/user-agent.txt`.

Solo funciona en ese Wi-Fi. Si NOVA deja de cargar (cambió tu internet o el sitio vuelve a pedir la verificación), repite la exportación.

### Fuentes de Rakuyomi (opcional)

Si también tienes instalado el plugin [Rakuyomi](https://github.com/hanatsumi/rakuyomi), LectorIncho puede usar **todas las fuentes de manga que tengas instaladas en Rakuyomi**. Rakuyomi hace de puente: busca y descarga, y LectorIncho guarda el capítulo en tu biblioteca y lo abre como cualquier otro manga.

- Actívalo en **Ajustes > Fuentes > RAKUYOMI > Usar fuentes de Rakuyomi** (viene apagado). Este grupo solo aparece si Rakuyomi está instalado.
- Cada fuente aparece como "Nombre (Rakuyomi)". La búsqueda funciona; "Populares" muestra lo que ya tienes en la biblioteca de Rakuyomi, y no hay portadas.
- Los capítulos descargados se **mueven** a la biblioteca de LectorIncho, así que Rakuyomi los verá como no descargados.
- Si lo apagas, solo se ocultan esas fuentes: tus capítulos, el progreso y los archivos `.sdr` se quedan.
- Si instalas o quitas fuentes en Rakuyomi, usa **Actualizar lista**.

LectorIncho no incluye código de Rakuyomi: solo le pide las cosas a Rakuyomi mientras está corriendo.

### Servidor Suwayomi (opcional)

Si tienes [Suwayomi](https://github.com/Suwayomi/Suwayomi-Server) en tu PC, LectorIncho puede usar **todas las fuentes de manga instaladas en Suwayomi** y tu **biblioteca de Suwayomi**. Los capítulos se guardan en tu biblioteca y se abren como cualquier otro manga.

- En **Ajustes > Fuentes > Suwayomi > Servidor** escribe la dirección del PC en tu Wi-Fi, por ejemplo `192.168.1.10:4567` (en el Kindle no sirve `127.0.0.1`). Si Suwayomi pide usuario: `usuario:clave@192.168.1.10:4567`. Déjala vacía para apagarlo.
- Aparecen "Suwayomi: Biblioteca" y una fuente "Suwayomi: …" por cada fuente de Suwayomi. Si instalas o quitas fuentes allí, usa **Actualizar lista de Suwayomi**.
- La primera vez que bajas un capítulo tarda más: Suwayomi lo está pidiendo al sitio. El PC debe estar encendido.

## Instalar

1. Descarga `lectorincho.koplugin.zip` desde [Releases](https://github.com/paranormalm/LIncho.koplugin/releases).
2. Descomprímelo y copia la carpeta `lectorincho.koplugin` a `koreader/plugins/` en el Kindle.
   El nombre de la carpeta debe quedar igual, o KOReader no la carga.
3. Reinicia KOReader.
4. Ábrelo desde el menú de búsqueda (lupa) > **LectorIncho** > **Abrir LectorIncho**.

## Actualizar

En **Ajustes > App > Buscar actualizaciones**. Tus novelas, el progreso y los archivos `.sdr` no se tocan.

Desde la versión 0.97.0 las carpetas se llaman `lectorincho` (antes `lnreader`). **Si tienes la 0.96 o anterior,
instala a mano una vez** (como en [Instalar](#instalar)); luego la actualización automática vuelve a funcionar.
LectorIncho cambia de nombre las carpetas viejas solo, con tus novelas y su progreso, y pide reiniciar KOReader.

## Problemas

- **Un sitio no carga:** prueba **Ajustes > Fuentes > Probar fuentes** (o **Probar esta fuente** dentro del menú de cada fuente). Dice si es tu internet, el sitio caído o un cambio del sitio.
- **Descargas lentas o libros grandes:** apaga **Ajustes > Novelas > Imágenes en capítulos** (las novelas se bajan sin imágenes).
- **Publicidad del sitio en los capítulos** («Léelo en…», Discord, Patreon): activa **Ajustes > Novelas > Limpiar texto del sitio**; en **Frases a quitar…** puedes añadir las tuyas (una por línea).
- **Va lento:** activa **Ajustes > App > Registro de tiempos** y comparte el archivo `lectorincho-timing.log` al reportarlo.

Reporta problemas en [Issues](https://github.com/paranormalm/LIncho.koplugin/issues).

## Agradecimientos

LectorIncho existe gracias a estos proyectos:

- [KOReader](https://github.com/koreader/koreader): el lector sobre el que corre todo el plugin.
- [LNReader / lnreader-plugins](https://github.com/LNReader/lnreader-plugins): las fuentes de novelas (SkyNovels, Novelas Topcur, MiraiK Novels, Anslid, Novel Translations, Novelas MTL) son adaptaciones de sus plugins.
- [Keiyoushi / extensions-source](https://github.com/keiyoushi/extensions-source): de aquí se adaptaron ZonaTMO, ZonaTMO (.org), LectorTMO, LeerCapitulo, InManga y el código común para los sitios Madara y MangaThemesia.
- [Aidoku / sources](https://github.com/Aidoku-Community/sources): la fuente Weeb Central.
- [Rakuyomi](https://github.com/hanatsumi/rakuyomi): se usa **solo como puente** para sus fuentes (no incluimos su código). También nos dio la idea del límite de espacio para manga.
- [Mihon](https://github.com/mihonapp/mihon) (antes Tachiyomi): ideas para el filtro de grupos de traducción, los filtros y el orden de la biblioteca, y marcar una serie como terminada.
- [apikomicreader.koplugin](https://github.com/ivo-hr/apikomicreader.koplugin): lo consultamos como referencia para elegir nuevas fuentes de manga.

## Licencia

MIT. Ver [LICENSE](LICENSE).
