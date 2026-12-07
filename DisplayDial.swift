import SwiftUI
import ColorSync

// Shells out to m1ddc (brew install m1ddc), which talks DDC/CI to the monitor.
let m1ddc = "/opt/homebrew/bin/m1ddc"

@discardableResult
func run(_ args: [String]) -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: m1ddc); p.arguments = args
    let out = Pipe(); p.standardOutput = out; p.standardError = out
    try? p.run(); p.waitUntilExit()
    return String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

// First display that answers DDC (built-in screens don't).
// Re-found whenever screens change, so plugging HDMI in after launch works.

// Night colour is done on the Mac side (the monitor ignores DDC colour gain):
// scale the external screen's gamma to match a colour temperature in kelvin.
func externalIDs() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 8); var n: UInt32 = 0
    CGGetOnlineDisplayList(8, &ids, &n)
    return ids.prefix(Int(n)).filter { CGDisplayIsBuiltin($0) == 0 }
}
// Each monitor's fixed system UUID (what m1ddc's `display <uuid>` expects), so we never guess by list position.
func uuid(_ id: CGDirectDisplayID) -> String { CFUUIDCreateString(nil, CGDisplayCreateUUIDFromDisplayID(id).takeRetainedValue()) as String }
func screenName(_ id: CGDirectDisplayID) -> String {
    NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id }?.localizedName ?? "Monitor"
}
// The monitor the sliders control (picker in the panel when more than one is connected).
var selectedID: CGDirectDisplayID? {
    let ids = externalIDs(); let want = d.string(forKey: "selected")
    return ids.first { uuid($0) == want } ?? ids.first
}
var display: String { selectedID.map(uuid) ?? "none" }
// DDC can be slow right after plug-in or wake: retry a few times; nil = no answer.
func readDDC(_ k: String) -> Double? {
    for i in 0..<3 {
        if let v = Double(run(["display", display, "get", k])) { return v }
        if i < 2 { Thread.sleep(forTimeInterval: 0.4) }
    }
    return nil
}
// Tanner Helland's blackbody approximation, normalised so 6500K = white.
func rgb(_ k: Double) -> (Double, Double, Double) {
    func raw(_ k: Double) -> (Double, Double, Double) {
        let t = k / 100
        let r = t <= 66 ? 255 : 329.7 * pow(t - 60, -0.1332)
        let g = t <= 66 ? 99.47 * log(t) - 161.12 : 288.12 * pow(t - 60, -0.0755)
        let b = t >= 66 ? 255 : t <= 19 ? 0 : 138.52 * log(t - 10) - 305.04
        return (r, g, b)
    }
    let (r, g, b) = raw(k), (wr, wg, wb) = raw(6500)
    func c(_ x: Double) -> Double { min(max(x, 0), 1) }
    return (c(r / wr), c(g / wg), c(b / wb))
}
// White balance fix for the panel (monitor ignores DDC colour gain). tint: -2 pink ... +2 green, temp: -2 cool ... +2 warm.
func wbMultipliers(_ tint: Double, _ temp: Double) -> (Double, Double, Double) {
    var r = 1.0, g = 1.0, b = 1.0
    if tint > 0 { r -= 0.08 * tint; b -= 0.08 * tint } else { g += 0.08 * tint }
    if temp > 0 { b -= 0.10 * temp } else { r += 0.10 * temp }
    return (r, g, b)
}

// gamma > 1 deepens shadows/midtones (1.09 ≈ moving from the Mac's 2.2 curve to cinema's 2.4).
func applyColour(kelvin k: Double, gamma: Double = 1) {
    if preview { return }
    // Night/movie colour goes to every external monitor; each keeps its own white balance fix.
    let ids = externalIDs()
    let wbs = ids.map { (d.double(forKey: "wbTint-\(uuid($0))"), d.double(forKey: "wbTemp-\(uuid($0))")) }
    // Nothing to change: hand the screens back to macOS/ColorSync instead of writing a "neutral" table over them.
    if k >= 6500 && gamma == 1 && wbs.allSatisfy({ $0 == (0, 0) }) { CGDisplayRestoreColorSyncSettings(); return }
    let (kr, kg, kb) = rgb(k)
    for (id, (tint, temp)) in zip(ids, wbs) {
        let (wr, wg, wb) = wbMultipliers(tint, temp)
        CGSetDisplayTransferByFormula(id, 0, Float(kr * wr), Float(gamma), 0, Float(kg * wg), Float(gamma), 0, Float(kb * wb), Float(gamma))
    }
}

