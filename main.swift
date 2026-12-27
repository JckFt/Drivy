import Cocoa
import SwiftUI
import DiskArbitration
import ServiceManagement
import IOKit
import UserNotifications
import CoreAudio
import AudioToolbox

// Soglia (byte/s) sotto la quale consideriamo il disco "a riposo"
let ioActiveThreshold: Double = 300_000

// Lingua dell'interfaccia: italiano se il Mac è impostato in italiano,
// altrimenti inglese.
let appIsItalian: Bool = (Locale.preferredLanguages.first?.hasPrefix("it")) ?? false
@inline(__always) func T(_ it: String, _ en: String) -> String { appIsItalian ? it : en }

func fmtSpeed(_ bps: Double) -> String {
    if bps >= 1_000_000 {
        let mb = bps / 1_000_000
        return mb < 10 ? String(format: "%.1f MB/s", mb) : String(format: "%.0f MB/s", mb)
    } else {
        return String(format: "%.0f KB/s", max(0, bps) / 1000)
    }
}

// MARK: - Modello di un volume

struct VolumeInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let mounted: Bool
    let totalBytes: Int64?
    let freeBytes: Int64?
    let isCard: Bool          // true = lettore SD interno; false = disco esterno (USB/Thunderbolt)

    var usedFraction: Double? {
        guard mounted, let t = totalBytes, t > 0, let f = freeBytes else { return nil }
        return min(1, max(0, Double(t - f) / Double(t)))
    }

    var detail: String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        if mounted, let t = totalBytes, let f = freeBytes {
            let pct = Int(round((usedFraction ?? 0) * 100))
            return appIsItalian
                ? "\(fmt.string(fromByteCount: f)) liberi di \(fmt.string(fromByteCount: t)) · \(pct)% usato"
                : "\(fmt.string(fromByteCount: f)) free of \(fmt.string(fromByteCount: t)) · \(pct)% used"
        } else if let t = totalBytes {
            return T("Smontato · \(fmt.string(fromByteCount: t)) totali",
                     "Unmounted · \(fmt.string(fromByteCount: t)) total")
        } else {
            return T("Smontato", "Unmounted")
        }
    }

    var barColor: Color {
        guard let frac = usedFraction else { return .clear }
        switch frac {
        case ..<0.70: return .green
        case ..<0.90: return .yellow
        default:      return .red
        }
    }
}

// MARK: - Lettura velocità I/O per disco fisico (IOKit)

final class DiskIO {
    private var physicalWhole: [String: String] = [:]           // volume bsd -> whole fisico
    private var last: [String: (read: Int64, write: Int64, t: Date)] = [:]

    func reset() { last.removeAll() }

    private func runDiskutilPlist(_ args: [String]) -> [String: Any]? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    private func wholeFromPartition(_ bsd: String) -> String {
        if let r = bsd.range(of: "^disk[0-9]+", options: .regularExpression) {
            return String(bsd[r])
        }
        return bsd
    }

    // Disco fisico (whole) sottostante a un volume (gestisce anche APFS). In cache.
    private func physicalDisk(for volumeBSD: String) -> String? {
        if let p = physicalWhole[volumeBSD] { return p }
        var whole: String? = nil
        if let info = runDiskutilPlist(["info", "-plist", volumeBSD]) {
            if let stores = info["APFSPhysicalStores"] as? [[String: Any]],
               let first = stores.first,
               let dev = (first["APFSPhysicalStore"] as? String) ?? (first["DeviceIdentifier"] as? String) {
                whole = wholeFromPartition(dev)
            } else if let parent = info["ParentWholeDisk"] as? String {
                whole = parent
            }
        }
        let result = whole ?? wholeFromPartition(volumeBSD)
        physicalWhole[volumeBSD] = result
        return result
    }

