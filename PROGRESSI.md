# Drivy — Diario di lavorazione

_Ultimo aggiornamento: 27 dicembre 2026_

Diario completo del progetto: serve ad avere tutto in un posto e a poter tornare
indietro se qualcosa va storto. **Va tenuto sempre aggiornato ad ogni modifica.**

## Obiettivo

App macOS nella barra dei menu per montare/smontare al volo i dischi esterni,
senza aprire Utility Disco e senza staccare/riattaccare la USB. Nasce dal
problema di espellere dischi per errore: Drivy li rimonta con un click.

> Slogan: "Drivy — Your drives. One click away."

## Dove sono le cose

- **Progetto (sorgente)**: `~/Desktop/Drivy/`
  - `main.swift` — tutto il codice dell'app
  - `build.sh` — compila e crea `Drivy.app`
  - `README.md`, `docs/` (REQUISITI, ARCHITETTURA, LIMITI)
  - Icone: `app-icon-source.png`, `menubar-icon-source.webp`,
    `make_appicon.swift`, `make_menubar.swift`, `menubar.png`, `Drivy.icns`,
    `Drivy.iconset/`
- **App installata (in uso)**: `/Applications/Drivy.app` (avvio al login attivo)
- **Diario** (questo file): `~/Documents/ClaudeCode/Drivy/PROGRESSI.md`

## Funzionalità attuali

- Icona nella barra dei menu; clic → popover con l'elenco dei dischi esterni e dei
  supporti **rimovibili/espellibili** (incluse **schede SD**, anche nello slot
  integrato, e chiavette USB). Escluse immagini disco `.dmg`, il disco interno e i
  **volumi di sistema/cryptex** (es. "Metal Toolchain": si mostra solo ciò che è
  montato sotto `/Volumes`).
- **Due sezioni** nel popover: **Dischi esterni** (USB/Thunderbolt) e **Lettore SD**
  (slot interno). Intestazioni visibili solo quando entrambi i gruppi hanno volumi.
  - "Monta/Smonta tutti" di **ogni sezione** agisce **solo su quel gruppo** (lo
    "Smonta tutti" dei dischi non tocca le schede SD).
  - Il "Monta/Smonta tutti" del **menù rapido (tasto destro)** è invece **globale**
    (dischi + schede insieme).
- Per ogni disco: glifo del disco, nome, spazio totale/libero, bottone Monta/Smonta.
- Barra spazio occupato: verde <70%, giallo 70–89%, rosso ≥90%.
- **Velocità I/O** sotto la barra: `R:` (azzurro) e `W:` (arancio) affiancate,
  spazio sempre riservato (il popover non salta), testo solo durante l'attività.
- **Glifo del disco vettoriale** con la **Y** (elemento distintivo) che si
  illumina in verde e pulsa quando il disco lavora.
- **Monta tutti / Smonta tutti** a fine elenco (compaiono con 2+ dischi).
  "Smonta tutti" chiede conferma con un pop-up che elenca i dischi.
- Rimonta i dischi espulsi dal Finder ma ancora collegati (via `diskutil`).
- Icona che sparisce senza dischi e ricompare da sola (app viva in background).
- **Istanza singola**: se una copia di Drivy è già in esecuzione, un secondo avvio
  (es. aprendo per sbaglio la copia sul Desktop oltre a quella in /Applications)
  **esce subito da solo** → non restano mai due processi/icone.
- **Menu col tasto destro** (o ctrl+click) sull'icona: scorciatoie senza aprire
  il popover, con **dicitura dinamica** — "Monta/Smonta **disco**" con 1 solo
  disco, "Monta/Smonta **tutti**" con 2+. Compaiono **solo le voci utilizzabili**
  (niente righe grigie disabilitate che facevano un effetto "gradino"). In fondo:
  "Apri Drivy" ed "Esci da Drivy".
- **Feedback sonoro allo smontaggio manuale**: suono **"Funk"**
  (`Funk.aiff` nelle Resources, riprodotto come file audio con `NSSound` →
  indipendente dagli "effetti sonori" di sistema e dal Non disturbare; segue solo
  volume/muto). Serve come segnale "puoi scollegare".
  - Su **Smonta tutti** (o più dischi): Funk suona **una volta sola alla fine**, e
    **solo se vengono smontati DAVVERO tutti** → via libera assoluto.
  - Se **anche un solo disco non si smonta**: niente Funk, niente notifica di
    conferma; parte invece il suono di **fallimento "Basso"** (`Basso.aiff`).
- **Notifica scritta di fallback** (solo successo) quando l'audio è **muto o a
  zero**: "Disco smontato / Dischi smontati — puoi scollegare". Attivabile da
  Opzioni (default: attiva).
