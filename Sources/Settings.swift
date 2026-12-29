import AppKit
import Combine

enum DisplayMode: String, CaseIterable, Identifiable {
    case notch, floating
    var id: String { rawValue }
    var label: String {
        switch self {
        case .notch: return "Under the camera (notch)"
        case .floating: return "Floating window"
        }
    }
}

enum ScrollMode: String, CaseIterable, Identifiable {
    case constant, voice
    var id: String { rawValue }
    var label: String {
        switch self {
        case .constant: return "Constant speed"
        case .voice: return "Follow my voice"
        }
    }
}

/// All user settings, saved to UserDefaults as they change.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var displayMode: DisplayMode { didSet { save(displayMode.rawValue, "displayMode") } }
    @Published var scrollMode: ScrollMode { didSet { save(scrollMode.rawValue, "scrollMode") } }
    @Published var wpm: Double { didSet { save(wpm, "wpm") } }
    @Published var fontSize: Double { didSet { save(fontSize, "fontSize") } }
    @Published var width: Double { didSet { save(width, "width") } }
    @Published var height: Double { didSet { save(height, "height") } }
    @Published var eyeLine: Double { didSet { save(eyeLine, "eyeLine") } }
    @Published var mirror: Bool { didSet { save(mirror, "mirror") } }
    @Published var hideFromCapture: Bool { didSet { save(hideFromCapture, "hideFromCapture") } }
    @Published var speechLocale: String { didSet { save(speechLocale, "speechLocale") } }

    var lastScript: String {
        get { UserDefaults.standard.string(forKey: "lastScript") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "lastScript") }
    }

    var floatingOrigin: CGPoint? {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: "floatX") != nil else { return nil }
            return CGPoint(x: d.double(forKey: "floatX"), y: d.double(forKey: "floatY"))
        }
        set {
            let d = UserDefaults.standard
            if let p = newValue {
                d.set(Double(p.x), forKey: "floatX")
                d.set(Double(p.y), forKey: "floatY")
            } else {
                d.removeObject(forKey: "floatX")
                d.removeObject(forKey: "floatY")
            }
        }
    }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "displayMode": DisplayMode.notch.rawValue,
            "scrollMode": ScrollMode.constant.rawValue,
            "wpm": 120.0,
            "fontSize": 24.0,
            "width": 540.0,
            "height": 240.0,
            "eyeLine": 0.5,
            "mirror": false,
            "hideFromCapture": true,
            "speechLocale": "en-GB",
        ])
        displayMode = DisplayMode(rawValue: d.string(forKey: "displayMode") ?? "") ?? .notch
        scrollMode = ScrollMode(rawValue: d.string(forKey: "scrollMode") ?? "") ?? .constant
        wpm = d.double(forKey: "wpm")
        fontSize = d.double(forKey: "fontSize")
        width = d.double(forKey: "width")
        height = d.double(forKey: "height")
        eyeLine = d.double(forKey: "eyeLine")
        mirror = d.bool(forKey: "mirror")
        hideFromCapture = d.bool(forKey: "hideFromCapture")
        speechLocale = d.string(forKey: "speechLocale") ?? "en-GB"
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
