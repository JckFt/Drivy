# Drivy

> Your drives. One click away.

App per macOS che vive nella **barra dei menu** e permette di **montare / smontare al volo i dischi esterni**, senza aprire Utility Disco e senza staccare/riattaccare il cavo USB.

Nasce da un problema concreto: a volte si **espelle un disco per errore**. Il disco però resta collegato, solo smontato. Drivy lo **rimonta con un click**.

## Cosa fa

- **Icona nella barra dei menu**; clic → popover con l'elenco dei dischi esterni.
- Per ogni disco: **glifo del disco, nome, spazio totale e disponibile, bottone Monta/Smonta**.
- **Barra colorata** dello spazio occupato: 🟢 <70% · 🟡 70–89% · 🔴 ≥90%.
- **Velocità I/O** sotto la barra: `R:` (lettura) e `W:` (scrittura) affiancate,
  visibili solo durante l'attività; lo spazio resta riservato così il popover non salta.
- **Y animata**: la Y del disco si illumina in verde e pulsa quando il disco lavora.
- **Monta tutti / Smonta tutti** a fine elenco (con 2+ dischi); "Smonta tutti" chiede conferma.
- **Rimonta i dischi espulsi dal Finder** ma ancora collegati, senza ricollegare la USB.
- **Icona che sparisce** senza dischi e **ricompare da sola** (app viva in background).
- Menù **"Opzioni"** a tendina (frecciolina): "Apri al login" e "Attività nella barra dei menu"
  (quest'ultima OFF di default: se attiva, l'icona in alto si tinge di verde durante l'attività).
- **Tasto power** per chiudere del tutto l'app.

## Come compilare

```bash
./build.sh
```

Crea `Drivy.app`. Avvio: `open Drivy.app`. Per l'installazione in `/Applications`
con avvio al login vedi `~/Documents/ClaudeCode/Drivy/PROGRESSI.md`.

## Icone

- `app-icon-source.png` → `make_appicon.swift` (blu notte + squircle) → `Drivy.icns`
- `menubar-icon-source.webp` → `make_menubar.swift` (contorno template) → `menubar.png`

## Documentazione

- [docs/REQUISITI.md](docs/REQUISITI.md)
- [docs/ARCHITETTURA.md](docs/ARCHITETTURA.md)
- [docs/LIMITI.md](docs/LIMITI.md)
- Diario di lavorazione (sempre aggiornato): `~/Documents/ClaudeCode/Drivy/PROGRESSI.md`
