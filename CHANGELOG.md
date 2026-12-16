# Changelog

## 0.101.1
- Historial: tocar una novela abre su Info (opción en Ajustes > Lectura)
- Aviso de espera al actualizar fuentes de Rakuyomi y Suwayomi

## 0.101.0
- Arreglado: KOReader se cerraba al abrir cualquier libro (faltaba importar Settings en screens/common.lua; 0.100.0)

## 0.100.0
- open_in_info_shortcut: historial opcional a pantalla de info

## 0.99.5
- Solo prueba

## 0.99.4
- Nuevo: Ajustes > App > «Rehacer libros de novelas» vuelve a generar los libros con los capítulos ya guardados, para aplicar la limpieza de texto actual. No descarga nada y conserva la posición de lectura.

## 0.99.3
- Con nuevos se pone a 0 al cambiar los grupos de traducción.
- Manga: la descarga se detiene si queda poco espacio libre.

## 0.99.2
- Arreglado: «Limpiar texto del sitio» ahora quita también las notas largas del traductor (frases que acaban en «:» o «...», como «NOVA:»).

## 0.99.1
- Nuevo: MangaPark (mangapark.cc), manga en inglés.

## 0.99.0
- Nuevo: AO3 (Archive of Our Own), obras en español e inglés, con cuenta opcional (Ajustes > Fuentes > Novelas > AO3 > Cuenta) para leer obras solo para usuarios.

## 0.98.0
- Nuevo: fuentes de un servidor Suwayomi en tu PC (Ajustes > Fuentes > Suwayomi): su biblioteca y todas sus fuentes de manga.
- Nuevo: «Probar esta fuente» en el menú de cada fuente.

## 0.97.2
- Manga: pasar al siguiente capítulo es unas 2 veces más rápido (en un Kindle PW4, de ~5 s a ~2.5 s). Si tienes Zen-pm, ya no frena la apertura de libros desde LectorIncho.

## 0.97.1
- Populares: si una fuente falla (por ejemplo NOVA con error 403), al cerrar el aviso se abre la lista de fuentes para elegir otra.

## 0.97.0
- Folders renamed to lectorincho (plugin, library, settings). Your novels and reading progress move by themselves on the first start.
- If you have 0.96 or older, install lectorincho.koplugin by hand once (delete koreader/plugins/lnreader.koplugin first). Self-update works again after that.
- MIT license.

## 0.96.1
- Hold a title and pick "Buscar en todas las fuentes" to search every turned-on source of that type (manga or novels).
- It ignores the "¿Dónde buscar?" ticks. Only sources turned off in Ajustes > Fuentes are skipped.

## 0.96.0
- Clearer site errors. If a site is blocked by Cloudflare (Chikari for now), the message says so and that it is usually temporary.
- "Too many requests" now tells you to wait a few minutes.
- "Buscar en todas las fuentes" lists failed sources by reason: no respondieron, bloqueadas por Cloudflare, cambiaron.
- "Probar fuentes" and the library check show "bloqueada" for blocked sites.

## 0.95.0
- Hold a title to search it or copy it. Works on Detalles, on covers in the Biblioteca, and on covers in search results or Populares.
- The menu has "Buscar en todas las fuentes" and "Copiar título".
- Biblioteca: the hold menu keeps "Marcar como terminada" and adds these two.

## 0.94.0
- Covers appear faster in lists, Inicio and Detalles, also after restarting KOReader.
- Covers in online lists are prepared in the background.

## 0.93.0
- Manga: closing a chapter now frees memory at once, so the Kindle stays smoother.
- "Capítulos a precargar" waits for the next chapter when the Kindle is low on memory.

## 0.92.0
- Behind-the-scenes improvements to "Registro de tiempos" (the timing log); nothing changes for you.

## 0.91.0
- New setting Ajustes > Novelas > "Limpiar texto del sitio" (off by default). When on, short site ads are left out of novels ("Únete a nuestro Discord", Patreon/Ko-fi, web addresses).
- "Frases a quitar…" lets you edit the list of phrases. "Restablecer" brings back the default list.
- To do: saved chapters keep the old text. The change reaches a book the next time it is rebuilt.

## 0.90.0
- New setting Ajustes > Novelas > "Imágenes en capítulos" (on by default). Off: new chapters download without pictures, so they are faster and smaller.
- Pictures you already have stay. "Bajar imágenes que faltan" still gets them by hand. Manga is not affected.

