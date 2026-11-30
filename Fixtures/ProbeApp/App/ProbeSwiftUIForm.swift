import SwiftUI
import UIKit

/// The SwiftUI form probe (docs/internals/probe-app.md#swiftui-form-probe): shown
/// instead of the touch surface when the app is launched with
/// `-ProbeSwiftUI YES`. A SwiftUI `TextField` with a label and an identifier,
/// and a text that shows the value bound to it, so `set-value` and `type`
/// can be checked against what the app's own state received.
enum ProbeSwiftUIForm {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "ProbeSwiftUI") }
    static let fieldIdentifier = "probe.swiftui.field"
    static let boundIdentifier = "probe.swiftui.bound"
    static let changesIdentifier = "probe.swiftui.changes"
    static let sliderIdentifier = "probe.swiftui.slider"
    static let levelIdentifier = "probe.swiftui.level"
    /// `-ProbeSameLabel YES`: a static text and a button that share the
    /// label "Save" and carry no identifier, so only their traits tell them
    /// apart (`--trait`), and a count of the button's presses.
    static var showsSameLabel: Bool { UserDefaults.standard.bool(forKey: "ProbeSameLabel") }
    static let sameLabel = "Save"
    static let savesIdentifier = "probe.swiftui.saves"

    @MainActor static func controller() -> UIViewController { UIHostingController(rootView: FormView()) }

    struct FormView: View {
        @State private var text = ""
        @State private var changes = 0
        @State private var level = 25.0
        @State private var saves = 0

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Text("SwiftUI form probe").font(.headline)
                TextField("Name", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Probe name")
                    .accessibilityIdentifier(ProbeSwiftUIForm.fieldIdentifier)
                // The bound value as the app holds it, quoted so an empty or
                // spaced value can be told apart.
                Text("Bound: \"\(text)\"")
                    .accessibilityIdentifier(ProbeSwiftUIForm.boundIdentifier)
                    .accessibilityValue(text)
                Text("Changes: \(changes)")
                    .accessibilityIdentifier(ProbeSwiftUIForm.changesIdentifier)
                    .accessibilityValue(String(changes))
                // A continuous slider and the value the app holds, for
                // `slider`: accessibility reports the slider as a percentage.
                Slider(value: $level, in: 0...100)
                    .accessibilityLabel("Probe level")
                    .accessibilityIdentifier(ProbeSwiftUIForm.sliderIdentifier)
                Text("Level: \(Int(level.rounded()))")
                    .accessibilityIdentifier(ProbeSwiftUIForm.levelIdentifier)
                    .accessibilityValue(String(format: "%.1f", level))
                if ProbeSwiftUIForm.showsSameLabel {
                    // The same label twice, with no identifier: a heading-like
                    // text and the button it names.
                    Text(ProbeSwiftUIForm.sameLabel)
                    Button(ProbeSwiftUIForm.sameLabel) { saves += 1 }
                        .buttonStyle(.borderedProminent)
                    Text("Saves: \(saves)")
                        .accessibilityIdentifier(ProbeSwiftUIForm.savesIdentifier)
                        .accessibilityValue(String(saves))
                }
                Spacer()
            }
            .padding(24)
            .onChange(of: text) { changes += 1 }
        }
    }
}