    // Contatori cumulativi byte letti/scritti del disco fisico via IOKit
    private func counters(forWhole whole: String) -> (read: Int64, write: Int64)? {
        let matching = IOBSDNameMatching(kIOMainPortDefault, 0, whole)
        let media = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard media != 0 else { return nil }
        defer { IOObjectRelease(media) }
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(media, kIOServicePlane, &parent) == KERN_SUCCESS, parent != 0 else { return nil }
        defer { IOObjectRelease(parent) }
        guard let stats = IORegistryEntryCreateCFProperty(parent, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { return nil }
        let r = (stats["Bytes (Read)"] as? NSNumber)?.int64Value ?? 0
        let w = (stats["Bytes (Write)"] as? NSNumber)?.int64Value ?? 0
        return (r, w)
    }

    // Campiona tutti i volumi: restituisce velocità B/s per volume
    func sample(volumes: [String], now: Date) -> [String: (read: Double, write: Double)] {
        var volWhole: [String: String] = [:]
        var wholes = Set<String>()
        for v in volumes {
            if let w = physicalDisk(for: v) { volWhole[v] = w; wholes.insert(w) }
        }
        var wholeSpeed: [String: (Double, Double)] = [:]
        for w in wholes {
            guard let cur = counters(forWhole: w) else { continue }
            if let prev = last[w] {
                let dt = now.timeIntervalSince(prev.t)
                if dt > 0.05 {
                    wholeSpeed[w] = (max(0, Double(cur.read - prev.read) / dt),
                                     max(0, Double(cur.write - prev.write) / dt))
                }
            }
            last[w] = (cur.read, cur.write, now)
        }
        var out: [String: (read: Double, write: Double)] = [:]
        for v in volumes {
            if let w = volWhole[v], let s = wholeSpeed[w] { out[v] = (s.0, s.1) }
        }
        return out
    }
}

// MARK: - Store osservabile

final class DiskStore: ObservableObject {
    @Published var volumes: [VolumeInfo] = []
    @Published var activity: [String: (read: Double, write: Double)] = [:]
}

// MARK: - Preferenze

final class Prefs: ObservableObject {
    @Published var menuBarActivity: Bool {
        didSet {
            UserDefaults.standard.set(menuBarActivity, forKey: "menuBarActivity")
            onChange?(menuBarActivity)
        }
    }
    // Notifica scritta di fallback quando l'audio è muto/a zero (default: attiva)
    @Published var notifyUnmount: Bool {
        didSet { UserDefaults.standard.set(notifyUnmount, forKey: "notifyUnmount") }
    }
    var onChange: ((Bool) -> Void)?
    init() {
        menuBarActivity = UserDefaults.standard.bool(forKey: "menuBarActivity")
        notifyUnmount = (UserDefaults.standard.object(forKey: "notifyUnmount") as? Bool) ?? true
    }
}

// MARK: - Avvio automatico al login

final class LoginItem: ObservableObject {
    @Published var enabled: Bool = false
    init() { refresh() }
    func refresh() {
        if #available(macOS 13.0, *) { enabled = (SMAppService.mainApp.status == .enabled) }
    }
    func setEnabled(_ on: Bool) {
        if #available(macOS 13.0, *) {
            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSLog("Login item error: \(error.localizedDescription)") }
            refresh()
        }
    }
}

// MARK: - Glifo "disco" vettoriale (con Y separata e colorabile)

private func gp(_ x: CGFloat, _ y: CGFloat, _ r: CGRect) -> CGPoint {
    CGPoint(x: r.minX + x / 120 * r.width, y: r.minY + y / 100 * r.height)
}

struct DriveStructure: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let base = CGRect(x: r.minX + 16 / 120 * r.width, y: r.minY + 60 / 100 * r.height,
                          width: 88 / 120 * r.width, height: 26 / 100 * r.height)
        p.addRoundedRect(in: base, cornerSize: CGSize(width: 13 / 120 * r.width, height: 13 / 100 * r.height))
        p.move(to: gp(21, 64, r)); p.addLine(to: gp(40, 14, r))
        p.addLine(to: gp(80, 14, r)); p.addLine(to: gp(99, 64, r))
        return p
    }
}
struct DriveLED: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let d = 8 / 120 * r.width
        p.addEllipse(in: CGRect(x: r.minX + 83 / 120 * r.width, y: r.minY + 69 / 100 * r.height, width: d, height: d))
        return p
    }
}
struct DriveY: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: gp(42, 24, r)); p.addLine(to: gp(60, 46, r))   // braccio sx
        p.move(to: gp(78, 24, r)); p.addLine(to: gp(60, 46, r))   // braccio dx
        p.move(to: gp(60, 46, r)); p.addLine(to: gp(60, 60, r))   // gambo, allineato alla base
        return p
    }
}

