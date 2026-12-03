# Changelog

## 0.96.1
- Hold a title > "Buscar en todas las fuentes" now searches every source of that title's type
  (manga or novels) that is turned on. It ignores the "¿Dónde buscar?" ticks and the Home
  Novelas/Manga switch; only sources turned off in Ajustes > Fuentes are skipped.

## 0.96.0
- Clearer source errors. When a site's Cloudflare asks for a browser check (Chikari right now),
  the message says the site is blocked by Cloudflare, that it is usually temporary, and that its
  browser cookies can be copied (as with NOVA). "Too many requests" now says to wait a few minutes.
- "Buscar en todas las fuentes": sources that failed are listed by reason (no respondieron,
  bloqueadas por Cloudflare, cambiaron) instead of all under "No respondieron".
- "Probar fuentes" and the library check show "bloqueada" for these sites.

## 0.95.0
- Hold a title to search it or copy it: on Detalles (the title at the top or next to the cover),
  on a cover in the Biblioteca, and on a cover in search results or Populares. The menu has
  "Buscar en todas las fuentes" (same search as Inicio, sources of the same type ticked in
  "¿Dónde buscar?") and "Copiar título" (KOReader's own clipboard: paste by holding any
  KOReader text box; it does not reach the Kindle browser).
- Biblioteca: the hold menu keeps "Marcar como terminada" and adds these two.

## 0.94.0
- Covers draw faster: each cover is now kept ready at the size it is shown (scaled, cropped,
  round corners) as a small PNG in cache/lnreader/covers/thumbs. Before, the original picture
  (often 300 KB-3 MB, up to ~1000x1500) was decoded and scaled again every time a list, Inicio or
  Detalles was drawn and the cover was no longer in the small memory cache, also after a restart.
- Online lists: a cover downloaded in the background is prepared in that same subprocess, so the
  screen only reads the small file when it repaints the cell.
- Up to 300 ready covers are kept (oldest removed once per session); a changed cover file or a new
  size makes a new one.