## 0.89.0
- Upload dates now also show for ZonaTMO.org, LectorTMO and LeerCapitulo.
- Books you already have get dates at their next update.

## 0.88.0
- Cleaner chapter list: each row shows the chapter name and, below it, the upload date ("hoy", "ayer", "hace 5 días", "24 nov").
- Upload dates work for MangaDex, Madara sites, MangaThemesia sites, Weeb Central, InManga, ZonaTMO, ManhwaWeb and Chikari. Books you already have get dates at their next update.
- Covers look nicer: they fill their box, with rounded corners and no black frame.
- Removed "Marcar leídos al cerrar el libro" and "Ver registro". Chapters are always marked read from where you stop. "Carpeta de la biblioteca" is safer: it warns you before switching.

## 0.86.0
- A chapter you mark as read by hand stays read when you close the book. Marking it unread by hand undoes this.

## 0.85.0
- Books are always EPUB. The "Formato del libro" setting is gone, because HTML and TXT lost italics, bold and pictures.
- Old HTML or TXT books still open. The next download turns them into an EPUB, and it warns you first that that book's position and bookmarks are lost.

## 0.84.0
- "Registro de tiempos" (Configuración > App) is much more complete, to help find what slows the Kindle down. Off by default.
- New "Enviar registro" shares a short code (and a QR) so the log can be passed on. "Ver resumen" shows a summary on the Kindle.

## 0.83.0
- New switch Configuración > App > "Cargar portadas" (on by default). Off: lists and Inicio show an icon instead of covers, and list covers are not downloaded.

## 0.82.0
- Shorter LectorIncho entry in KOReader's search menu, with 4 items: Abrir LectorIncho, Mi Biblioteca, Buscar novelas o manga, Buscar capítulos nuevos.
- The per-source entries and Configuración moved to the Inicio screen.

## 0.81.1
- Fix: the Kindle no longer falls asleep in the middle of a long download. It used to look like a frozen screen.

## 0.81.0
- Faster "Buscar capítulos nuevos" for more sources: Madara sites, Anslid, Chikari, InManga, MangaDex and ZonaTMO.

## 0.80.0
- Faster check for new chapters on Weeb Central. If many are new, it shows "6+": open the series and use "↻ Actualizar capítulos" to see them all.
- Groundwork so that "Continuar leyendo" and "Siguiente capítulo" can later add only the new chapters; no source uses it yet. Chapters are never removed.

## 0.79.1
- Fix: long chapter lists (for example 899 chapters) no longer fail with a timeout. They get more time to load.

## 0.79.0
- "Registro de tiempos" also records each chapter download. Off unless the setting is on.

## 0.78.0
- Manga: turning back on the first page opens the previous chapter at its last page. It downloads it again if it was deleted.
- New gesture action "LectorIncho: capítulo anterior (manga)".

## 0.77.2
- Behind-the-scenes fixes; nothing changes for you.

## 0.77.1
- Behind-the-scenes fixes; nothing changes for you.

## 0.77.0
- New source: Chikari, in English. The first English novel source, with about 3,000 novels, bold and italics kept.
- Also "Chikari Manga" for English manga, manhwa and manhua.
- Turn them on or off in Ajustes > Fuentes. If a chapter comes from several groups, use the "Grupos" line to keep one per number.
- Adult titles are not hidden on Chikari.

## 0.76.0
- New manga sources: MangaDex (Spanish chapters), MangaDex EN (English chapters) and ManhwaWeb (Spanish manhwa). Turn them on or off in Ajustes > Fuentes > Manga.
- MangaDex: many popular titles have no chapters there because of licensing, and opening one says so. Chapters from several groups show as separate rows: use the "Grupos" line.
- ManhwaWeb: "Populares" follows the site's own popularity order.
- Adult titles are not hidden on these three sources.

## 0.75.1
- Behind-the-scenes fixes; nothing changes for you.

## 0.75.0
- Updates now come from the plugin's new home: github.com/paranormalm/LIncho.koplugin. Ajustes > App shows the new link.
- Your books, chapters and progress are not touched.

## 0.74.0
- New: Ajustes > App > "Registro de tiempos" to measure how smooth the plugin is on the Kindle. Off by default.
- "Borrar registro" deletes the log. Your books, chapters and progress are not touched.