struct DriveGlyph: View {
    var active: Bool
    var baseColor: Color
    var activeColor: Color = Color(red: 0.18, green: 0.80, blue: 0.35)
    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            let lw = min(s.width, s.height) * 0.07
            ZStack {
                DriveStructure().stroke(baseColor, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
                DriveLED().fill(baseColor)
                DriveY().stroke(active ? activeColor : baseColor,
                                style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
                    .opacity(active ? (pulse ? 1.0 : 0.4) : 1.0)
            }
        }
        .aspectRatio(120.0 / 100.0, contentMode: .fit)
        .onAppear { updatePulse() }
        .onChange(of: active) { _, _ in updatePulse() }
    }

    private func updatePulse() {
        pulse = false
        if active {
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

// MARK: - Riga del singolo disco

struct VolumeRow: View {
    let v: VolumeInfo
    var activity: (read: Double, write: Double)?
    var onToggle: (String) -> Void

    private var isActive: Bool {
        guard let a = activity else { return false }
        return a.read + a.write > ioActiveThreshold
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                DriveGlyph(active: isActive, baseColor: v.mounted ? .primary : .secondary)
                    .frame(width: 26, height: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(v.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(v.detail)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Button(v.mounted ? T("Smonta", "Unmount") : T("Monta", "Mount")) { onToggle(v.id) }
                    .controlSize(.small)
            }

            // Barra dello spazio occupato
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.gray.opacity(0.22))
                    if let frac = v.usedFraction {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(v.barColor)
                            .frame(width: max(4, geo.size.width * CGFloat(frac)))
                            .animation(.easeInOut(duration: 0.35), value: frac)
                    }
                }
            }
            .frame(height: 7)

            // Riga velocità (spazio sempre riservato, testo solo durante l'attività)
            HStack(spacing: 12) {
                if let a = activity, isActive {
                    if a.read > ioActiveThreshold {
                        Text("R: \(fmtSpeed(a.read))")
                            .foregroundColor(Color(red: 0.18, green: 0.70, blue: 0.95))
                    }
                    if a.write > ioActiveThreshold {
                        Text("W: \(fmtSpeed(a.write))")
                            .foregroundColor(Color(red: 1.0, green: 0.62, blue: 0.20))
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .frame(height: 12)
        }
    }
}

// MARK: - Contenuto del popover

struct ContentView: View {
    @ObservedObject var store: DiskStore
    @ObservedObject var login: LoginItem
    @ObservedObject var prefs: Prefs
    var onToggle: (String) -> Void
    var onMountVolumes: ([String]) -> Void
    var onUnmountVolumes: ([String], String) -> Void
    var onQuit: () -> Void

    @State private var showOptions = false

    // Una sezione (titolo opzionale + righe + Monta/Smonta tutti del gruppo)
    @ViewBuilder
    private func groupSection(title: String?, volumes: [VolumeInfo], unmountLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            ForEach(volumes) { v in
                VolumeRow(v: v, activity: store.activity[v.id], onToggle: onToggle)
            }
            if volumes.count >= 2 {
                let mountedCount = volumes.filter { $0.mounted }.count
                let unmountedCount = volumes.count - mountedCount
                HStack(spacing: 8) {
                    if unmountedCount >= 1 {
                        Button { onMountVolumes(volumes.map { $0.id }) } label: {
                            Label(T("Monta tutti", "Mount all"), systemImage: "arrow.down.circle")
                                .font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity).padding(.vertical, 5)
                        }.buttonStyle(.bordered)
                    }
                    if mountedCount >= 1 {
                        Button { onUnmountVolumes(volumes.map { $0.id }, unmountLabel) } label: {
                            Label(T("Smonta tutti", "Unmount all"), systemImage: "eject")
                                .font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity).padding(.vertical, 5)
                        }.buttonStyle(.bordered)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "externaldrive")
                Text("Drivy").font(.headline)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)

            Divider()

            if store.volumes.isEmpty {
                Text(T("Nessun disco o scheda collegati", "No drives or cards connected"))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 26)
            } else {
                let disks = store.volumes.filter { !$0.isCard }
                let cards = store.volumes.filter { $0.isCard }
                let showHeaders = !disks.isEmpty && !cards.isEmpty
                VStack(alignment: .leading, spacing: 16) {
                    if !disks.isEmpty {
                        groupSection(title: showHeaders ? T("Dischi esterni", "External drives") : nil,
                                     volumes: disks, unmountLabel: T("i dischi esterni", "the external drives"))
                    }
                    if !cards.isEmpty {
                        groupSection(title: showHeaders ? T("Lettore SD", "SD card reader") : nil,
                                     volumes: cards, unmountLabel: T("le schede SD", "the SD cards"))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { showOptions.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(showOptions ? 90 : 0))
                            Text(T("Opzioni", "Options")).font(.system(size: 12))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(action: onQuit) {
                        Image(systemName: "power").font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help(T("Chiudi completamente l'app e termina il processo in background",
                            "Quit the app completely and end the background process"))
                }

                if showOptions {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(T("Apri al login", "Open at login"), isOn: Binding(
                            get: { login.enabled }, set: { login.setEnabled($0) }
                        ))
                        .toggleStyle(.checkbox).font(.system(size: 12))

                        Toggle(T("Attività nella barra dei menu", "Show activity in the menu bar"), isOn: $prefs.menuBarActivity)
                            .toggleStyle(.checkbox).font(.system(size: 12))

                        Toggle(T("Notifiche di smontaggio", "Unmount notifications"), isOn: $prefs.notifyUnmount)
                            .toggleStyle(.checkbox).font(.system(size: 12))
                    }
                    .padding(.leading, 15)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
        .frame(width: 340)
    }
}

// MARK: - Controller principale

final class AppController: NSObject, NSPopoverDelegate {
    let store = DiskStore()
    let login = LoginItem()
    let prefs = Prefs()
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()

    private let io = DiskIO()
    private var session: DASession!
    private var disks: [String: DADisk] = [:]
    private var ioTimer: Timer?

    private var menuBarIdle: NSImage?
    private var menuBarActive: NSImage?

    private var doneSound: NSSound?
    private var failSound: NSSound?

    override init() {
        super.init()
        setupStatusItem()
        setupPopover()
        setupSession()
        rebuild()
        prefs.onChange = { [weak self] on in self?.menuBarActivityChanged(on) }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // Icona nella barra dei menu
    private func setupStatusItem() {
        if let button = statusItem.button {
            if let url = Bundle.main.url(forResource: "menubar", withExtension: "png"),
               let img = NSImage(contentsOf: url) {
                let aspect = img.size.width / max(img.size.height, 1)
                img.size = NSSize(width: (15 * aspect).rounded(), height: 15)
                img.isTemplate = true
                menuBarIdle = img
                menuBarActive = tinted(img, NSColor(red: 0.18, green: 0.80, blue: 0.35, alpha: 1))
                button.image = img
            } else if let sym = NSImage(systemSymbolName: "externaldrive", accessibilityDescription: "Drivy") {
                sym.isTemplate = true
                button.image = sym
            } else {
                button.title = "⟟"
            }
            button.action = #selector(statusClicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    // Click sinistro = popover; destro (o ctrl+click) = menu rapido
    @objc private func statusClicked(_ sender: Any?) {
        if let e = NSApp.currentEvent,
           e.type == .rightMouseUp || (e.type == .leftMouseUp && e.modifierFlags.contains(.control)) {
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func showContextMenu() {
        guard let button = statusItem.button else { return }
        let count = store.volumes.count
        let mountedCount = store.volumes.filter { $0.mounted }.count
        let unmountedCount = count - mountedCount
        let mountTitle = count <= 1 ? T("Monta disco", "Mount drive") : T("Monta tutti", "Mount all")
        let unmountTitle = count <= 1 ? T("Smonta disco", "Unmount drive") : T("Smonta tutti", "Unmount all")

        let menu = NSMenu()
        menu.autoenablesItems = false

        // Mostro sempre entrambe le voci; quella senza nulla da fare resta grigia
        // (non cliccabile). Così il menu ha altezza costante, niente salti.
        let mountItem = NSMenuItem(title: mountTitle, action: #selector(menuMount), keyEquivalent: "")
        mountItem.target = self
        mountItem.isEnabled = unmountedCount >= 1
        menu.addItem(mountItem)

        let unmountItem = NSMenuItem(title: unmountTitle, action: #selector(menuUnmount), keyEquivalent: "")
        unmountItem.target = self
        unmountItem.isEnabled = mountedCount >= 1
        menu.addItem(unmountItem)

        menu.addItem(.separator())

        let openItem = NSMenuItem(title: T("Apri Drivy", "Open Drivy"), action: #selector(menuOpen), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let quitItem = NSMenuItem(title: T("Esci da Drivy", "Quit Drivy"), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        // Lo mostro come un vero menu della barra dei menu: scende dritto sotto
        // l'icona, tutto visibile, senza frecce di scorrimento né spostamenti.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuMount() { mountAll() }

    @objc private func menuUnmount() {
        let mounted = store.volumes.filter { $0.mounted }
        if mounted.count >= 2 { unmountAll() }
        else if let v = mounted.first { toggle(v.id) }
    }

    @objc private func menuOpen() {
        if !popover.isShown { togglePopover(nil) }
    }

    @objc private func menuQuit() { NSApp.terminate(nil) }

    private func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
        let out = NSImage(size: img.size)
        out.lockFocus()
        img.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        NSRect(origin: .zero, size: img.size).fill(using: .sourceAtop)
        out.unlockFocus()
        out.isTemplate = false
        return out
    }

    private func setupPopover() {
        let hosting = NSHostingController(rootView: ContentView(
            store: store, login: login, prefs: prefs,
            onToggle: { [weak self] bsd in self?.toggle(bsd) },
            onMountVolumes: { [weak self] ids in self?.mountVolumes(ids) },
            onUnmountVolumes: { [weak self] ids, label in self?.unmountVolumes(ids, label: label) },
            onQuit: { NSApp.terminate(nil) }
        ))
        if #available(macOS 13.0, *) { hosting.sizingOptions = [.preferredContentSize] }
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.delegate = self
    }

    private func setupSession() {
        session = DASessionCreate(kCFAllocatorDefault)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, nil, { disk, c in
            Unmanaged<AppController>.fromOpaque(c!).takeUnretainedValue().diskChanged(disk) }, ctx)
        DARegisterDiskDisappearedCallback(session, nil, { disk, c in
            Unmanaged<AppController>.fromOpaque(c!).takeUnretainedValue().diskRemoved(disk) }, ctx)
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, { disk, _, c in
            Unmanaged<AppController>.fromOpaque(c!).takeUnretainedValue().diskChanged(disk) }, ctx)
        DASessionSetDispatchQueue(session, DispatchQueue.main)
    }

    private func bsdName(_ disk: DADisk) -> String? {
        guard let c = DADiskGetBSDName(disk) else { return nil }
        return String(cString: c)
    }
    private func diskChanged(_ disk: DADisk) {
        guard let name = bsdName(disk) else { return }
        disks[name] = disk; rebuild()
    }
    private func diskRemoved(_ disk: DADisk) {
        guard let name = bsdName(disk) else { return }
        disks[name] = nil; rebuild()
    }

    private func makeInfo(bsd: String, disk: DADisk) -> VolumeInfo? {
        guard let cf = DADiskCopyDescription(disk) else { return nil }
        let desc = cf as NSDictionary
        let mountable = (desc[kDADiskDescriptionVolumeMountableKey] as? Bool) ?? false
        guard mountable else { return nil }
        let isInternal = (desc[kDADiskDescriptionDeviceInternalKey] as? Bool) ?? true
        let removable = (desc[kDADiskDescriptionMediaRemovableKey] as? Bool) ?? false
        let ejectable = (desc[kDADiskDescriptionMediaEjectableKey] as? Bool) ?? false
        let proto = (desc[kDADiskDescriptionDeviceProtocolKey] as? String) ?? ""
        // Escludo le immagini disco (.dmg)
        if proto == "Disk Image" { return nil }
        // Mostro i supporti esterni OPPURE rimovibili/espellibili (schede SD, chiavette…),
        // anche quando il lettore risulta "interno" (es. slot SD integrato).
        // Resta escluso il disco interno del Mac (interno e non rimovibile).
        guard !isInternal || removable || ejectable else { return nil }
        var name = (desc[kDADiskDescriptionVolumeNameKey] as? String) ?? bsd
        if name.isEmpty { name = bsd }
        if name == "EFI" { return nil }
        let mountURL = desc[kDADiskDescriptionVolumePathKey] as? URL
        // Escludo volumi di sistema / cryptex (es. "Metal Toolchain"): i supporti veri
        // (dischi, schede) sono montati sotto /Volumes; i cryptex stanno altrove.
        if let p = mountURL?.path, !(p == "/Volumes" || p.hasPrefix("/Volumes/")) { return nil }
        let mounted = mountURL != nil
        var total: Int64? = nil, free: Int64? = nil
        if let url = mountURL,
           let vals = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]) {
            if let t = vals.volumeTotalCapacity { total = Int64(t) }
            if let f = vals.volumeAvailableCapacity { free = Int64(f) }
        }
        if total == nil, let sz = desc[kDADiskDescriptionMediaSizeKey] as? NSNumber { total = sz.int64Value }
        // Lettore SD interno = protocollo "Secure Digital", oppure interno + rimovibile/espellibile
        let isCard = proto == "Secure Digital" || (isInternal && (removable || ejectable))
        return VolumeInfo(id: bsd, name: name, mounted: mounted, totalBytes: total,
                          freeBytes: free, isCard: isCard)
    }

    private func rebuild() {
        var list: [VolumeInfo] = []
        for (bsd, disk) in disks { if let info = makeInfo(bsd: bsd, disk: disk) { list.append(info) } }
        list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        store.volumes = list
        statusItem.isVisible = !list.isEmpty
    }

    // MARK: - Monta / Smonta

    private func toggle(_ bsd: String) {
        let v = store.volumes.first(where: { $0.id == bsd })
        let mounted = v?.mounted ?? false
        let name = v?.name ?? bsd
        runDiskutil(mounted ? ["unmount", bsd] : ["mount", bsd]) { [weak self] status, output in
            guard let self else { return }
            if status == 0 {
                if mounted { self.unmountFeedback(names: [name]) }
            } else if mounted {
                self.playFailSound()
                self.reportUnmountFailures([(bsd: bsd, name: name)])
            } else {
                self.showError(action: T("montare", "mount"), output: output)
            }
        }
    }

    // Menù rapido (tasto destro): agiscono su TUTTO (dischi + schede)
    private func mountAll() { mountVolumes(store.volumes.map { $0.id }) }
    private func unmountAll() { unmountVolumes(store.volumes.map { $0.id }, label: T("tutti i volumi", "all volumes")) }

    private func mountVolumes(_ ids: [String]) {
        for id in ids {
            guard let v = store.volumes.first(where: { $0.id == id }), !v.mounted else { continue }
            runDiskutil(["mount", id]) { [weak self] status, output in
                if status != 0 { self?.showError(action: T("montare", "mount"), output: output) }
            }
        }
    }

    private func unmountVolumes(_ ids: [String], label: String) {
        let mounted = store.volumes.filter { ids.contains($0.id) && $0.mounted }
        guard !mounted.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = T("Smontare \(label)?", "Unmount \(label)?")
        alert.informativeText = (appIsItalian
            ? "Verranno smontati \(mounted.count) volumi:\n"
            : "\(mounted.count) volumes will be unmounted:\n") +
            mounted.map { "• \($0.name)" }.joined(separator: "\n")
        alert.alertStyle = .warning
        alert.addButton(withTitle: T("Smonta tutti", "Unmount all"))
        alert.addButton(withTitle: T("Annulla", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        unmountBatch(mounted.map { (bsd: $0.id, name: $0.name) })
    }

    // Smonta un insieme di volumi; Funk solo se riescono TUTTI, altrimenti Basso + finestra
    private func unmountBatch(_ targets: [(bsd: String, name: String)]) {
        guard !targets.isEmpty else { return }
        let group = DispatchGroup()
        var succeeded: [String] = []
        var failed: [(bsd: String, name: String)] = []
        for t in targets {
            group.enter()
            runDiskutil(["unmount", t.bsd]) { status, _ in
                if status == 0 { succeeded.append(t.name) } else { failed.append(t) }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            if failed.isEmpty {
                self.unmountFeedback(names: succeeded)
            } else {
                self.playFailSound()
                self.reportUnmountFailures(failed)
            }
        }
    }

    // MARK: - Feedback di smontaggio (suono + eventuale notifica)

    private func unmountFeedback(names: [String]) {
        playDoneSound()
        if prefs.notifyUnmount && systemOutputIsSilent() {
            let title = names.count <= 1 ? T("Disco smontato", "Drive unmounted") : T("Dischi smontati", "Drives unmounted")
            let body = names.count <= 1
                ? T("\(names.first ?? "Disco") smontato. Puoi scollegarlo.",
                    "\(names.first ?? "Drive") unmounted. You can disconnect it.")
                : T("Smontati \(names.count) dischi. Puoi scollegarli.",
                    "\(names.count) drives unmounted. You can disconnect them.")
            postUnmountNotification(title: title, body: body)
        }
    }

    private func playDoneSound() {
        if doneSound == nil, let url = Bundle.main.url(forResource: "Funk", withExtension: "aiff") {
            doneSound = NSSound(contentsOf: url, byReference: false)
        }
        doneSound?.stop()
        doneSound?.play()
    }

    private func playFailSound() {
        if failSound == nil, let url = Bundle.main.url(forResource: "Basso", withExtension: "aiff") {
            failSound = NSSound(contentsOf: url, byReference: false)
        }
        failSound?.stop()
        failSound?.play()
    }

    // MARK: - Finestra "non smontato" (quale disco + quali app lo occupano)

    private func reportUnmountFailures(_ failures: [(bsd: String, name: String)]) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let detail = failures.map { (name: $0.name, apps: self.blockingProcesses(volumeName: $0.name)) }
            DispatchQueue.main.async { self.showFailureWindow(failures: failures, detail: detail) }
        }
    }

    // App/processi che tengono occupato il volume, via lsof sul mount point
    private func blockingProcesses(volumeName: String) -> [String] {
        let path = "/Volumes/\(volumeName)"
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        p.arguments = ["-w", "-Fc", path]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        var names = Set<String>()
        for line in text.split(separator: "\n") where line.hasPrefix("c") {
            let n = String(line.dropFirst())
            if !n.isEmpty { names.insert(n) }
        }
        names.remove("Drivy")
        return names.sorted { $0.lowercased() < $1.lowercased() }
    }

    private func showFailureWindow(failures: [(bsd: String, name: String)],
                                   detail: [(name: String, apps: [String])]) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = failures.count == 1
            ? T("«\(failures[0].name)» non è stato smontato", "“\(failures[0].name)” could not be unmounted")
            : T("\(failures.count) dischi non sono stati smontati", "\(failures.count) drives could not be unmounted")
        var body: [String] = []
        for d in detail {
            if d.apps.isEmpty {
                body.append(T("• \(d.name): occupato (nessuna app identificata)",
                              "• \(d.name): in use (no app identified)"))
            } else {
                body.append(T("• \(d.name) — in uso da: \(d.apps.joined(separator: ", "))",
                              "• \(d.name) — in use by: \(d.apps.joined(separator: ", "))"))
            }
        }
        body.append("")
        body.append(T("Chiudi le app elencate (o termina le operazioni in corso) e riprova. Non scollegare questi dischi finché non risultano smontati.",
                      "Close the listed apps (or finish any operations in progress) and try again. Don’t disconnect these drives until they are unmounted."))
        alert.informativeText = body.joined(separator: "\n")
        alert.addButton(withTitle: T("Riprova", "Retry"))
        alert.addButton(withTitle: T("OK", "OK"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            unmountBatch(failures)
        }
    }

    private func postUnmountNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    // L'uscita audio è muta o col volume a zero?
    private func systemOutputIsSilent() -> Bool {
        var deviceID = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var devAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &devAddr, 0, nil, &size, &deviceID) == noErr,
              deviceID != 0 else { return false }

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(deviceID, &muteAddr) {
            var muted: UInt32 = 0
            var ms = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(deviceID, &muteAddr, 0, nil, &ms, &muted) == noErr, muted != 0 {
                return true
            }
        }

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(deviceID, &volAddr) {
            var vol: Float32 = 1
            var vs = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &volAddr, 0, nil, &vs, &vol) == noErr, vol <= 0.0005 {
                return true
            }
        }
        return false
    }

    private func runDiskutil(_ args: [String], completion: @escaping (Int32, String) -> Void) {
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
            p.arguments = args
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
            do { try p.run() } catch {
                DispatchQueue.main.async { completion(-1, error.localizedDescription) }; return
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            DispatchQueue.main.async { completion(p.terminationStatus, String(data: data, encoding: .utf8) ?? "") }
        }
    }

    private func showError(action: String, output: String) {
        let alert = NSAlert()
        alert.messageText = T("Impossibile \(action) il volume", "Couldn't \(action) the volume")
        alert.informativeText = output.trimmingCharacters(in: .whitespacesAndNewlines)
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: - Campionamento velocità

    private func startSampling() {
        guard ioTimer == nil else { return }
        sampleIO()
        ioTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.sampleIO() }
    }
    private func stopSampling() {
        ioTimer?.invalidate(); ioTimer = nil
        io.reset()
        store.activity = [:]
    }
    private func sampleIO() {
        let bsds = store.volumes.map { $0.id }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let result = self.io.sample(volumes: bsds, now: Date())
            DispatchQueue.main.async {
                self.store.activity = result
                self.rebuild()                       // aggiorna anche lo spazio libero
                self.updateMenuBarIcon()
            }
        }
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem.button, let idle = menuBarIdle else { return }
        if prefs.menuBarActivity,
           store.activity.values.contains(where: { $0.read + $0.write > ioActiveThreshold }) {
            button.image = menuBarActive ?? idle
        } else {
            button.image = idle
        }
    }

    private func menuBarActivityChanged(_ on: Bool) {
        if on { startSampling() }
        else if !popover.isShown { stopSampling() }
        updateMenuBarIcon()
    }

    // MARK: - Popover

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            login.refresh()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            startSampling()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if !prefs.menuBarActivity { stopSampling() }
    }
}

// MARK: - main

// Modalità da riga di comando per attivare/disattivare l'avvio al login
if CommandLine.arguments.contains("--register-login") || CommandLine.arguments.contains("--unregister-login") {
    if #available(macOS 13.0, *) {
        do {
            if CommandLine.arguments.contains("--unregister-login") {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            print("login-status:\(SMAppService.mainApp.status.rawValue)")
        } catch { print("login-error:\(error.localizedDescription)") }
    } else { print("login-error:richiede macOS 13+") }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Istanza singola: se un'altra copia di Drivy è già in esecuzione (es. aperta per
// sbaglio da un'altra cartella), questa esce subito così non restano due processi.
let myPid = ProcessInfo.processInfo.processIdentifier
let others = NSRunningApplication.runningApplications(withBundleIdentifier: "com.jckft.drivy")
    .filter { $0.processIdentifier != myPid }
if !others.isEmpty {
    others.first?.activate(options: [])
    exit(0)
}

let controller = AppController()
app.run()
