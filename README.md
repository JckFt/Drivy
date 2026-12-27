# Drivy

> Your drives. One click away.

**Drivy** is a lightweight macOS **menu bar app** that lets you **mount and unmount
external drives, SD cards and removable media on the fly** — without opening Disk
Utility and without unplugging and replugging the cable.

It was born from a real, everyday annoyance: sometimes you **eject a drive by
mistake** from Finder. The drive is still physically connected, just unmounted —
and normally the only way to get it back is to unplug and replug it. Drivy
**remounts it with a single click**.

<p align="center">
  <img src="docs/img/popover.png" width="360" alt="Drivy popover: external drives and SD card reader, each with space bar, I/O speed and a mount/unmount button">
</p>

---

## Features

- **Lives in the menu bar.** Click the icon to open a popover with every connected
  external drive and card.
- **Per-drive info at a glance:** name, free / total space, percentage used, and a
  **color-coded usage bar** — 🟢 under 70% · 🟡 70–89% · 🔴 90%+.
- **Live I/O speed** under the bar: `R:` (read) and `W:` (write), shown only while
  the drive is actually busy. The drive glyph’s **“Y” pulses green** during activity.
- **One-click mount / unmount** for each item, plus **Mount all / Unmount all** per
  group (shown when a group has 2+ items). “Unmount all” asks for confirmation.
- **Two sections:** *External drives* (USB / Thunderbolt) and *SD card reader*
  (built-in slot), so bulk actions stay scoped to the right group.
- **Remounts drives ejected from Finder** that are still plugged in — no cable
  dance required.
- **Sound feedback on unmount:** a pleasant chime when a drive is safely unmounted,
  so you can unplug with confidence. If your output is muted or at zero volume, a
  **written notification** is shown instead (toggle in Options).
- **Right-click quick menu** on the menu bar icon for *Mount all / Unmount all*
  without even opening the popover.
- **Clear failure handling:** if a drive can’t be unmounted (because an app is still
  using it), Drivy plays a distinct error sound and shows a window telling you
  **which drive failed and which apps are holding it**, with a **Retry** button.
- **Self-hiding icon:** the menu bar icon disappears when nothing is connected and
  reappears on its own when you plug something in.
- **Options:** open at login, show activity in the menu bar, unmount notifications.
- **Single instance:** launching a second copy quits immediately — no duplicate icons.

### Right-click quick menu

<p align="center">
  <img src="docs/img/menu.png" width="300" alt="Right-click menu with Mount all, Unmount all, Open Drivy and Quit Drivy">
</p>

### When a drive is busy

<p align="center">
  <img src="docs/img/failure.png" width="460" alt="Failure window naming the drive that could not be unmounted and the apps using it, with a Retry button">
</p>

---

## Requirements

- **Apple Silicon** Mac (arm64)
- **macOS 13 (Ventura) or later**

---

## Install

Drivy is distributed as a ready-to-run `.app`. Because it is **not signed with an
Apple Developer ID**, macOS Gatekeeper shows a warning the first time you open it.
This is expected for independent apps — just open it the first time like this:

1. Move **`Drivy.app`** to your `Applications` folder.
2. **Right-click** it → **Open**.
3. In the dialog, click **Open** again.

You only need to do this once; afterwards it launches normally. The menu bar icon
appears as soon as a drive or card is connected.

> **Note on the warning.** The only way to remove the Gatekeeper prompt entirely is
> to sign and notarize the app with a paid Apple Developer account. The right-click →
> Open step above is the standard, free workaround and is completely safe for an app
> you trust.

---

## Build from source

No Xcode project is needed — just the Swift toolchain:

```bash
./build.sh
```

This compiles `main.swift`, bundles the resources, ad-hoc code-signs the result and
produces **`Drivy.app`**. Run it with:

```bash
open Drivy.app
```

---

## How it works

Drivy is a small AppKit accessory app (`LSUIElement`) that uses the
**DiskArbitration** framework to watch volumes appear and disappear, `diskutil` to
mount and unmount them, **IOKit** to read per-disk I/O speed, and `lsof` to find out
which apps are blocking a busy drive. The whole UI is built with SwiftUI inside an
`NSPopover`.

More detail (in Italian) lives in:

- [`docs/REQUISITI.md`](docs/REQUISITI.md) — requirements
- [`docs/ARCHITETTURA.md`](docs/ARCHITETTURA.md) — architecture
- [`docs/LIMITI.md`](docs/LIMITI.md) — known limitations

> The app’s current interface is in **Italian**; the screenshots above show an
> English mock-up of the same layout.

---

## License

Released under the [MIT License](LICENSE) © 2026 Giacomo Cordisco.