## 0.73.0
- Novels: "Descargar siguientes en segundo plano" is gone.
- To do: chapters it had downloaded but not yet added to the book are lost. Download them again.
- Manga: new "Capítulos a precargar" (Ajustes > Manga, 0 to 10, off by default). While you read, the next chapters download quietly in the background, only if Wi-Fi is already on.
- It respects "Espacio mínimo libre" and "Límite de manga". Jumping to the next chapter opens a preloaded one at once.

## 0.72.0
- Manga: "Capítulos al pulsar Leer" now downloads 1 chapter by default (was 3). If you already picked a number, it stays.

## 0.71.2
- MiraiK: chapter pictures now work. Before, most showed as a grey dot.
- MiraiK: the small butterfly between scenes becomes "* * *".
- To do: for MiraiK chapters you already downloaded, delete them and download again to get the pictures.
- Pictures hosted on i.ibb.co need a network that can reach it. Some internet providers block it. Setting DNS 1.1.1.1 on the router fixes that.

## 0.71.1
- SkyNovels: bold, italics and chapter pictures work again.
- To do: for novels you already have, use Capítulos > Descargar > "Imágenes que faltan…". It gets the pictures and rebuilds the book. Your reading position is kept.

## 0.71.0
- New: Capítulos > Descargar > "Imágenes que faltan…" (novels). It finds chapters missing their pictures, downloads them as small grey images and rebuilds the book. Text, read marks and position are not touched. Close the book first.
- SkyNovels: italics next to quotes or ¿ ¡ no longer show stray * and _ marks. Old chapters get this when the book is rebuilt.

## 0.70.0
- Status windows in system/game novels now show in a thin frame, in slightly smaller text. Anslid keeps their title.
- SkyNovels: "\[" and "\]" no longer show the backslash.
- To do: for Anslid chapters downloaded before this version, download them again to get the exact frames. Other old chapters get guessed frames when the book is rebuilt.

## 0.69.0
- Pictures inside chapters are saved smaller, so a picture never takes a whole page and the book opens faster.
- Long-press a picture to see it full screen.
- Only for chapters downloaded from now on.
- To do: chapters downloaded before 0.67.0 have no pictures. Delete them and download again.

## 0.68.1
- SkyNovels: the first chapter of a volume shows the chapter title as the heading again, with the volume line under it. Books already downloaded get this when rebuilt.

## 0.68.0
- Novelas Topcur, Novel Translations and Novelas MTL keep bold and italic text (and scene breaks) in chapters downloaded from now on. Their pictures are left out because they are only covers or ads.
- Any source: a line made only of marks like "****" or "=====" now shows as "* * *". Old books get this when rebuilt.
- Novelas Topcur: the "MÁS CAPÍTULOS" lines at the end are removed.

## 0.67.0
- Pictures inside chapters (SkyNovels illustrations, MiraiK, any source that has them) now download with the chapter and show in the book, centered and fit to the page.
- At most 40 pictures per chapter. If a picture fails, the chapter is still saved.
- Pictures are deleted with their chapter, and the Almacenamiento screen lists leftover picture folders.
- To do: chapters downloaded before this version have no pictures. Delete them and download again.

## 0.66.0
- Books look more like the web page: bold and italic text, scene breaks as "* * *", and the chapter's own title as the heading.
- SkyNovels: stray marks in the text are gone, and the "SOLO EN SKYNOVELS" line is removed.
- Works on chapters already downloaded, the next time the book is rebuilt.
- Anslid and NOVA keep bold and italics in chapters downloaded from now on.

## 0.65.1
- Inicio: with a "Continuar leyendo" card, the Novelas/Manga switch and the search box now sit in the middle of the free space instead of leaving a white gap.

## 0.65.0
- Inicio > "Continuar leyendo" (novels): if you are in the last chapter of the book, it now downloads the next chapters on its own, rebuilds the book and opens it at the first new chapter.
- If there is nothing new or no internet, you get a message and stay on Inicio. Manga is unchanged.

## 0.64.0
- Closing a book opened from LectorIncho now takes you back to the screen you opened it from, not KOReader's file browser. Progress and read marks are saved first.
- Books opened from the file browser or History close as before. Works for manga too.
- New setting Ajustes > Lectura > "Al cerrar, volver a LectorIncho" (on by default).

