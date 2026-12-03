# LectorIncho

Plugin de [KOReader](https://koreader.rocks/) para leer novelas ligeras y manga en el Kindle.
Busca en sitios en español, descarga capítulos y los arma como libros para leer sin conexión.

Pensado para un Kindle Paperwhite (10.ª generación) con KOReader 2026.07 o más nuevo.

## Capturas

<p align="center">
  <img src="capturas/1-inicio.png" width="24%" alt="Inicio">
  <img src="capturas/2-populares.png" width="24%" alt="Populares">
  <img src="capturas/3-detalles.png" width="24%" alt="Detalles de la novela">
  <img src="capturas/4-capitulos.png" width="24%" alt="Capítulos">
</p>
<p align="center">
  <img src="capturas/5-lectura.png" width="24%" alt="Leyendo un capítulo">
  <img src="capturas/6-biblioteca.png" width="24%" alt="Biblioteca">
  <img src="capturas/7-manga.png" width="24%" alt="Manga populares">
  <img src="capturas/8-ajustes.png" width="24%" alt="Configuración">
</p>

Inicio · Populares · Detalles · Capítulos · Lectura · Biblioteca · Manga · Configuración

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

**Novelas:** SkyNovels, Novelas Topcur, MiraiK Novels, Anslid, Novel Translations, Novelas MTL, NOVA, Chikari (en inglés).

**Manga:** MangaDex (español e inglés), ManhwaWeb, Chikari (inglés), Weeb Central, ZonaTMO, ZonaTMO (.org), LectorTMO, LeerCapitulo, InManga y varios sitios Madara / MangaThemesia (Ajustes > Fuentes muestra la lista completa).

Cada sitio se puede apagar o sacar de la búsqueda en **Ajustes > Fuentes**.

### NOVA (novelasligeras.net)

NOVA está protegido por Cloudflare, que bloquea a lectores como el Kindle. Para usarlo hay que "prestarle" al Kindle el permiso de tu navegador:

1. En la computadora, conectada al **mismo Wi-Fi** que el Kindle, abre novelasligeras.net y pasa la verificación.
2. Exporta las cookies con la extensión **Get cookies.txt LOCALLY** y guarda el archivo como `koreader/lnreader/cookies/cookies.txt` en el Kindle.
3. Copia el User-Agent de ese navegador (búscalo como "what is my user agent") en una sola línea, en `koreader/lnreader/cookies/user-agent.txt`.

Solo funciona en ese Wi-Fi. Si NOVA deja de cargar (cambió tu internet o el sitio vuelve a pedir la verificación), repite la exportación.

### Fuentes de Rakuyomi (opcional)

Si también tienes instalado el plugin [Rakuyomi](https://github.com/hanatsumi/rakuyomi), LectorIncho puede usar **todas las fuentes de manga que tengas instaladas en Rakuyomi**. Rakuyomi hace de puente: busca y descarga, y LectorIncho guarda el capítulo en tu biblioteca y lo abre como cualquier otro manga.

- Actívalo en **Ajustes > Fuentes > RAKUYOMI > Usar fuentes de Rakuyomi** (viene apagado). Este grupo solo aparece si Rakuyomi está instalado.
- Cada fuente aparece como "Nombre (Rakuyomi)". La búsqueda funciona; "Populares" muestra lo que ya tienes en la biblioteca de Rakuyomi, y no hay portadas.
- Los capítulos descargados se **mueven** a la biblioteca de LectorIncho, así que Rakuyomi los verá como no descargados.
- Si lo apagas, solo se ocultan esas fuentes: tus capítulos, el progreso y los archivos `.sdr` se quedan.
- Si instalas o quitas fuentes en Rakuyomi, usa **Actualizar lista**.

LectorIncho no incluye código de Rakuyomi: solo le pide las cosas a Rakuyomi mientras está corriendo.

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
- **Descargas lentas o libros grandes:** apaga **Ajustes > Novelas > Imágenes en capítulos** (las novelas se bajan sin imágenes).
- **Publicidad del sitio en los capítulos** («Léelo en…», Discord, Patreon): activa **Ajustes > Novelas > Limpiar texto del sitio**; en **Frases a quitar…** puedes añadir las tuyas (una por línea).
- **Va lento:** activa **Ajustes > App > Registro de tiempos** y comparte el archivo `lnreader-timing.log` al reportarlo.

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