// Vivid colours: sRGB profile lets the wide-gamut panel stretch colours (punchy); off = monitor's own profile (accurate).
// Greys stay R=G=B in both, so the white balance fix holds.
let displayClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
let srgbURL = "file:///System/Library/ColorSync/Profiles/sRGB%20Profile.icc"
func profileState(_ id: CGDirectDisplayID) -> (key: String, custom: String?) {
    let info = ColorSyncDeviceCopyDeviceInfo(displayClass, CGDisplayCreateUUIDFromDisplayID(id).takeRetainedValue())?.takeRetainedValue() as? [String: Any] ?? [:]
    let factory = info[kColorSyncFactoryProfiles.takeUnretainedValue() as String] as? [String: Any] ?? [:]
    let key = factory[kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String] as? String ?? "1"
    let custom = (info[kColorSyncCustomProfiles.takeUnretainedValue() as String] as? [String: Any])?[key]
    return (key, (custom as? URL)?.absoluteString ?? (custom as? String))
}
func isVivid() -> Bool { selectedID.map { profileState($0).custom == srgbURL } ?? false }
func setVivid(_ on: Bool) {
    if preview { return }
    for id in [selectedID].compactMap({ $0 }) {
        let key = profileState(id).key
        let value: Any = on ? URL(string: srgbURL)! : kCFNull!  // null = monitor's own profile
        ColorSyncDeviceSetCustomProfiles(displayClass, CGDisplayCreateUUIDFromDisplayID(id).takeRetainedValue(), [key: value] as CFDictionary)
    }
}

let presets: [(String, Double)] = [("Soft", 5000), ("Warm", 4000), ("Sunset", 3000), ("Candle", 2000), ("Red", 1200)]
let preview = CommandLine.arguments.contains("--preview")
let d = preview ? UserDefaults(suiteName: "mc.preview")! : UserDefaults.standard

final class Model: ObservableObject {
    @Published var values: [String: Double] = [:]
    @Published var night = d.bool(forKey: "night") { didSet { if night && movie { movie = false }; changed(oldValue != night) } }
    @Published var kelvin = d.object(forKey: "kelvin") as? Double ?? 3400 { didSet { save() } }
    @Published var dim = d.bool(forKey: "dim") { didSet { changed(night) } }
    @Published var nightBrightness = d.object(forKey: "nightBrightness") as? Double ?? 30 { didSet { save() } }
    // Movie mode: neutral D65 colour (6500K), cinema gamma, its own brightness/contrast.
    @Published var movie = d.bool(forKey: "movie") { didSet { if movie && night { night = false }; changed(oldValue != movie) } }
    @Published var movieBrightness = d.object(forKey: "movieBrightness") as? Double ?? 80 { didSet { save() } }
    @Published var movieContrast = d.object(forKey: "movieContrast") as? Double ?? 80 { didSet { save() } }
    // White balance is per monitor (a fix for one panel is wrong for another).
    @Published var wbTint = d.double(forKey: "wbTint-\(display)") { didSet { d.set(wbTint, forKey: "wbTint-\(display)"); save() } }
    @Published var wbTemp = d.double(forKey: "wbTemp-\(display)") { didSet { d.set(wbTemp, forKey: "wbTemp-\(display)"); save() } }
    @Published var monitors: [CGDirectDisplayID] = externalIDs()
    @Published var selected = display { didSet { if oldValue != selected { d.set(selected, forKey: "selected"); loadMonitor() } } }
    func loadMonitor() {
        wbTint = d.double(forKey: "wbTint-\(display)"); wbTemp = d.double(forKey: "wbTemp-\(display)")
        vivid = isVivid(); refresh()
    }
    @Published var vivid = isVivid() { didSet { if oldValue != vivid { setVivid(vivid); save() } } }
    @Published var cinemaGamma = d.object(forKey: "cinemaGamma") as? Bool ?? true { didSet { save() } }
    let props = ["luminance": "Brightness", "contrast": "Contrast"]