## 0.63.0
- Detalles > "Leer" with nothing downloaded no longer asks questions. It downloads the next chapters and opens the book at once.
- New setting "Capítulos al pulsar Leer": Novelas (default 10) and Manga (default 3). Choices: 1 / 3 / 5 / 10 / 20 / Preguntar.
- A failed download still shows its message with "Reintentar".

## 0.62.0
- New Configuración screen on Inicio with 6 tiles: Novelas, Manga, Lectura, Fuentes, Almacenamiento, App. Each tile opens a clean full-screen list. Hold a row for its help.
- The KOReader menu > LectorIncho > Configuración shows the same groups. No setting was renamed.

## 0.61.0
- New manga storage limit: Ajustes > Biblioteca y app > Almacenamiento > "Límite de manga" (No / 1 / 2 / 4 GB, off by default).
- Over the limit, the oldest chapters you already READ are deleted. Read marks stay. Unread chapters and the open one are never deleted.

## 0.60.0
- New novel source NOVA (novelasligeras.net). The site needs a browser check, so it needs cookies copied from a browser.
- To do: pass the check on novelasligeras.net in a desktop browser on the same home Wi-Fi, export `cookies.txt` with "Get cookies.txt LOCALLY", and put it in `koreader/lnreader/cookies/cookies.txt`. Put that browser's User-Agent (one line) in `koreader/lnreader/cookies/user-agent.txt`.
- To do: redo the export when NOVA starts failing (new home internet address, or the site asks again). Away from that Wi-Fi it fails.
- Any other site with cookies in that file uses them too.

## 0.59.1
- Manga: a chapter read to its last page is now marked read when you close it or turn on to the next chapter. Closing in the middle changes nothing.

## 0.59.0
- Biblioteca, Almacenamiento, the new-chapter check and search open much faster with big libraries.
- A novel with damaged data no longer disappears. It shows in the Biblioteca as "⚠ <folder name>"; tap it for an explanation. Nothing is deleted.

## 0.58.0
- Inicio: the "Fuente" box is gone. A Novelas / Manga switch sits above the search box, and a filter icon in the search box shows how many sources are ticked. Tap it to choose where to search.
- "¿Dónde buscar?": "Listo" asks for at least one source.
- Populares: the tile shows the current source. Tap the source name at the top of the list to change it.

## 0.57.0
- New: hold a volume header in Capítulos for a menu: download the volume, mark it read or unread, or delete its downloaded chapters.
- At most 100 chapters per go (hold again for the rest). Chapters you already have are skipped.

## 0.56.0
- New: chapters are grouped by volume in Capítulos (for sources that give volumes, like SkyNovels and MiraiK). Tap a volume header to fold or unfold it.
- It opens with only the current volume unfolded. "Ir al actual" unfolds it if needed.
- Novels without volumes look as before.

## 0.55.0
- New: translation group filter for manga whose chapters repeat once per group (ZonaTMO and Rakuyomi sources). In Capítulos, tap the "Grupos" line.
- Choices: "Uno por número", "Solo los grupos marcados" or "Todos". Saved per manga.
- Hidden repeats do not count in totals. Downloaded, read or opened chapters are never hidden, and nothing is deleted.

## 0.54.0
- New: filter button in Mi Biblioteca. Sort by name, last read or new chapters, and show only unread, downloaded, with new chapters, or hide finished series. Your choice is saved.
- New: long-press a cover in Mi Biblioteca to mark a series as finished (or undo it). Finished series show a "FIN" tag and are skipped by "Buscar capítulos nuevos", so the check is faster.
- The new-chapter check now remembers how many new chapters each title had.

## 0.53.0
- New: Ajustes > Biblioteca y app > Almacenamiento shows how much space the library uses, the Kindle's free space, and every novel and manga sorted by size. Tap one to "Borrar leídos", "Conservar los últimos N" or "Borrar todos los descargados".
- New: "Limpiar restos" removes leftover files from crashes and from books that no longer exist. It always shows the list and asks first.
- Before a manga download, if the Kindle would be left with less than "Espacio mínimo libre" (default 200 MB), it asks first.

## 0.52.0
- New logo in the top-left corner of Inicio.
- Zen-os users can pick a LectorIncho icon in its icon picker.

## 0.51.2
- Fix: KOReader could crash (seen with Zen-os) when a manga opened the next chapter by itself after the last page.