- **Finestra "non smontato"**: se uno o più dischi restano montati, un avviso
  elenca **quale** disco e **da quali app** è occupato (ricavate con `lsof` sul
  mount point), con pulsante **Riprova** (ritenta lo smontaggio di quelli rimasti).
- **Menù "Opzioni" a tendina** (frecciolina) nel piè di pagina, che contiene:
  - "Apri al login" (SMAppService)
  - "Attività nella barra dei menu" (OFF di default): se attivo, l'icona in alto
    si tinge di verde durante l'attività del disco.
  - "Notifiche di smontaggio" (ON di default): abilita la notifica di fallback.
- Tasto power per chiudere del tutto l'app.

## Architettura tecnica

| Parte | Come |
|---|---|
| Elenco/eventi dischi | **DiskArbitration** (appeared/disappeared/descriptionChanged), su `DispatchQueue.main`. Filtro: montabile, non EFI, (esterno OPPURE rimovibile/espellibile), no immagini disco, no cryptex/sistema (solo mount sotto `/Volumes`) |
| Categoria volume | `isCard`: lettore SD interno se protocollo `Secure Digital` o interno+rimovibile; altrimenti disco esterno. Due sezioni nel popover con bulk per gruppo |
| Monta/Smonta | `/usr/sbin/diskutil mount|unmount` (come Utility Disco) |
| Spazio disco | `URLResourceValues` (total/available) sul mount point |
| Velocità I/O | **IOKit**: statistiche `IOBlockStorageDriver` → "Statistics" → "Bytes (Read)"/"Bytes (Write)", campionate ~1s, delta/tempo |
| UI | **SwiftUI** in `NSPopover` (accessory app, no Dock) |
| Glifo disco | `Shape` SwiftUI (struttura + LED + Y separata e colorabile) |
| Avvio al login | `SMAppService.mainApp` (macOS 13+) |
| Suoni smontaggio | `NSSound`: `Funk.aiff` = riuscito ("puoi scollegare"), `Basso.aiff` = fallimento |
| Smonta più dischi | `unmountBatch` con `DispatchGroup`: Funk solo se riescono TUTTI, altrimenti Basso + finestra |
| App che occupano | `lsof -w -Fc /Volumes/<nome>` → nomi processi/app che tengono il volume |
| Rilevazione muto/volume 0 | **CoreAudio/AudioToolbox**: default output device → `kAudioDevicePropertyMute` + `VirtualMainVolume` |
| Notifiche | **UserNotifications** (`UNUserNotificationCenter`), autorizzazione richiesta all'avvio |
| Menu tasto destro | `NSMenu.popUp` dal button; `sendAction(on: [.leftMouseUp, .rightMouseUp])` |
| Istanza singola | all'avvio: `NSRunningApplication.runningApplications(withBundleIdentifier:)`; se ce n'è un'altra → `exit(0)` |
| Preferenze | `UserDefaults` (chiavi `menuBarActivity`, `notifyUnmount`) |

### Dettagli chiave

- **Velocità per disco fisico**, non per partizione. Mapping volume → disco
  fisico: regex `diskNsM`→`diskN`; per **APFS** si legge
  `APFSPhysicalStores` da `diskutil info -plist` (cache in memoria).
- Soglia "attivo": `ioActiveThreshold = 300_000` byte/s (0,3 MB/s).
- Campionamento I/O attivo solo se: popover aperto **oppure** toggle barra dei
  menu acceso. Timer 1s; lo stop azzera i contatori e l'attività.
- Icona barra dei menu: **template** monocromatica (`menubar.png`); versione
  "attiva" = stessa icona tinta di verde (non-template), mostrata solo con
  toggle acceso e attività in corso.
- Modalità CLI `--register-login` / `--unregister-login` per registrare l'avvio
  al login dall'esterno (usata quando si installa in `/Applications`).

## Icone

- App: `app-icon-source.png` (disco luminoso) → `make_appicon.swift`
  (sfondo **blu notte `#0C1C3A`** + disco in blend "screen", angoli arrotondati
  stile squircle) → `Drivy.iconset/` → `Drivy.icns`.
- Barra dei menu: `menubar-icon-source.webp` (contorno) → `make_menubar.swift`
  (ritaglio + ispessimento tratto + ricolora nero template) → `menubar.png`,
  mostrata a 15 pt.

## Come compilare / installare / tornare indietro

```bash
cd ~/Desktop/Drivy
./build.sh                 # crea Drivy.app
```

Installazione/aggiornamento in Applicazioni + avvio al login:
```bash
pkill -f "Drivy.app/Contents/MacOS/Drivy"
rm -rf /Applications/Drivy.app
mv ~/Desktop/Drivy/Drivy.app /Applications/Drivy.app
codesign --force --sign - /Applications/Drivy.app
/Applications/Drivy.app/Contents/MacOS/Drivy --register-login   # avvio al login
open /Applications/Drivy.app
```