    init() {
        // One-time move of the old single white balance onto the monitor it was tuned on.
        if let t = d.object(forKey: "wbTint") as? Double {
            d.set(t, forKey: "wbTint-\(display)"); d.set(d.double(forKey: "wbTemp"), forKey: "wbTemp-\(display)")
            d.removeObject(forKey: "wbTint"); d.removeObject(forKey: "wbTemp")
            wbTint = t; wbTemp = d.double(forKey: "wbTemp-\(display)")
        }
        refresh(); save()
        if overridden || d.bool(forKey: "monitorOverridden") { applyMonitor() }  // apply, or undo a leftover override
        // macOS resets gamma on wake / reconnect: re-apply.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.screensChanged() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.save() }
        }
    }
    func save() {
        for (k, v) in ["night": night, "kelvin": kelvin, "dim": dim, "nightBrightness": nightBrightness,
                       "movie": movie, "movieBrightness": movieBrightness,
                       "movieContrast": movieContrast, "cinemaGamma": cinemaGamma] as [String: Any] { d.set(v, forKey: k) }
        if movie { applyColour(kelvin: 6500, gamma: cinemaGamma ? 2.4 / 2.2 : 1) }
        else { applyColour(kelvin: night ? kelvin : 6500) }
    }
    // Menu-bar icon only shows while the external monitor is connected.
    @Published var connected = !externalIDs().isEmpty
    func screensChanged() {
        let now = !externalIDs().isEmpty
        if now && !connected {  // just plugged in: give the monitor a moment, then re-apply everything
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                self.reconnect(tries: 5)
            }
        }
        connected = now; monitors = externalIDs()
        if display != selected { selected = display }  // selected monitor unplugged: fall back to another
        save()
    }
    func reconnect(tries: Int) {
        if refresh() { save(); if overridden { applyMonitor() } }
        else if tries > 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.reconnect(tries: tries - 1) } }
    }
    func changed(_ affectsMonitor: Bool) { save(); if affectsMonitor { applyMonitor() } }

    // The top sliders are the "global" levels and never show a mode's values.
    // The monitor gets the movie or night-dim levels only while that mode is on.
    var dimActive: Bool { night && dim }
    var overridden: Bool { movie || dimActive }
    func applyMonitor() {
        if preview { return }
        let b = movie ? movieBrightness : dimActive ? nightBrightness : (values["luminance"] ?? 80)
        let c = movie ? movieContrast : (values["contrast"] ?? 50)
        run(["display", display, "set", "luminance", String(Int(b))])
        run(["display", display, "set", "contrast", String(Int(c))])
        d.set(overridden, forKey: "monitorOverridden")  // so a mode's level is never saved as global
    }
    func globalChanged() {  // touching a top slider ends movie mode and night dimming
        d.set(values["luminance"], forKey: "globalBrightness"); d.set(values["contrast"], forKey: "globalContrast")
        if movie { movie = false }
        if dim { dim = false }
        applyMonitor()
    }
    @discardableResult
    func refresh() -> Bool {
        if preview { values = ["luminance": 66, "contrast": 50]; return true }
        // A failed read must never become 0 and get saved: keep the last known values instead.
        guard let lum = readDDC("luminance"), let con = readDDC("contrast") else {
            values["luminance"] = values["luminance"] ?? d.object(forKey: "globalBrightness") as? Double ?? 80
            values["contrast"] = values["contrast"] ?? d.object(forKey: "globalContrast") as? Double ?? 50
            return false
        }
        values["luminance"] = lum; values["contrast"] = con
        // While a mode is on the monitor reports its levels; show the saved global levels instead.
        if d.bool(forKey: "monitorOverridden") || d.bool(forKey: "monitorDimmed") {
            values["luminance"] = d.object(forKey: "globalBrightness") as? Double ?? values["luminance"]
            values["contrast"] = d.object(forKey: "globalContrast") as? Double ?? values["contrast"]
        } else {
            d.set(values["luminance"], forKey: "globalBrightness"); d.set(values["contrast"], forKey: "globalContrast")
        }
        d.removeObject(forKey: "monitorDimmed")
        return true
    }
}

struct Row<Content: View>: View {
    let icon: String; @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 10) { Image(systemName: icon).frame(width: 18).foregroundStyle(.secondary); content }
    }
}