## 0.51.1
- Fix: a novel marked "finished" goes back to "reading" when new chapters are added or when you open it away from its last page. Your position does not change.

## 0.51.0
- Manga: turning past the last page opens the next chapter. If it is not downloaded, it downloads first, then opens.
- New option in Configuración > Manga: "Pasar al siguiente capítulo al terminar" (on by default).

## 0.50.1
- Settings: every box inside a group starts with "‹ Volver" to go back one step. The title shows where you are.
- Fix: the help hint no longer repeats each time you tap an on/off option.

## 0.50.0
- Settings are now grouped: Lectura, Descargas, Manga, Fuentes and Biblioteca y app. Hold an option to read what it does.
- The KOReader menu has the same groups under LectorIncho > Configuración.
- Your settings, books and reading progress stay as they were.

## 0.49.0
- Manga with very tall pages (webtoon strips): the first time you open one, it switches to continuous view with a short note. A view you pick yourself is never changed.
- New setting "Manga: tiras largas en modo continuo" (on by default).

## 0.48.0
- New setting "Manga: aligerar páginas grandes" (off by default). Big manga pages are shrunk while downloading, so they turn much faster. Downloads take a bit longer.
- Chapters already downloaded don't change.

## 0.47.1
- Manga downloads: a page that arrives cut off or as a web page instead of an image is downloaded once more.
- Clearer errors for page types KOReader can't show, and for anti-bot pages.
- A chapter with no pages is never saved as an empty file.

## 0.47.0
- Mark chapters read or unread by hand: long-press a chapter for "Marcar como leído / no leído", "Marcar leídos del 1 al N" and "Eliminar descargado". The "Marcar" button does a range (for example 1-40).
- Chapter screen: the four actions (Actualizar, Descargar, Marcar, Eliminar) are always visible, with one summary line and a clearer legend.
- The chapter list opens on the page of your current chapter. "Ir al actual" jumps back to it.

## 0.46.1
- Faster book building, about 25% quicker on a 150-chapter book. The text is the same.

## 0.46.0
- Chapters are now marked read when you close a novel: every chapter before the one you are in counts as read. Closed on the last page: the whole book counts as read.
- Read chapters stay in the open book until you delete it, so adding chapters never moves your position.
- New setting "Marcar leídos al cerrar el libro" (on by default).
- Inicio: "Continuar leyendo" shows read chapters out of all of them ("30/2000 leídos").

## 0.45.0
- New setting "Descargar siguientes en segundo plano": Apagado (default) / 3 / 5 / 10 chapters.
- When on, the next chapters download quietly while you read a novel and few chapters are left, only if Wi-Fi is already on.
- The new chapters join the book when you close it. Position, bookmarks and highlights are kept. Manga is not included.

## 0.44.0
- New gesture / Zen-os action "LectorIncho: siguiente capítulo", for use while reading a novel. It downloads the next chapter and reopens the book at it. Position, bookmarks and highlights are kept.
- Only runs when you call it. No internet or no new chapter: a short message and the book stays as it was.
- Manga: opens the next chapter (downloads it first if needed).

## 0.43.0
- Inicio: the big title and footer are gone.
- "Continuar leyendo" is now a large card at the top with cover, title, author, a short synopsis and your progress. Tap it to keep reading.

## 0.42.0
- Source screen is simpler: it only chooses the source in use.
- New line under the Inicio search box: "Buscar en X de Y fuentes ›" opens "¿Dónde buscar?", a checklist of sources with Todas / Ninguna / Listo.

## 0.41.0
- New source screen: full screen with Novelas / Manga tabs and sources in two columns. The source in use is black.
- "Elegir" mode: tap a source to use it. "Búsqueda" mode: tap a source to include it in the Inicio search or remove it.
- The last source of a kind can't be removed from search.

## 0.40.0
- Optional link to the Rakuyomi plugin. If Rakuyomi is installed, Ajustes > Fuentes shows "Usar fuentes de Rakuyomi" (off by default) and "Actualizar lista".
- When on, each Rakuyomi source appears as a manga source named "<name> (Rakuyomi)". Search works. No covers.
- Chapters downloaded this way are moved into the LectorIncho library, so Rakuyomi then sees them as not downloaded.
- Clear messages when Rakuyomi is missing, off or not running. Turning it off only hides its sources.

