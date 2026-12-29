import SwiftUI
import Speech

struct SettingsView: View {
    @ObservedObject var s: AppSettings

    private let locales: [String] = SFSpeechRecognizer.supportedLocales()
        .map { $0.identifier.replacingOccurrences(of: "_", with: "-") }
        .sorted()

    private var localeOptions: [String] {
        locales.contains(s.speechLocale) ? locales : [s.speechLocale] + locales
    }

    var body: some View {
        Form {
            Section("Display") {
                Picker("Position", selection: $s.displayMode) {
                    ForEach(DisplayMode.allCases) { mode in Text(mode.label).tag(mode) }
                }
                Toggle("Hide from screen sharing and recordings", isOn: $s.hideFromCapture)
                Toggle("Mirror text (for a beam-splitter rig)", isOn: $s.mirror)
                sliderRow("Text size", value: $s.fontSize, range: 16...64, step: 1, label: "\(Int(s.fontSize)) pt")
                sliderRow("Width", value: $s.width, range: 320...1000, step: 10, label: "\(Int(s.width)) pt")
                sliderRow("Height", value: $s.height, range: 90...600, step: 10, label: "\(Int(s.height)) pt")
                sliderRow("Eye line", value: $s.eyeLine, range: 0.1...0.7, step: 0.05, ticks: true, label: "\(Int((s.eyeLine * 100).rounded()))%")
            }

            Section("Scrolling") {
                Picker("Mode", selection: $s.scrollMode) {
                    ForEach(ScrollMode.allCases) { mode in Text(mode.label).tag(mode) }
                }
                .pickerStyle(.segmented)
                sliderRow("Speed", value: $s.wpm, range: 50...300, step: 5, label: "\(Int(s.wpm)) wpm")
                Picker("Voice language", selection: $s.speechLocale) {
                    ForEach(localeOptions, id: \.self) { id in Text(name(for: id)).tag(id) }
                }
                Text("Voice mode works best with languages that put spaces between words.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Shortcuts (work in any app)") {
                shortcut("⌃⌥↩", "Play / pause")
                shortcut("⌃⌥P", "Show / hide prompter")
                shortcut("⌃⌥↑  ⌃⌥↓", "Faster / slower")
                shortcut("⌃⌥←  ⌃⌥→", "Back / forward a line")
                shortcut("⌃⌥R", "Back to the top")
                shortcut("⌃⌥V", "Switch constant / voice")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 640)
    }

    private func name(for id: String) -> String {
        Locale.current.localizedString(forIdentifier: id) ?? id
    }

    /// `step` snaps the value. With `ticks: false` it snaps in code instead,
    /// because a stepped Slider on macOS draws tick marks under the track.
    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, ticks: Bool = false, label: String) -> some View {
        HStack {
            Text(title).frame(width: 80, alignment: .leading)
            if ticks {
                Slider(value: value, in: range, step: step)
            } else {
                Slider(value: Binding(
                    get: { value.wrappedValue },
                    set: { value.wrappedValue = min(range.upperBound, max(range.lowerBound, ($0 / step).rounded() * step)) }
                ), in: range)
            }
            Text(label)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
        }
    }

    private func shortcut(_ keys: String, _ action: String) -> some View {
        HStack {
            Text(action)
            Spacer()
            Text(keys)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}