Rigenerare le icone:
```bash
swift make_menubar.swift menubar-icon-source.webp menubar.png 45
swift make_appicon.swift app-icon-source.png /tmp/icon.png 1024 0C1C3A
# poi iconset + iconutil (vedi make-icon in README/build.sh)
```

**Tornare indietro**: tutto il comportamento è in `main.swift`; per annullare una
modifica basta ripristinare la parte interessata e rifare `./build.sh` +
installazione. Questo diario elenca ogni funzione e dove sta.

## Cronologia decisioni

- App nella barra dei menu (non finestra), accessory, no Dock.
- Mount/unmount via `diskutil` (più affidabile sui dischi espulsi dal Finder).
- Nome **Drivy**; progetto su Scrivania, diario in Documenti.
- Icona app: disco su blu notte, squircle. Barra menu: contorno template, bianco/pieno.
- Velocità R:/W: affiancate, spazio riservato, solo durante attività.
- Y verde pulsante come indicatore di attività (elemento distintivo).
- Opzioni raccolte in un menù a tendina per non occupare righe.
- **Suono "Funk"** come conferma di smontaggio: scelto perché il sistema non lo
  usa quasi mai → segnale inequivocabile. Riprodotto come file audio (non come
  "alert"), così suona anche con effetti di sistema spenti e in Non disturbare.
- **Idea "auto-smontaggio a schermo chiuso" SCARTATA**: troppo rischiosa (a
  coperchio chiuso non c'è un segnale affidabile — la notifica non si legge e il
  suono può non partire per via dello sleep). Si punta sul flusso **manuale**:
  smonti → senti Funk → scolleghi.
- Notifica scritta solo come **fallback** quando l'audio è muto/a zero.
- **Funk = via libera assoluto**: deve suonare solo se è stato smontato tutto, mai
  a "lavoro parziale". Fallimento → suono **Basso** + finestra che dice quale disco
  e quali app lo occupano, così si sa cosa chiudere prima di riprovare.

## Pagina GitHub pubblica (27/12/2026)

- Riscritto **README.md** in **inglese** per il pubblico internazionale: descrizione
  chiara, elenco completo delle funzioni, requisiti, installazione (tasto destro →
  Apri per Gatekeeper), build da sorgente, come funziona, nota che l'interfaccia
  dell'app è in italiano mentre gli screenshot mostrano un mock inglese.
- Creati 3 **screenshot mockup** puliti (stile popover macOS scuro), in inglese,
  in `docs/img/`: `popover.png`, `menu.png`, `failure.png`. Generati come SVG e
  convertiti in PNG con `qlmanage` + ritaglio automatico al contenuto.
- Repo reso **pubblico** su GitHub.
- Aggiunta **licenza MIT** (`LICENSE`, © 2026 Giacomo Cordisco) + sezione License nel README.
- Impostati **descrizione** e **topic** del repo su GitHub.

## Localizzazione IT/EN (27/12/2026)

- Interfaccia ora **bilingue**: italiano se il Mac è impostato in italiano,
  **inglese** in tutti gli altri casi. La scelta è automatica in base a
  `Locale.preferredLanguages.first` (prefisso `it`).
- In `main.swift`: aggiunto helper globale `appIsItalian` + funzione
  `T(_ it:, _ en:)` che restituisce la stringa nella lingua giusta.
- Tradotte **tutte** le stringhe visibili: popover (nomi, dettagli spazio/%,
  Monta/Smonta, Monta tutti/Smonta tutti, intestazioni Dischi esterni / Lettore
  SD, Opzioni, i tre toggle, "Nessun disco collegato"), menu col tasto destro
  (Monta/Smonta disco/tutti, Apri/Esci da Drivy), alert di conferma smontaggio,
  notifiche di smontaggio, finestra di errore "non smontato" (app che occupano),
  errori di montaggio.
- Così gli screenshot inglesi della pagina GitHub corrispondono all'app reale
  su un Mac non in italiano.

## Release v1.0 (27/12/2026)

- Creato tag **`v1.0`** (annotato) e pushato su GitHub.
- Pubblicata la **release "Drivy v1.0"** su GitHub (badge *Latest*), con note di
  rilascio in inglese (highlights, requisiti, istruzioni di installazione).
- Allegato il binario **`Drivy-v1.0.zip`** (app compilata, firma ad-hoc) come
  asset scaricabile della release.

## Possibili prossimi passi

- [ ] "Espelli (spegni)" oltre a "Smonta".
- [ ] Volumi APFS criptati: sblocco con password dal popover.
- [ ] Avvisi (disco > 90%, collega/espelli).
- [ ] Soglie colori personalizzabili.
- [ ] Click sul nome → apri nel Finder.
- [ ] Scorciatoia da tastiera globale.
