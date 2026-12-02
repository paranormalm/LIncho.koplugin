# LectorIncho

Plugin de [KOReader](https://koreader.rocks/) para leer novelas ligeras y manga en el Kindle.
Busca en sitios en español, descarga capítulos y los arma como libros para leer sin conexión.

Pensado para un Kindle Paperwhite (10.ª generación) con KOReader 2026.07 o más nuevo.

## Qué hace

- **Buscar** en varios sitios a la vez, o ver los populares de cada uno.
- **Descargar** capítulos (siguientes 5/10/20 o un rango) y leerlos como un libro EPUB, con negritas, cursivas e imágenes.
- **Biblioteca** con portadas, progreso de lectura y "leído hace…".
- **Seguir leyendo** desde el inicio: si terminaste los capítulos descargados, baja los siguientes y abre ahí.
- **Capítulos nuevos**: revisa toda la biblioteca de una vez.
- **Manga**: un archivo `.cbz` por capítulo, con precarga opcional mientras lees.
- **Almacenamiento**: muestra el espacio usado, borra restos y puede poner un límite al manga.
- **Se actualiza solo** desde GitHub.

## Sitios

**Novelas:** SkyNovels, Novelas Topcur, MiraiK Novels, Anslid, Novel Translations, Novelas MTL, NOVA.

**Manga:** MangaDex (español e inglés), ManhwaWeb, Weeb Central, ZonaTMO, ZonaTMO (.org), LectorTMO, LeerCapitulo, InManga y varios sitios Madara / MangaThemesia (Ajustes > Fuentes muestra la lista completa).

Cada sitio se puede apagar o sacar de la búsqueda en **Ajustes > Fuentes**.

> NOVA usa Cloudflare: necesita cookies copiadas de tu navegador en `koreader/lnreader/cookies/` (`cookies.txt` y `user-agent.txt`).

## Instalar

1. Descarga `lnreader.koplugin.zip` desde [Releases](https://github.com/paranormalm/LIncho.koplugin/releases).
2. Descomprímelo y copia la carpeta `lnreader.koplugin` a `koreader/plugins/` en el Kindle.
   El nombre de la carpeta debe quedar igual, o KOReader no la carga.
3. Reinicia KOReader.
4. Ábrelo desde el menú de búsqueda (lupa) > **LectorIncho** > **Abrir LectorIncho**.

## Actualizar

En **Ajustes > App > Buscar actualizaciones**. Tus novelas, el progreso y los archivos `.sdr` no se tocan.

## Problemas

- **Un sitio no carga:** prueba **Ajustes > Fuentes > Probar fuentes**. Dice si es tu internet, el sitio caído o un cambio del sitio.
- **Va lento:** activa **Ajustes > App > Registro de tiempos** y comparte el archivo `lnreader-timing.log` al reportarlo.

Reporta problemas en [Issues](https://github.com/paranormalm/LIncho.koplugin/issues).