## 0.39.0
- 7 new Spanish manga sources: Asia Lotus, ByMichi Scan, Cerberus Series, Neko Scans, Rakuen Translations, Uchuujin Projects, Under Translations.
- Each has its own on/off, search toggle and editable address in Ajustes > Fuentes.

## 0.38.0
- 9 new Spanish manga sources: Dragon Translation, House of Otakus, Inmortal Scan, Inventario Oculto, Kazokuden, Marmota, Ragnarok Scanlation, Taurus Fansub, Yuri Online.
- Paid and scheduled chapters are skipped. Each has its own on/off, search toggle and editable address in Ajustes > Fuentes.
- House of Otakus also has novels: their chapters say so instead of downloading.

## 0.37.0
- New manga source: LectorTMO (Spanish), with browse list, search and every chapter. Editable address in Ajustes > Fuentes.
- Search shows titles only, without covers.

## 0.36.0
- New manga source: ZonaTMO (.org), Spanish. It is a separate site from ZonaTMO, which is unchanged.
- When several groups upload the same chapter, each shows with its group name. Novels are hidden. Editable address in Ajustes > Fuentes.

## 0.35.0
- New manga source: InManga (Spanish). Very old chapters whose images are gone show a clear message instead of failing. Editable address in Ajustes > Fuentes.

## 0.34.0
- New manga source: LeerCapitulo (Spanish). Downloads are a bit slow because the site limits requests. Editable address in Ajustes > Fuentes.

## 0.33.0
- New manga source: ZonaTMO (Spanish). Light novels listed there are hidden. Editable address in Ajustes > Fuentes.

## 0.32.0
- Settings look: on Inicio, rows are grouped under LECTURA / FUENTES / BIBLIOTECA Y APP, and each row shows its current value.
- The KOReader menu shows the same values. Shorter names: "Al terminar un libro", "Ocultar del historial de KOReader".

## 0.31.0
- The Inicio search box now searches every source that is on and has "Incluir en búsqueda", of the same kind (novels or manga), with a progress card. Cancel keeps what was found.
- Results come in one list with the site name under each title. Sites that fail are named.

## 0.30.0
- Ajustes > Fuentes lists every source, grouped Novelas / Manga. Each one can be turned on or off, and included in search. Saved books keep working.
- Weeb Central and new sources have an editable site address with "Restaurar dirección".

## 0.29.0
- New novel source: Novelas MTL (Spanish), with popular list, search, details and chapters.
- Posts that hold several chapters are one entry. Novels whose chapters moved to another site say where.

## 0.28.0
- New novel source: Novel Translations (Spanish), with popular list, search, details and chapters.
- Chapters only posted as Google Drive batches are not listed.

## 0.27.0
- New novel source: Anslid (Spanish), with popular list, search, details and chapters.
- Paid (locked) chapters are not listed. A novel with only paid chapters says so.

## 0.26.1
- New name: LectorIncho (Inicio title, KOReader menu, plugin list, gesture action name). Your books and settings are unchanged.

## 0.26.0
- Biblioteca: tabs "Todo · Novelas · Manga" under the title. They show only when you have both kinds. The last tab you used is remembered.
- The source picker groups sites under "NOVELAS" and "MANGA".
- Inicio, search and Detalles say whether a title is a novel or manga. "Continuar leyendo" for a manga with nothing downloaded says "Sin capítulos descargados".

## 0.25.1
- Manga: tapping a chapter in Capítulos now opens that chapter. If it is downloaded, it opens right away.
- Manga downloads keep the Kindle awake, and the progress card shows "Página N de M".
- Fix: a possible error on "Leer" for manga.

## 0.25.0
- New manga source: Weeb Central (English). It works in sources, Populares, search, the Biblioteca and "Probar fuentes".
- Each manga chapter is its own file, so nothing is rebuilt when you download more.
- Downloads use the same "next 5/10/20" menu and progress card. Pages come at about one per second, so a 50-page chapter takes about a minute. If a page fails twice, the download stops and "Reintentar" continues from there.
- "Leer" and "Continuar leyendo" open the chapter you were reading, or the next unread one.
- Closing a chapter on its last page deletes it or asks (as you set), and marks it read.

## 0.24.1
- Fix: the update check no longer fails with "HTTP 403" when GitHub's hourly limit is used up. If it still fails, it says to try again in an hour.