struct SliderRow: View {
    let icon: String; let label: String; @Binding var value: Double
    var range: ClosedRange<Double> = 0...100; var step: Double = 1
    var text: (Double) -> String = { "\(Int($0))" }
    var commit: () -> Void = {}
    var body: some View {
        Row(icon: icon) {
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text(label); Spacer(); Text(text(value)).monospacedDigit().foregroundStyle(.secondary) }.font(.callout)
                Slider(value: Binding(get: { value }, set: { value = ($0 / step).rounded() * step }), in: range) { editing in if !editing { commit() } }
                    .controlSize(.small)
            }
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct Panel: View {
    @ObservedObject var m: Model
    func binding(_ k: String) -> Binding<Double> { Binding(get: { m.values[k] ?? 0 }, set: { m.values[k] = $0 }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if m.monitors.count > 1 {
                Picker("", selection: $m.selected) {
                    ForEach(m.monitors, id: \.self) { Text(screenName($0)).tag(uuid($0)) }
                }.pickerStyle(.segmented).labelsHidden()
            } else {
                Text(m.monitors.first.map(screenName) ?? "No monitor").font(.headline).padding(.horizontal, 4)
            }

            Card {
                SliderRow(icon: "sun.max", label: "Brightness", value: binding("luminance")) { m.globalChanged() }
                SliderRow(icon: "circle.lefthalf.filled", label: "Contrast", value: binding("contrast")) { m.globalChanged() }
                Row(icon: "sparkles") {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Vivid colours").font(.callout)
                        Text(m.vivid ? "Punchy, like Apple RGB without the crushed shadows" : "Accurate colour (monitor's own profile)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $m.vivid).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                }
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 12) {
                        SliderRow(icon: "drop", label: "Tint   pink ← → green", value: $m.wbTint, range: -2...2, step: 0.05,
                                  text: { String(format: "%+.0f", $0 * 50) })
                        SliderRow(icon: "thermometer.medium", label: "Temperature   cool ← → warm", value: $m.wbTemp, range: -2...2, step: 0.05,
                                  text: { String(format: "%+.0f", $0 * 50) })
                        HStack {
                            Button("Find neutral grey…") { GreyPicker.open(m) }.controlSize(.small)
                            Button("Reset") { m.wbTint = 0; m.wbTemp = 0 }.controlSize(.small)
                        }.padding(.leading, 28)
                    }.padding(.top, 8)
                } label: {
                    Row(icon: "paintpalette") { Text("White balance").font(.callout) }
                }
            }

            Card {
                Row(icon: m.night ? "moon.fill" : "moon") {
                    Text("Night mode").font(.callout.weight(.medium)); Spacer()
                    Toggle("", isOn: $m.night).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
                if m.night {
                    SliderRow(icon: "thermometer.medium", label: "Warmth",
                              value: Binding(get: { 7700 - m.kelvin }, set: { m.kelvin = 7700 - $0 }),
                              range: 1200...6500, step: 100, text: { "\(Int(7700 - $0))K" })
                    HStack(spacing: 6) {
                        ForEach(presets, id: \.0) { p in
                            let on = abs(m.kelvin - p.1) < 50
                            Button { m.kelvin = p.1 } label: {
                                Text(p.0).font(.caption).frame(maxWidth: .infinity).padding(.vertical, 5)
                                    .background(on ? Color.orange : Color.secondary.opacity(0.15), in: Capsule())
                                    .foregroundStyle(on ? .white : .primary)
                            }.buttonStyle(.plain)
                        }
                    }.padding(.leading, 28)
                    Divider()
                    Row(icon: "sun.min") {
                        Text("Dim at night").font(.callout); Spacer()
                        Toggle("", isOn: $m.dim).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    }
                    if m.dim {
                        SliderRow(icon: "", label: "Night brightness", value: $m.nightBrightness) {
                            if m.dimActive { m.applyMonitor() }
                        }
                    }
                }
            }

            Card {
                Row(icon: m.movie ? "film.fill" : "film") {
                    Text("Movie mode").font(.callout.weight(.medium)); Spacer()
                    Toggle("", isOn: $m.movie).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
                if m.movie {
                    SliderRow(icon: "sun.max", label: "Brightness", value: $m.movieBrightness) { m.applyMonitor() }
                    SliderRow(icon: "circle.lefthalf.filled", label: "Contrast", value: $m.movieContrast) { m.applyMonitor() }
                    Row(icon: "circle.bottomhalf.filled") {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Cinema gamma").font(.callout)
                            Text("Deeper shadows, like a film master").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $m.cinemaGamma).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    }
                    Text("Natural colour (6500K) · night mode paused").font(.caption).foregroundStyle(.secondary).padding(.leading, 28)
                }
            }

            HStack {
                Text(m.movie ? "Movie mode on" : m.night ? "Night mode on · \(String(Int(m.kelvin)))K" : "Normal").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
            }.padding(.horizontal, 4)
        }
        .padding(12).frame(width: 320)
        .onAppear { m.refresh() }
    }
}

// "Pick the grey" test: 5x5 squares, each tinted by an offset from the current correction.
// Clicking one adds that offset; repeat until the middle square looks neutral.
struct GreyGrid: View {
    @ObservedObject var m: Model
    let steps = [-0.6, -0.3, 0, 0.3, 0.6]
    var body: some View {
        VStack(spacing: 14) {
            Text("Click the square that looks most neutral grey (no pink, green, blue or yellow)").font(.headline)
            Text("Tip: compare with a grey on your MacBook screen. Click again until the centre square looks right.")
                .font(.callout).foregroundStyle(.secondary)
            VStack(spacing: 8) {
                ForEach(steps.reversed(), id: \.self) { temp in
                    HStack(spacing: 8) {
                        ForEach(steps, id: \.self) { tint in
                            let (r, g, b) = wbMultipliers(tint, temp)
                            Rectangle().fill(Color(.sRGB, red: 0.62 * r, green: 0.62 * g, blue: 0.62 * b))
                                .frame(width: 110, height: 80)
                                .overlay(tint == 0 && temp == 0 ? RoundedRectangle(cornerRadius: 2).stroke(.white.opacity(0.5), lineWidth: 1) : nil)
                                .onTapGesture { m.wbTint = min(max(m.wbTint + tint, -2), 2); m.wbTemp = min(max(m.wbTemp + temp, -2), 2) }
                        }
                    }
                }
            }
            HStack {
                Text("left = pinker · right = greener · top = warmer · bottom = cooler").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "Tint %+.0f · Temp %+.0f", m.wbTint * 50, m.wbTemp * 50)).font(.caption).monospacedDigit()
                Button("Reset") { m.wbTint = 0; m.wbTemp = 0 }
                Button("Done") { GreyPicker.window?.close() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).background(Color.black).environment(\.colorScheme, .dark)
    }
}
enum GreyPicker {
    static var window: NSWindow?
    static func open(_ m: Model) {
        let w = window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Find neutral grey"; w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: GreyGrid(m: m)); w.setContentSize(w.contentView!.fittingSize)
        if let ext = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) == 0 } ?? false }) {
            w.setFrameOrigin(NSPoint(x: ext.frame.midX - w.frame.width / 2, y: ext.frame.midY - w.frame.height / 2))
        }
        window = w; NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    static var model: Model?
    func applicationDidFinishLaunching(_ n: Notification) {
        if CommandLine.arguments.contains("--grey"), let m = AppDelegate.model { GreyPicker.open(m) }
        guard preview, let m = AppDelegate.model else { return }
        let w = NSWindow(contentRect: .init(x: 200, y: 200, width: 320, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: Panel(m: m).background(.regularMaterial))
        w.setContentSize(w.contentView!.fittingSize); w.orderFrontRegardless(); window = w
        try? String(w.windowNumber).write(toFile: "/tmp/mc_preview_window", atomically: true, encoding: .utf8)
    }
}

@main struct App: SwiftUI.App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var m: Model
    init() { let m = Model(); AppDelegate.model = m; _m = StateObject(wrappedValue: m) }
    var body: some Scene {
        MenuBarExtra("Monitor", systemImage: m.movie ? "film.fill" : m.night ? "moon.fill" : "sun.max", isInserted: Binding(get: { m.connected && !preview }, set: { _ in })) {
            Panel(m: m)
        }.menuBarExtraStyle(.window)
    }
}