- Not changed yet, to measure first (Registro de tiempos: lnreader-timing.stats and the "lento"
  lines in lnreader-timing.log after reading a while with "Capítulos a precargar" on). Both run while
  reading, each time the manga preload finishes a chapter, and may cause a short hitch on a page turn:
  - With a manga storage limit (GB) set, `data/storage.mangaTotal` adds up every .cbz of every
    manga, file by file, before each preloaded chapter. Possible fix: keep the total and add only
    the new chapter after each download or delete.
  - Saving a preloaded chapter reads the whole metadata.json again (`Library.load(dir, true)` in
    preload's collect; hundreds of chapters for a long manga). Possible fix: reuse the copy in memory.
  - Other entries worth a look in the stats: `data/library.load`, `actions/download.build` and
    `screens/draw.coverImage` (this one should drop from the second time a cover is seen).
- Checked and already fine: list screens read each novel's summary.json, not its full
  metadata.json; metadata.json is kept decoded in memory and only read again if the file changes;
  the tall-strip check only reads 2 page sizes (no drawing) on a chapter's first open; icons use
  KOReader's own cache.

## 0.93.0
- Manga: closing a chapter now gives its pages' RAM back at once. KOReader keeps every decoded page
  in its page cache (up to ~40 % of the RAM free when it started, ~140 MB on a 512 MB Kindle) even
  after the book closes, and the next chapter never uses them. Novels and reloads are not touched;
  the last page seen still opens at once (KOReader keeps it on disk).
- "Capítulos a precargar": a chapter download waits for the next chapter if less than 64 MB of RAM
  is free (shrinking big pages needs ~40 MB; short on RAM, Linux could close KOReader itself).

## 0.92.0
- Registro de tiempos: "abrir libro" now shows where the time goes:
  pantallas (closing LectorIncho's screens), cierre (KOReader closing the open book and showing
  its "Abriendo" message), abrir (until the reader is ready) and 1ª pág (until the first page is shown).
- Registro de tiempos: new line "memoria tras cerrar" 5 s after closing a book: KOReader's RAM
  when the close began, 5 s later, and after a full Lua cleanup, plus KOReader's page cache. It shows
  whether the RAM that grows while reading manga is given back. RAM lines also show "caché usado/máximo".
  (Only with the log on: the cleanup may cost a short pause.)

## 0.91.0
- New setting Ajustes > Novelas > "Limpiar texto del sitio" (off by default). On: short site ad
  lines are left out of novel books ("Léelo en…", "Únete a nuestro Discord", Patreon/Ko-fi, a bare
  web address). Story sentences that only mention them stay.
- "Frases a quitar…" (same menu) opens the list to edit: one phrase per line; a short line that
  starts with one is removed (case and accents don't matter). "Restablecer" brings back the default list.
- Saved chapters keep the original text: changes reach a book the next time it is rebuilt (new chapters).

## 0.90.0
- New setting Ajustes > Novelas > "Imágenes en capítulos" (on by default). Off: new novel chapters
  download without pictures (faster, smaller books). Pictures you already have stay, and
  "Bajar imágenes que faltan" still gets them for one novel by hand. Manga is not affected.

## 0.89.0
- Upload dates now also come from ZonaTMO.org, LectorTMO and LeerCapitulo.
  Books you already have get dates at their next update.

## 0.88.0
- Chapter list is cleaner: each row shows the chapter name and, below it, the upload date
  ("hoy", "ayer", "hace 5 días", "24 nov", "3 oct 2025"). The "SIN LEER / LEÍDO / Descargado"
  words are gone: the number box and the circle already show them.
- Upload dates come from MangaDex, Madara sites, MangaThemesia sites, Weeb Central, InManga,
  ZonaTMO, ManhwaWeb and Chikari. Books you already have get dates at their next update.
- Covers look like ZenOS: every cover fills its box (the extra edge is trimmed, no white bars),
  with rounded corners and no black frame. With no image: a light gray rounded box.
- Removed "Marcar leídos al cerrar el libro": chapters are always marked read from where you
  stop. Turning it off stopped "eliminar leídos", delete-after-reading and the manga limit.
- Removed "Ver registro" (use "Enviar registro" or "Ver resumen").
- "Carpeta de la biblioteca" is safer: it refuses the plugin folder and, before switching, warns
  that your books stay in the old folder and shows how many are in each.

## 0.86.0
- A chapter you mark as read by hand stays read when you close the book, even if it is after
  where you stopped reading (before, closing the book unmarked it). Marking it unread by hand
  removes this. Other chapters still follow your reading position.

## 0.85.0
- Books are always EPUB. The "Formato del libro" setting (EPUB/HTML/TXT) is gone:
  HTML and TXT lost italics/bold, pictures and status boxes (TXT), and their chapter list
  did not match, so read marks and "last chapter" were not saved.
- Old .html/.txt books still open; the next download turns them into an EPUB
  (it warns first: that book's position and bookmarks are lost).

## 0.84.0
- Registro de tiempos, much more complete (Configuración > App > Registro de tiempos):
  when on, it measures every plugin function (calls, time, memory), RAM on every line
  (KOReader, Lua, free), a RAM sample every minute, page turns, and plugin warnings.
  Off from start-up it costs nothing.
- New "Enviar registro": uploads a summary + the newest lines to bpa.st (expires in 1 week)
  and shows a short code (and a QR) to pass on. "Ver resumen" shows the summary on the Kindle.

## 0.83.0
- New switch Configuración > App > "Cargar portadas" (on by default). Off: lists and the home
  screen show the books icon (or the title) instead of covers, and list covers are not downloaded.
  The cover inside each book stays, so KOReader's file browser still shows it.

## 0.82.0
- Shorter LectorIncho entry in KOReader's 🔍 (search) menu: one level with 4 items:
  Abrir LectorIncho, Mi Biblioteca, Buscar novelas o manga, Buscar capítulos nuevos.
  "Buscar novelas o manga" searches the same sources as the home search box.
  The per-source entries and Configuración left this menu; they are on the home screen.

## 0.81.1
- Fix: the Kindle no longer goes to sleep in the middle of a long download (it looked like a
  frozen screen). KOReader's "stay awake" flag does nothing on Kindle, so each chapter now counts
  as a touch. The Kindle sleeps normally once the download ends.

## 0.81.0
- Quick check for new chapters in more sources: Madara sites, Anslid, Chikari (novels and manga),
  InManga, MangaDex (Spanish and English) and ZonaTMO. Each checks with 1 request instead of 2.
  Other sources already get the full list in one request, so they keep the normal check.

## 0.80.0
- Quick check for new chapters (Weeb Central first): "Buscar capítulos nuevos" reads only the
  series page (1 request, no full list). If none of its newest chapters is known yet, the report
  shows "6+" (there may be more; open the series and use "↻ Actualizar capítulos").
- Ready for novel sources (none uses it yet): "Continuar leyendo" and "Siguiente capítulo" add only
  the new chapters at the end of the list. When the quick list may miss some, a box offers
  "↻ Actualizar" (full list, then goes on). Chapters are never removed.

## 0.79.1
- Long chapter lists get 60 s instead of 20-30 s before giving up (Weeb Central full list, Madara/Anslid
  chapter lists, JSON sources, updates). Fixes "sink timeout" on long series like Kingdom (899 chapters).
  Page and picture downloads keep their limits.

## 0.79.0
- "Registro de tiempos" now also logs each downloaded chapter ("bajar capítulo": network, pictures or
  pages, site pause, rest) and the whole download ("descarga total"). Off unless the setting is on.
- New PC/Kindle terminal tool `tests/dlspeed.sh` (not in the plugin zip): same chapters, plugin code vs curl.

## 0.78.0
- Manga: turning back on the first page opens the previous chapter at its last page (same
  setting as "Pasar al siguiente capítulo al terminar"). Downloads it again if it was deleted.
- New gesture action "LectorIncho: capítulo anterior (manga)": opens the previous chapter at page 1.

## 0.77.2
- Code cleanup: one shared cover function for all screens. No visible changes.

## 0.77.1
- Code cleanup: removed unused code. No visible changes.

## 0.77.0
- New source: Chikari (chikari.moe), in English. The first English novel source: about 3,000 novels
  (Shadow Slave, Lord of the Mysteries, Reverend Insanity…), with bold and italics kept.
  Also "Chikari Manga" for English manga, manhwa and manhua (pages are WebP).
  Turn them on or off in Ajustes > Fuentes > Novelas / Manga.
- Chikari Manga: a chapter from several groups shows once per group: use the "Grupos" line to keep one per number.
- Adult titles are not hidden on Chikari.

## 0.76.0
- New manga sources: MangaDex (Spanish chapters, from Spain and Latin America), MangaDex EN (English
  chapters) and ManhwaWeb (Spanish manhwa). Turn each on or off in Ajustes > Fuentes > Manga.
- MangaDex: many popular titles have no chapters there because of licensing; opening one says so.
  Pages use MangaDex's smaller "data-saver" files. Chapters from several groups show as separate rows:
  use the "Grupos" line to keep one per number.
- ManhwaWeb: "Populares" uses the site's own popularity order. Pages are WebP.
- Adult titles are not hidden on these three sources.

## 0.75.1
- Test release: checks that updates come from LIncho.koplugin. No changes.

## 0.75.0
- Updates now come from github.com/paranormalm/LIncho.koplugin (the new home of the plugin).
  Ajustes > App shows the new link. Nothing else changes: books, chapters and progress are not touched.

## 0.74.0
- New: Ajustes > App > "Registro de tiempos", to measure how smooth it is on the Kindle. Off by default.
  When on, it saves how long each slow step took: opening Home, Library, Details and Chapters
  (until painted), building the book, opening a book (until its first page shows), "Siguiente
  capítulo" (download included) and closing a book. File: koreader/lnreader-timing.log (max 256 KB,
  then the old one becomes .old). "Ver registro" shows it on the Kindle, newest first; "Borrar
  registro" deletes it. Books, chapters and progress are not touched.

## 0.73.0
- Novels: "Descargar siguientes en segundo plano" is gone (the background download near the end
  of a book). Its temporary folder and setting are deleted once at start. Chapters it had not yet
  added to the book are lost; download them again. Your books, chapters and progress are not touched.
- Manga: new "Capítulos a precargar" (Ajustes > Manga, 0 to 10, off by default). While a chapter is
  open, the next chapters download quietly in the background, one at a time, only with Wi-Fi already
  on. Tapping the screen does not stop it; closing the chapter does. Read chapters are skipped.
  It respects "Espacio mínimo libre" and "Límite de manga". A cut-off download leaves no broken file.
- Manga: the jump to the next chapter at the end opens a preloaded chapter at once. If that chapter
  is still downloading in the background, it is downloaded normally instead.

## 0.72.0
- Manga: "Capítulos al pulsar Leer" now downloads 1 chapter by default (was 3).
  If you already picked a number in the menu, it stays.

## 0.71.2
- MiraiK: chapter pictures work. Before, most showed as a grey dot (the site's "loading" image)
  and pictures at the top of a chapter (cover, illustrations) were missed.
- MiraiK: the small butterfly ornament between scenes becomes "* * *".
- MiraiK chapters you already downloaded keep the grey dot: delete them and download again.
- Pictures hosted on i.ibb.co (many MiraiK illustrations) need a network that can reach it.
  Some internet providers block it; setting DNS 1.1.1.1 on the router fixes that.

## 0.71.1
- SkyNovels: bold, italics and chapter pictures now really work (since 0.66.0 the plugin lost the
  note that SkyNovels text is Markdown, so books showed plain text and no pictures were found).
  For novels you already have: Capítulos > Descargar > "Imágenes que faltan…" downloads the
  pictures and rebuilds the book with bold and italics. Reading position is kept.

## 0.71.0
- Capítulos > Descargar > "Imágenes que faltan…" (novels): finds the chapters in your book that
  have pictures on the site but not in the book (downloaded before 0.67.0) or have big old ones
  (before 0.69.0), says how many, downloads them as small grey JPGs and rebuilds the book.
  The text, read marks and reading position are not touched. Close the book first.
- SkyNovels (e.g. El Señor de los Misterios): italics next to quotes or ¿ ¡ (“*Error*”,
  _¿Acaso…?_) no longer show their * and _ marks. Old chapters get it on the next rebuild.

## 0.70.0
- Status windows in system/game novels (e.g. Lector Omnisciente) show in a thin frame, in
  slightly smaller text. Anslid marks its windows: they keep their title (bold, centered).
  Other sites (SkyNovels): short one-sentence lines fully in [ ] and the "Label: value" lines
  under them are framed; long [ ] speeches, questions and [N/T] notes stay normal text.
- SkyNovels: "\[" and "\]" no longer show the backslash.
- Old chapters get guessed frames on the next book rebuild. Anslid chapters downloaded before
  0.70.0 lost the site's marks: download them again for the exact frames with title.
  TXT books have no frame (lines unchanged).

## 0.69.0
- Pictures inside chapters are saved as small grey JPGs: at most the screen width and about
  45% of the page height, so a picture never takes a whole page alone and the book opens faster.
  Long-press a picture to see it full screen. A picture that can't be converted is kept as it came.
- Only for chapters downloaded from now on (also background downloads). Chapters downloaded
  before 0.67.0 have no pictures at all: delete and download them again.

## 0.68.1
- First chapter of a volume (SkyNovels, e.g. El Señor de los Misterios cap. 1): the chapter title
  is the heading again, and the site's volume line ("Volumen 1 Payaso") goes in the small line
  under it. Already downloaded books pick this up the next time they are rebuilt.

## 0.68.0
- Novelas Topcur, Novel Translations and Novelas MTL keep bold and italic text (and scene breaks)
  in chapters downloaded from now on. Their pictures are left out: on these sites they are only
  the novel's cover repeated in every chapter, or ads.
- Any source: a line made only of `* - _ = ~` marks ("****", "=====") is shown as "* * *".
  Books already downloaded pick this up the next time they are rebuilt.
- Novelas Topcur: the "MÁS CAPÍTULOS (GRATIS Y PREMIUM)" lines at the end are removed.

## 0.67.0
- Pictures inside chapters (SkyNovels illustrations, MiraiK, any source that has them) are
  downloaded with the chapter and shown in the book, centered and fit to the page width.
  At most 40 per chapter; a picture that fails is skipped and the chapter is still saved.
- Also works for background downloads near the end of the book.
- Pictures are deleted with their chapter, and the Storage screen lists picture folders left
  without their chapter as leftovers.
- Chapters downloaded before this version have no pictures: delete and download them again.

## 0.66.0
- Books look like the web page: bold and italic text, scene breaks as "* * *", and the chapter's
  own title as the heading ("Capítulo 2: Situación") with "Volumen N" under it, instead of the
  list name plus a repeated title.
- SkyNovels: no more `**`, `_` or `![Image](…)` marks in the text; the "SOLO EN SKYNOVELS" line
  with broken letters and its invisible marks are removed. Pictures are left out for now.
- Works on chapters already downloaded: the book picks it up the next time it is rebuilt.
- Anslid and NOVA keep bold/italic in chapters downloaded from now on; MiraiK already did.

## 0.65.1
- Home: with a "Continuar leyendo" card, the Novelas/Manga switch and the search box now sit in the
  middle of the space between the card and the tiles, instead of leaving a white gap above them.
  Without a card, Home looks as before.

## 0.65.0
- Home > "Continuar leyendo" (novels): if you are in the last chapter of the book (or it was
  deleted after reading), it no longer reopens the same end. It uses chapters you already
  downloaded, or downloads the next ones ("Capítulos al pulsar Leer"; "Preguntar" = 10) with no
  questions, rebuilds the book and opens it at the first new chapter.
- Still in the middle of the book: opens as before. Stopped mid last chapter: the new chapters are
  added but you stay where you were. Nothing new on the site or no internet: a message, and you
  stay on Home. Manga unchanged.

## 0.64.0
- Closing a book opened from LectorIncho now goes back to the screen you opened it from
  (Home, Info or Capítulos; from Library, search or Populares: the novel's Info), not to
  KOReader's file browser. Back from Info/Capítulos leads to Home. Progress and read marks
  are saved first; the "delete finished book?" question still shows on top.
- Books opened from the file browser or History close as before. Works for manga too (the
  next-chapter jump keeps the screen). A restart of KOReader forgets it.
- Setting: Ajustes > Lectura > "Al cerrar, volver a LectorIncho" (on by default).

## 0.63.0
- Info > "Leer" with nothing downloaded: no more "how many?" menu and no "¿Abrir ahora?" box.
  It downloads the next chapters and opens the book (manga: the first unread chapter) at once.
- New setting "Capítulos al pulsar Leer": Novelas (default 10) and Manga (default 3), choices
  1 / 3 / 5 / 10 / 20 / Preguntar ("Preguntar" = the old menu). A failed or cancelled download
  still shows its message with "Reintentar"; a retry opens at the end too.

## 0.62.0
- New Configuración screen (Home): full screen with 6 tiles (Novelas, Manga, Lectura, Fuentes,
  Almacenamiento, App), each with an icon and a short value. A tile opens a clean full-screen list:
  name on the left, value, checkbox or "›" on the right; hold a row for its help; long lists page.
- Groups: Novelas = book format, background download. Lectura = after a book, read marks, history
  (they apply to manga too). Fuentes = Novelas / Manga / Rakuyomi lists + "Probar fuentes".
  Almacenamiento is its own group and opens as a full-screen list (size and free space on top).
  App = library folder, updates, GitHub (tap = QR code), version, logo.
- KOReader menu > LectorIncho > Configuración shows the same 6 groups. No setting was renamed.

## 0.61.0
- Manga storage limit: Ajustes > Biblioteca y app > Almacenamiento > "Límite de manga"
  (No / 1 / 2 / 4 GB, off by default). After a manga download, if the manga folders are over
  the limit, the oldest downloaded chapters that are already READ are deleted with their
  progress (.sdr); read marks stay. Never unread chapters or the open one. If only those are
  left, it just warns. The note shows in the download message.

## 0.60.0
- New novel source NOVA (novelasligeras.net). The site is behind Cloudflare, so it needs cookies
  copied from a browser: pass the check on novelasligeras.net in a desktop browser on the same
  home Wi-Fi, export `cookies.txt` with "Get cookies.txt LOCALLY", and put it in
  `koreader/lnreader/cookies/cookies.txt`; put that browser's User-Agent (one line) in
  `koreader/lnreader/cookies/user-agent.txt`. Redo the export when NOVA starts failing
  (new home internet address, or the site asks again). Away from that Wi-Fi it fails.
- Any site: when `cookies.txt` has cookies for a site, every request to it sends them and the
  User-Agent from `user-agent.txt`.

## 0.59.1
- Manga: a chapter read to its last page is now marked read when you close it, or when you
  turn past the end to the next chapter, also with "after reading" set to keep (off) and with
  "ask" when you keep it. Only that chapter is marked; closing in the middle changes nothing.
  Needs "Marcar leídos al cerrar el libro" on (default).

## 0.59.0
- Biblioteca, Almacenamiento, the new-chapter check and search badges open fast with big
  libraries: each novel folder now has a small `summary.json` (title, counts, cover, last read),
  so lists no longer read every chapter list. The full novel is read only when you open it.
  The summary is rebuilt by itself if it is missing or out of date; `metadata.json` is unchanged.
- A novel whose `metadata.json` and its copy are both damaged no longer vanishes: it shows in
  the Biblioteca as "⚠ <folder name>"; tap it for an explanation. Nothing is deleted.

## 0.58.0
- Home: the "Fuente" box is gone. A Novelas / Manga switch sits above the search box (only when
  both kinds have sources on), and a filter icon inside the search box shows how many sources
  are ticked; tap it to choose where to search (replaces the "Buscar en X de Y fuentes" line).
- "¿Dónde buscar?": "Listo" asks for at least one source.
- Populares: the tile shows the current source; in the list, tap the source name (▾) at the top
  to change it. The new list replaces the old one once it loads (if it fails, the old one stays).

## 0.57.0
- New: hold a volume header in Capítulos for a menu: "Descargar volumen (N sin descargar)",
  "Marcar volumen como leído" (or "no leído" when all are read), "Eliminar descargados del volumen (N)".
- Download skips chapters you already have; at most 100 per go (hold again for the rest).
- With the manga group filter on, only the chapters shown in the list are counted.

## 0.56.0
- New: chapters grouped by volume in Capítulos (sources that send volumes, e.g. SkyNovels,
  MiraiK). Each volume is a gray header with "N/total leídos"; its chapters are indented below.
  Tap a header to fold or unfold it; "Plegar todo" / "Desplegar todo" next to the legend.
- Opens with only the current volume unfolded. "Ir al actual" unfolds it if needed.
- Chapter numbers, "Marcar" ranges and long-press are unchanged. Novels without volumes look as before.
- Fold state is not saved (nothing new is written to your library).

## 0.55.0
- New: translation group filter for manga whose chapters repeat once per group (ZonaTMO .org,
  ZonaTMO, Rakuyomi sources). In Capítulos, tap the "Grupos" line (only shown with 2+ groups):
  "Uno por número" (one chapter per number, your ★ group first), "Solo los grupos marcados", or
  "Todos" (as before). Saved per manga.
- Hidden repeats do not count in totals, "N/total leídos", the new-chapter check, "Siguientes N",
  ranges, or the manga jump to the next chapter. Downloaded, read or opened chapters are never
  hidden; nothing is deleted and read marks stay.
- Manga saved before this version: the group is guessed from the chapter name until "Actualizar".

## 0.54.0
- New: filter button in Mi Biblioteca (next to the check button). Sort by name, last read or new
  chapters, and show only: unread, downloaded, with new chapters, or hide finished series. Works with
  the Todo/Novelas/Manga tabs. The choice is saved, and the count line shows the active filter.
- New: long-press a cover in Mi Biblioteca to mark a series as finished (or undo it). Finished
  series show a "FIN" tag and "Buscar capítulos nuevos" skips them, so the check is faster.
  Chapters, read marks and reading progress do not change.
- The new-chapter check now remembers how many new chapters each title had (used by the filter
  and sort). A title's number goes away when its chapter list changes.

## 0.53.0
- New: Ajustes › Biblioteca y app › Almacenamiento. Shows how much space the library uses, the
  Kindle's free space, and every novel and manga sorted by size. Tap one to "Borrar leídos",
  "Conservar los últimos N" or "Borrar todos los descargados" (same safe delete as before: the open
  book is never touched, read marks stay, a novel book is rebuilt).
- New: "Limpiar restos" removes files left half-written after a crash (.tmp), reading-progress
  folders (.sdr) of books that no longer exist, and an unfinished background download (its whole
  chapters are saved first). It always shows the list and asks first.
- New: before a manga download, if the Kindle would be left with less free space than
  "Espacio mínimo libre" (default 200 MB), it asks first ("Descargar igual" / "Cancelar").

## 0.52.0
- New logo: the angry cat photo, in the top-left corner of the Home screen.
- Zen-os shortcut icon: the plugin copies `lectorincho.svg` into KOReader's `icons` folder, so you
  can pick it in Zen-os's icon picker. An existing file with that name is never replaced.

## 0.51.2
- Fixed: KOReader could crash (seen with Zen-os) when a manga opened the next chapter by itself after
  the last page. The same fix covers the "Siguiente capítulo" gesture. (The code change shipped
  inside the 0.51.1 zip by mistake; this entry and an emulator check make it official.)

## 0.51.1
- Fixed: a novel marked "finished" (by KOReader or ZenOS at the end of the book) goes back to
  "reading" when new chapters are added to it, and when you open it and it is not on its last page.
  Your reading position does not change. Manga chapters are not affected.

## 0.51.0
- Manga: turning past the last page of a chapter opens the next one. If it is not downloaded yet,
  it downloads first (progress card), then opens. Novels do not change.
- New option in Configuración › Manga: "Pasar al siguiente capítulo al terminar" (on by default).
- With "Al terminar" set to "Preguntar", the chapter you leave this way is kept and nothing is asked.

## 0.50.1
- Settings on the Home screen: every box inside a group now starts with "‹ Volver", which goes back
  one step. The title shows where you are (for example "Configuración › Manga").
- Fixed: the help hint under the title no longer repeats each time you tap an on/off option.

## 0.50.0
- Settings are now grouped: Configuración first shows Lectura, Descargas, Manga, Fuentes and
  Biblioteca y app; tap one to see its options. Hold an option to read what it does.
- "Probar fuentes" is at the end of Fuentes; "Buscar actualizaciones" and the version are in
  Biblioteca y app.
- KOReader menu: the plugin's settings moved into LectorIncho > Configuración (same groups).
- Nothing saved changes: your settings, books and reading progress stay as they were.

## 0.49.0
- Manga with very tall pages (webtoon strips, height more than 3x width): the first time you open
  such a chapter it switches to continuous view at page width, with a short note. A view you pick
  yourself is never changed. If you go back to page view, that manga stays in page view for its
  next chapters (switch to continuous again to undo). New setting "Manga: tiras largas en modo
  continuo" (Ajustes, on by default).

## 0.48.0
- New setting "Manga: aligerar páginas grandes" (Ajustes, off by default): while downloading manga,
  WebP pages wider than the screen are saved as screen-width JPGs, so they turn much faster
  (PC: 0.63 s -> 0.09 s for a 4000x6000 page). Downloads take a bit longer. Smaller pages, narrow
  webtoon strips and animated pages are kept as they come; any problem keeps the original page.
  Chapters already downloaded don't change.

## 0.47.1
- Manga downloads: a page that arrives cut off, or as a web page instead of an image (anti-bot
  check), is downloaded once more. A page that is still cut off is kept, so you don't lose the chapter.
- Clearer errors: AVIF/HEIC pages (KOReader can't show them) and anti-bot web pages say so.
- A chapter with no pages is never saved as an empty .cbz that won't open.

## 0.47.0
- Mark chapters read or unread by hand: long-press a chapter for "Marcar como leído / no leído",
  "Marcar leídos del 1 al N" and "Eliminar descargado"; or the "Marcar" button for a range
  (e.g. 1-40), then "Leídos" or "Sin leer". Only the marks change: no book or file is touched.
- Chapter screen: the four actions (Actualizar, Descargar, Marcar, Eliminar) are always visible
  (no more "Gestionar"), one summary line (chapters · downloaded · read), legend with "Abierto"
  (dashed box), "Descargado" / "En línea" instead of "Sin conexión" / "Solo en línea".
- The chapter list opens on the page of your current chapter; "Ir al actual" jumps back to it.

## 0.46.1
- Faster book building: cleaning each chapter's text takes about half the time, so making a book,
  "Siguiente capítulo" and adding background downloads on close are quicker (about 25% on a
  150-chapter book in the emulator). The book's text is exactly the same as before.

## 0.46.0
- Chapters are now marked read when you close a novel's book: every chapter before the one you
  are in counts as read, the rest as unread (jumping ahead with the table of contents and back is
  undone on the next close). Closed on the last page: the whole book counts as read.
- Read chapters stay in the open book until you delete it, so adding chapters never moves your
  position. Delete-after-reading works as before. TXT books and manga are not changed.
- New setting "Marcar leídos al cerrar el libro" (on by default).
- Home: the "Continuar leyendo" bar now shows read chapters out of all of them ("30/2000 leídos").

## 0.45.0
- New setting "Descargar siguientes en segundo plano" (Ajustes and the KOReader menu): Apagado
  (default) / 3 / 5 (recommended) / 10 chapters.
- When on, while you read a novel and 2 or fewer chapters are left in the open book, the next
  chapters download quietly: no card, no message, only if Wi-Fi is already connected. The Kindle
  stays awake while it runs.
- The new chapters join the book when you close it (unless you closed it on the last page with
  "after reading" set to ask or delete: then the next book gets them). Position, bookmarks and
  highlights are kept. "Siguiente capítulo" uses an already downloaded chapter at once.
- Closing the book or KOReader mid-download keeps only whole chapters, in order (no gaps).
- Manga is not included.

## 0.44.0
- New gesture / Zen-os action "LectorIncho: siguiente capítulo" (`lnreader_next_chapter`), for use
  while reading a novel. It downloads the next chapter, rebuilds the book and reopens it at that
  chapter. Position, bookmarks and highlights are kept, and KOReader's "Back" returns to where you were.
- Only runs when you call it. No internet, a site error or no new chapter: a short message, and
  the book stays as it was. If the chapter belongs to the next book (new volume or 150 limit), it
  is saved and the current book does not change.
- Manga: opens the next chapter's file (downloads it first if needed).

## 0.43.0
- Home: the big "LectorIncho" title and the footer are gone.
- "Continuar leyendo" is now a large card at the top: cover on the left; title, author · site,
  a short synopsis and "cap. N · hace X" on the right; percent, bar and chapter count below.
  Tap anywhere on it to keep reading. Source, search and the three buttons sit at the bottom.

## 0.42.0
- Source screen is simpler: it only chooses the source in use (tap = use it). The "Elegir /
  Búsqueda" switch is gone.
- New line under the Home search box: "Buscar en X de Y fuentes ›" opens "¿Dónde buscar?", a
  checklist of that kind's sources with Todas / Ninguna / Listo. Ninguna = search only the source
  in use ("Buscar solo en ..."). The line is hidden when that kind has only one source.

## 0.41.0
- New source screen (Home > FUENTE box): full screen, Novelas / Manga tabs with counts, sources in
  two columns (up to 24 per page, swipe or arrows for more). The source in use is black.
- "Elegir" mode: tap a source to use it. "Búsqueda" mode: tap a source to include it in or remove it
  from the Home search (magnifier icon = included); the top line says "Buscar en X de Y".
  The last source of a kind can't be removed from search. Turning sources on/off stays in Ajustes.
- If the screen can't be built, the old list opens instead.

## 0.40.0
- Optional bridge to the Rakuyomi plugin: when Rakuyomi is installed, Ajustes > Fuentes shows a
  RAKUYOMI group with "Usar fuentes de Rakuyomi" (off by default) and "Actualizar lista". When on,
  each source installed in Rakuyomi appears as a manga source named "<name> (Rakuyomi)". Search
  works; "Populares" shows that source's manga from the Rakuyomi library (Rakuyomi has no popular
  list); no covers. Rakuyomi downloads each chapter and its .cbz is MOVED into our library (copied
  then deleted if it is on another drive), so Rakuyomi then sees it as not downloaded.
- Clear messages when Rakuyomi is missing, turned off, not running, or answers in an unexpected way.
  Turning the bridge off hides its sources only: downloaded chapters, progress and .sdr files stay.
- "Probar fuentes" skips Rakuyomi sources.

## 0.39.0
- 7 new Spanish manga sources on the MangaThemesia theme, sharing one module: Asia Lotus,
  ByMichi Scan, Cerberus Series, Neko Scans, Rakuen Translations, Uchuujin Projects,
  Under Translations. Popular, search, every chapter (oldest first), one .cbz per chapter.
  Each has its own on/off, search toggle and editable address in Ajustes > Fuentes.

## 0.38.0
- 9 new Spanish manga sources on the Madara theme, sharing one module: Dragon Translation,
  House of Otakus, Inmortal Scan, Inventario Oculto, Kazokuden, Marmota, Ragnarok Scanlation,
  Taurus Fansub, Yuri Online. Popular (most viewed), search, every free chapter (oldest first;
  paid and scheduled chapters are skipped), one .cbz per chapter. Each has its own on/off,
  search toggle and editable address in Ajustes > Fuentes. House of Otakus also hosts novels:
  their chapters say so instead of downloading.

## 0.37.0
- New manga source: LectorTMO (lectortmo.vip, Spanish). Browse list (the site's order, newest
  updates first, 12 per page), search (titles only, no covers in results), every chapter (oldest
  first), webp pages, one .cbz per chapter. Editable address in Ajustes > Fuentes.

## 0.36.0
- New manga source: ZonaTMO (.org) (zonatmo.org, Spanish). A separate site from ZonaTMO (zonatmo.to),
  which is unchanged. Popular (most liked), search, every chapter (oldest first; when several groups
  upload the same chapter, each shows with the group name), webp pages, one .cbz per chapter.
  Novels are hidden. Editable address in Ajustes > Fuentes.

## 0.35.0
- New manga source: InManga (inmanga.com, Spanish). Popular (most viewed, 10 per page), search,
  every chapter (oldest first), jpg pages, one .cbz per chapter. Very old chapters whose images are gone
  show a clear message instead of failing. Editable address in Ajustes > Fuentes.

## 0.34.0
- New manga source: LeerCapitulo (leercapitulo.co, Spanish). Popular (home slider, one page), search,
  every chapter (oldest first), one .cbz per chapter. Site pages one every 3 s; images from another
  server, one per second. Editable address in Ajustes > Fuentes.

## 0.33.0
- New manga source: ZonaTMO (zonatmo.to, Spanish). Popular (most read this month, one page), search,
  every chapter (oldest first), WebP pages, one .cbz per chapter. Light novels listed there are hidden.
  Editable address in Ajustes > Fuentes (mirror: otakuteca.net).

## 0.32.0
- Settings look: on Home, rows grouped under LECTURA / FUENTES / BIBLIOTECA Y APP, and each row shows
  its current value (format, after reading, sources on, library folder). The KOReader menu shows the
  same values on the right, with separators between groups. Shorter names: "Al terminar un libro",
  "Ocultar del historial de KOReader". Toggling "Ocultar" keeps the menu open.

## 0.31.0
- Home search box searches every source that is on and has "Incluir en búsqueda", of the same kind
  as the chosen source (novels or manga), one site after another with a progress card (cancel keeps
  what was found). Results in one list, the site name under each title. Sites that fail are named.
  With only one such source it works as before. The KOReader menu "Buscar" per source is unchanged.

## 0.30.0
- Settings > Fuentes: every source, grouped Novelas / Manga. Per source: on/off (off hides it from
  the source picker, KOReader menu and "Probar fuentes"; saved books keep working), include in
  search (saved for the coming multi-source search), and for Weeb Central and new sources an
  editable site address with "Restaurar dirección". Saved books keep only paths on the site,
  so they follow the new address.

## 0.29.0
- New novel source: Novelas MTL (sinacortadores.com, Spanish). Popular (whole catalogue on one page),
  search by title, details and chapters. Posts that hold several chapters ("118 - 119 - 120") are one
  entry. Novels whose chapters moved to another site say where.

## 0.28.0
- New novel source: Novel Translations (noveltranslations18.blogspot.com, Spanish).
  Popular (whole catalogue on one page), search by title, details and chapters.
  Chapters only posted as Google Drive batches ("Capitulo 1 a 25") are not listed.

## 0.27.0
- New novel source: Anslid (anslid.com, Spanish). Popular, search, details and chapters.
  Paid (locked) chapters are not listed; a novel with only paid chapters says so.

## 0.26.1
- New name: LectorIncho (Home title, KOReader menu, plugin list, gesture action name).
  Folders, settings and self-update are unchanged.

## 0.26.0
- Library: tabs "Todo · Novelas · Manga" under the title. They only show when you have
  both kinds saved; the last tab you used is remembered.
- Source picker groups the sites under "NOVELAS" and "MANGA".
- Home says "NOVELAS · MANGA"; the search box says "Buscar manga" for a manga source.
  "Continuar leyendo" for a manga with nothing downloaded says "Sin capítulos descargados".
- Details shows the kind and site over the title ("MANGA · Weeb Central").
- Counts say "títulos" in the Library and the new-chapter check, "mangas" for a manga source.

## 0.25.1
- Manga: tapping a chapter in Chapters now opens that chapter (it used to offer the last
  one you read). If it is already downloaded, it opens right away.
- Manga downloads keep the Kindle awake (KOReader's auto-sleep waits until they end), and
  the progress card shows "Página N de M" during each chapter.
- Fixed a possible error on "Leer" for manga when KOReader could not report a chapter's progress.

## 0.25.0
- Manga: new source Weeb Central (English). It shows up in Sources, Popular, Search, the
  Library and "Probar fuentes" like the novel sites.
- Each manga chapter is its own .cbz file in the manga's folder, named in reading order
  ("0005 Chapter 5.cbz"). Nothing is rebuilt when you download more.
- Downloads use the same "next 5/10/20" menu and progress card. Pages come at about one per
  second (the site's limit): roughly a minute for a 50-page chapter. If a page fails twice,
  the download stops there and "Reintentar" continues from that chapter (no gaps).
- "Leer" and "Continuar leyendo" open the chapter you were reading, or the next unread one.
- After reading works per chapter: closing a chapter on its last page deletes it (auto) or
  asks (ask), and marks it read. Continuous-scroll reading counts as finished when the last
  page is on screen. Image documents (CBZ, PDF) now detect the last page correctly.

## 0.24.1
- Update check no longer fails with "HTTP 403" when GitHub's limit (60 checks per hour per
  internet connection) is used up: it then reads the version from the release page instead
  (no release notes in that case). If that fails too, it says to try again in an hour.

## 0.24.0
- Books by volume: when "after reading" is auto or ask, a book holds only the current volume
  (whole volumes joined up to 150 chapters; a longer volume is cut at 150). The next volume
  becomes the next book. With "off" nothing changes: one book with every unread chapter.
- SkyNovels and MiraiK Novels now save each chapter's volume (filled in on the next chapter
  list refresh for novels already saved). Novelas Topcur has no volumes: books of 150 chapters.
- Downloading chapters of a later volume no longer rewrites the current book (its progress
  and "%" stay); the message says they go to the next book.
- A new book that shares no chapter with the old one deletes the old book and its progress
  first, so it never opens at the old book's last page.

## 0.23.0
- New progress card instead of the plain message box: novel title, "Capítulo 3 de 10", a thin
  progress bar and "Toca para cancelar". One card stays for the whole batch and only its own
  area is redrawn, once per chapter, so it is light for the Kindle.
- The same card is used for "Generando libro…", "Instalando…", the library check for new
  chapters, "Probar fuentes" and loading lists or novels.
- The bar moves once per chapter (each chapter downloads in its own background step).

## 0.22.0
- Faster chapter lists: which chapters are downloaded is read with one look at the chapters
  folder instead of one check per chapter (Chapters screen, next 5/10/20, delete, book rebuild).
- Faster Library, search results and "load more": novels already read stay in memory and are
  only read again when their file changes. Every save clears that memory, and it is emptied when
  a book opens, so reading has all the memory. Saved data and reading progress are unchanged.

## 0.21.0
- The plugin now remembers when you last read each novel and which chapter was open when you
  closed the book (from the book's table of contents). This is separate from "read": read marks
  and what goes into the next book work exactly as before.
- Home: "Continuar leyendo" shows the chapter and when, e.g. "37 % leído · cap. 12 · hace 2 días".
- Details: "Leído hace 2 días · cap. 12" instead of "Listo para leer" once you have read it.
- Chapters: opened but not finished chapters say "ABIERTO"; the last one shows when ("ayer").
- Library (list view): "· hace 2 días" next to the counts.
- Old novels show nothing new until you next close one of their books. TXT books only save the
  time (they have no table of contents).

## 0.20.1
- Swiping down from the top edge now works inside the plugin screens (Home, Details, Chapters,
  Library, search, Popular): it opens the KOReader menu, Zen-os or your own top-swipe gesture,
  like in the file browser. Library and search no longer close on a swipe down from the top
  edge (a swipe down lower on the screen still closes them).

## 0.20.0
- Clear messages when a site fails: "Sin conexión a internet", "<site> no responde"
  (down or slow, try later) or "<site> cambió" (the plugin needs an update). The original
  error stays below in brackets. Used in search, Popular, novel details, downloads and the
  library check (its rows now say "no responde" / "cambió" instead of "falló").
- An empty Popular list now says the site changed (an empty search still says "Sin resultados").
- New setting "Probar fuentes": tests each site (Popular list, one novel, its first chapter)
  and lists "funciona" / "no responde" / "cambió" / "sin internet". Tap a row for details.
  Read-only, can be cancelled between sites.

## 0.19.0
- "Descargar rango" (and "Leer" with nothing downloaded) now opens a menu: "Siguientes 5 / 10 / 20"
  (chapters after the last downloaded or read one) or "Elegir rango…".
- Each chapter that fails is tried once more after a short pause.
- If it still fails, the download stops there (no gaps in the book) and offers "Reintentar",
  which continues from that chapter. The book keeps what was already downloaded.

## 0.18.0
- Library: new button (circular arrows, top right) checks every saved novel for new chapters
  on its site and lists the ones that have them ("+5"). Tap a row to open the novel and update it.
- Also in the KOReader menu: "Buscar capítulos nuevos".
- Read-only: nothing is downloaded or saved. Sites that fail are listed as "falló"; tap to see why.
  Tap the progress message to cancel.

## 0.17.1
- Home screen: "Configuración" now has "Buscar actualizaciones" at the end.
- Home screen footer shows the plugin version.

## 0.17.0
- New menu item "Buscar actualizaciones": checks GitHub for a newer version and installs it
  with one tap (download, check, unpack, swap folders, then asks to restart KOReader).
- If anything fails, the current version stays as it was. The previous version is kept as
  `lnreader.koplugin.old` next to the plugin (KOReader does not load it).
- Your library, reading progress and settings are not touched by updates.

## 0.16.0
- New source: MiraiK Novels (miraik.nextnovels.com). Popular shows recently updated novels;
  search only shows novels that can be read online.
- Novels with more than one volume show the volume name before each chapter name.
- Pictures in MiraiK chapters are not kept yet: books are text only, as with the other sources.
## 0.15.0
- Library, search and Popular screens now look like Home, Details and Chapters: header with back
  arrow and grid/list switch, novel count, framed covers, badges with icons, same page bar.
- Tap "Página x de y" to jump to a page. New icons `grid.svg` and `list.svg`.
- Covers already shown are kept in memory, so going back a page is faster.
- Normal (non-flashing) refresh when opening and closing these screens.

## 0.14.0
- Faster: normal (non-flashing) refresh when opening and closing Home, Details and Chapters.
- Faster: the chapters screen reads what is downloaded once, not on every page turn.
- Faster: the details screen remembers the last few covers.

## 0.13.0
- New chapters screen from the Node.js design: "Gestionar" panel, 10 chapters per page, own pager.

## 0.12.1
- Fix: 0.12.0 crashed when opening the details screen.

## 0.12.0
- New novel details screen from the Node.js design, with its icons.
- Drawing helpers shared with the home screen (`lnr/screens/draw.lua`).

## 0.11.0
- New home screen from the Node.js design, with its icons (folder `icons/`).
- "Continuar leyendo" shows the percentage read of the current book.

## 0.10.0
Restructure only, no intended change in behavior: code split into lnr/data, lnr/actions and
lnr/screens; the old menu module is split by screen; downloads and deletions report changes
through one hook (libraryChanged). Delete the old plugin folder before copying this one.

## 0.9.1
Cleanup only, no change in behavior: removed unused pass-through methods and empty placeholders;
one shared "open document" helper.

## 0.9.0
First numbered version.
- Version shown in Options and at the bottom of the KOReader menu.
- metadata.json has a data version (`schema = 2`); old libraries are converted once, on first read.
- Fields this version does not know are kept when saving.
- Finding one novel no longer reads the whole library.

Already included before numbering: home screen, grid/list browser, details screen, "Continue",
Zen-os action, read/download badges.
