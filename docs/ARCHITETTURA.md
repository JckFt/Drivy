# Architettura

App AppKit minimale (accessory, nessuna icona nel Dock) con interfaccia SwiftUI
dentro un popover agganciato all'icona della barra dei menu. Tutto in `main.swift`.

## Componenti

| Parte | Ruolo |
|---|---|
| `AppController` | icona, popover, sessione DiskArbitration, azioni, campionamento I/O |
| `DiskStore` (`ObservableObject`) | lista volumi + dizionario `activity` (R/W per volume) |
| `Prefs` (`ObservableObject`) | preferenze su `UserDefaults` (`menuBarActivity`) |
| `LoginItem` (`ObservableObject`) | "Apri al login" via `SMAppService` |
| `DiskIO` | lettura velocità I/O per disco fisico via IOKit |
| `ContentView` / `VolumeRow` | UI del popover e delle righe |
| `DriveGlyph` + `DriveStructure`/`DriveLED`/`DriveY` | glifo vettoriale del disco con Y colorabile |
| `VolumeInfo` | modello di un volume |

## Dischi: DiskArbitration

Eventi in tempo reale (`DARegisterDiskAppeared/Disappeared/DescriptionChanged`),
sessione su `DispatchQueue.main`. Si mostrano i volumi **montabili**, diversi da
`EFI`, che siano **esterni** _oppure_ **rimovibili/espellibili**
(`MediaRemovable`/`MediaEjectable`) — così comprende anche le **schede SD** nello
slot integrato (che macOS marca come "interne") e le chiavette. Esclusi:
- le **immagini disco** (`DeviceProtocol == "Disk Image"`);
- i volumi **non montati sotto `/Volumes`** — cioè volumi di sistema e **cryptex**
  (es. "Metal Toolchain", montato sotto `/private/var/run/com.apple.security.cryptexd/…`);
- il disco interno del Mac (interno e non rimovibile).

Stato montato = presenza di `VolumePath`.

**Categoria** (`VolumeInfo.isCard`): è "lettore SD interno" se il protocollo è
`Secure Digital`, oppure se è interno + rimovibile/espellibile; altrimenti è un
disco esterno (USB/Thunderbolt).

## Sezioni del popover

L'elenco è diviso in due gruppi: **Dischi esterni** (USB/Thunderbolt) e
**Lettore SD**. Le intestazioni compaiono solo quando entrambi i gruppi hanno
almeno un volume. Ogni sezione ha il proprio **Monta/Smonta tutti**, che agisce
**solo su quel gruppo** (lo "Smonta tutti" dei dischi non tocca le schede). Il
**menù rapido col tasto destro**, invece, ha un "Monta/Smonta tutti" **globale**
(dischi + schede insieme).

## Monta / Smonta

Via `/usr/sbin/diskutil mount|unmount` (come Utility Disco): rimonta in modo
affidabile anche i dischi espulsi dal Finder ma ancora presenti. "Smonta tutti"
chiede conferma con `NSAlert` prima di procedere.

## Menu col tasto destro

Il button della barra dei menu usa `sendAction(on: [.leftMouseUp, .rightMouseUp])`:
clic sinistro → popover; clic destro (o ctrl+click) → menu nativo della barra
(`statusItem.menu` assegnato al volo + `button.performClick`, poi rimesso a `nil`),
così scende dritto sotto l'icona senza frecce di scorrimento. Voci rapide a
**dicitura dinamica** ("disco" se c'è 1 solo volume, "tutti" se 2+).
Le voci "Monta…" e "Smonta…" sono **sempre presenti**; quella senza nulla da fare
resta **disabilitata/grigia** (`isEnabled = false`, con `autoenablesItems = false`),
così il menu ha altezza costante e voci sempre nella stessa posizione. In fondo
"Apri Drivy" ed "Esci da Drivy".

## Feedback di smontaggio

A smontaggio manuale riuscito si riproduce il suono **Funk** (`Funk.aiff` nelle
Resources) via `NSSound` — come file audio, non come alert, quindi indipendente da
effetti di sistema e Non disturbare (segue solo volume/muto). Se l'uscita audio è
**muta o a zero** (rilevata via CoreAudio: `kAudioDevicePropertyMute` +
`VirtualMainVolume`) e le notifiche sono attive, si invia una **notifica**
`UserNotifications` ("puoi scollegare") come fallback.

Per più dischi, `unmountBatch` usa un `DispatchGroup`: Funk (e notifica) partono
**una volta sola, alla fine, solo se riescono TUTTI**. Se anche uno resta montato
si riproduce invece il suono di fallimento **Basso** (`Basso.aiff`) e si apre una
**finestra** (`NSAlert`) che elenca quali dischi non sono stati smontati e, via
`lsof -w -Fc /Volumes/<nome>`, **quali app** li tengono occupati; il pulsante
**Riprova** richiama `unmountBatch` sui soli dischi rimasti.

L'idea di auto-smontare a coperchio chiuso è stata scartata (nessun segnale
affidabile durante lo sleep).

## Spazio disco

`URLResourceValues` (`volumeTotalCapacityKey`, `volumeAvailableCapacityKey`) sul
mount point. Per i volumi smontati, solo la dimensione totale da `MediaSize`.

## Velocità I/O (IOKit)

`DiskIO` legge i contatori cumulativi del **disco fisico** dall'oggetto
`IOBlockStorageDriver` (proprietà `Statistics` → `Bytes (Read)` / `Bytes (Write)`),
raggiunto via `IOBSDNameMatching(whole)` + parent nel piano `IOService`.
Campionamento ogni ~1s: velocità = Δbyte / Δtempo.

- Mapping volume → disco fisico: `diskNsM`→`diskN`; per **APFS** si usa
  `APFSPhysicalStores` da `diskutil info -plist` (cache).
- Soglia "attivo": `ioActiveThreshold` = 300 KB/s.
- Il campionamento parte solo quando serve: **popover aperto** oppure **toggle
  "Attività nella barra dei menu" acceso**. Alla chiusura si azzera.

## Glifo del disco (Y animata)

`DriveGlyph` disegna il disco come `Shape` SwiftUI in un viewBox 120×100:
struttura (base pill + trapezio) e LED in un colore base, e la **Y** come path a
parte così può cambiare colore. Quando il disco è attivo la Y diventa verde e
**pulsa** (opacità animata). Il gambo della Y è allineato esattamente alla base.

## Icona che compare/sparisce

`statusItem.isVisible = !volumi.isEmpty`. L'app resta sempre viva.

## Barra dei menu: attività (opzionale)

Icona idle = `menubar.png` **template** monocromatica. Versione "attiva" = stessa
icona **tinta di verde** (non-template). Se il toggle è acceso e c'è attività,
si mostra la versione verde; altrimenti la template.

## Avvio al login

`SMAppService.mainApp.register()/unregister()` (macOS 13+). Modalità CLI
`--register-login` / `--unregister-login` per registrare dall'esterno quando si
installa in `/Applications`.

## Istanza singola

All'avvio (in `main`, dopo `setActivationPolicy`) Drivy controlla con
`NSRunningApplication.runningApplications(withBundleIdentifier: "com.jckft.drivy")`
se un'altra copia è già in esecuzione; in tal caso porta avanti quella e fa
`exit(0)`. Evita i doppioni quando esistono due bundle con lo stesso identificativo
(es. `/Applications/Drivy.app` e la copia di build su `~/Desktop/Drivy`).

## Chiusura totale

Tasto power → `NSApp.terminate(nil)` (termina anche il background).