## 0.24.0
- Books by volume: when "after reading" is auto or ask, a book holds only the current volume (long volumes are cut at 150 chapters). The next volume becomes the next book. With "off", nothing changes.
- SkyNovels and MiraiK Novels now save each chapter's volume. Novelas Topcur has no volumes: books of 150 chapters.
- Downloading chapters of a later volume no longer rewrites the current book.
- A new book that shares no chapter with the old one deletes the old book first, so it never opens at the old book's last page.

## 0.23.0
- New progress card instead of the plain message box: novel title, "Capítulo 3 de 10", a thin bar and "Toca para cancelar". It is light for the Kindle screen.
- The same card is used for building books, installing, the new-chapter check, "Probar fuentes" and loading lists.

## 0.22.0
- Faster chapter lists, Biblioteca, search results and "load more".
- Your saved data and reading progress are unchanged.

## 0.21.0
- The plugin now remembers when you last read each novel and which chapter was open when you closed the book.
- Inicio: "Continuar leyendo" shows the chapter and when, for example "37 % leído · cap. 12 · hace 2 días".
- Detalles shows "Leído hace 2 días · cap. 12". Capítulos marks opened but unfinished chapters as "ABIERTO". The Biblioteca list shows "· hace 2 días".
- Old novels show nothing new until you next close one of their books.

## 0.20.1
- Swiping down from the top edge now works inside the plugin screens: it opens the KOReader menu, Zen-os or your own gesture, like in the file browser.
- Biblioteca and search no longer close on a swipe down from the top edge.

## 0.20.0
- Clear messages when a site fails: "Sin conexión a internet", "<site> no responde" (try later) or "<site> cambió" (the plugin needs an update).
- An empty Populares list now says the site changed. An empty search still says "Sin resultados".
- New setting "Probar fuentes": tests each site and lists "funciona" / "no responde" / "cambió" / "sin internet". It only reads and can be cancelled.

## 0.19.0
- "Descargar rango" (and "Leer" with nothing downloaded) now opens a menu: "Siguientes 5 / 10 / 20" or "Elegir rango…".
- A chapter that fails is tried once more after a short pause.
- If it still fails, the download stops there (no gaps) and offers "Reintentar", which continues from that chapter.

## 0.18.0
- Biblioteca: new button (circular arrows, top right) checks every saved novel for new chapters and lists the ones that have them ("+5"). Tap a row to open the novel and update it.
- Also in the KOReader menu: "Buscar capítulos nuevos".
- Nothing is downloaded or saved by the check. Sites that fail are listed as "falló". Tap the progress message to cancel.

## 0.17.1
- Inicio: "Configuración" now has "Buscar actualizaciones" at the end, and the footer shows the plugin version.

## 0.17.0
- New menu item "Buscar actualizaciones": checks GitHub for a newer version and installs it with one tap, then asks to restart KOReader.
- If anything fails, the current version stays as it was.
- Your library, reading progress and settings are not touched by updates.

## 0.16.0
- New source: MiraiK Novels. Populares shows recently updated novels. Search only shows novels that can be read online.
- Novels with more than one volume show the volume name before each chapter name.
- Pictures in MiraiK chapters are not kept yet.

## 0.15.0
- Biblioteca, search and Populares now look like Inicio, Detalles and Capítulos, with a back arrow, grid/list switch, novel count and framed covers.
- Tap "Página x de y" to jump to a page.
- Covers already shown are kept, so going back a page is faster.

## 0.14.0
- Faster: screens open and close with less screen flashing.
- Faster: the chapters screen and covers load quicker.

## 0.13.0
- New chapters screen with a "Gestionar" panel and 10 chapters per page.

## 0.12.1
- Fix: 0.12.0 crashed when opening the details screen.

## 0.12.0
- New novel details screen with its own icons.

## 0.11.0
- New Inicio screen with its own icons.
- "Continuar leyendo" shows the percentage read of the current book.

## 0.10.0
- Behind-the-scenes fixes; nothing changes for you.
- To do: delete the old plugin folder before copying this version.

## 0.9.1
- Behind-the-scenes fixes; nothing changes for you.

## 0.9.0
- First numbered version. The version number shows in Options and at the bottom of the KOReader menu.
- Old libraries are converted once, on first read. Finding one novel no longer reads the whole library.
- Already included before numbering: Inicio screen, grid/list browser, Detalles screen, "Continuar", Zen-os action, read/download badges.
