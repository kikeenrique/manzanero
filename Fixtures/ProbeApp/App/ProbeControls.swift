import SwiftUI
import UIKit

/// The controls probe (docs/internals/probe-app.md#controls-probe): shown
/// instead of the touch surface when the app is launched with
/// `-ProbeControls YES`. A UIKit table at the top holds a row with a
/// `UISwitch`, a secure text field and a plain text field; a SwiftUI `Form`
/// below holds a `Toggle` and a `SecureField`. Each control has a readout
/// that a tree shows: a switch's state, a field's character count (never its
/// text), so the effect of `press`, `fill`, `type` and `set-value` can be
/// read without a screenshot.
enum ProbeControls {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "ProbeControls") }
    static let switchRowIdentifier = "probe.controls.switchRow"
    static let switchIdentifier = "probe.controls.switch"
    static let switchStateIdentifier = "probe.controls.switchState"
    static let secureIdentifier = "probe.controls.secure"
    static let secureCountIdentifier = "probe.controls.secureCount"
    static let plainIdentifier = "probe.controls.plain"
    static let plainCountIdentifier = "probe.controls.plainCount"
    static let toggleIdentifier = "probe.controls.toggle"
    static let toggleStateIdentifier = "probe.controls.toggleState"
    static let swiftUISecureIdentifier = "probe.controls.swiftuiSecure"
    static let swiftUISecureCountIdentifier = "probe.controls.swiftuiSecureCount"

    @MainActor static func controller() -> UIViewController { ProbeControlsViewController() }

    static func stateText(_ name: String, _ isOn: Bool) -> String { "\(name): \(isOn ? "on" : "off")" }
    static func countText(_ name: String, _ count: Int) -> String { "\(name): \(count) characters" }

    struct FormView: View {
        @State private var isOn = false
        @State private var secret = ""

        var body: some View {
            Form {
                Section("SwiftUI") {
                    Toggle("Probe toggle", isOn: $isOn)
                        .accessibilityIdentifier(ProbeControls.toggleIdentifier)
                    Text(ProbeControls.stateText("Toggle", isOn))
                        .accessibilityIdentifier(ProbeControls.toggleStateIdentifier)
                        .accessibilityValue(isOn ? "on" : "off")
                    SecureField("SwiftUI secret", text: $secret)
                        .accessibilityLabel("Probe SwiftUI secure field")
                        .accessibilityIdentifier(ProbeControls.swiftUISecureIdentifier)
                    // The length of the bound text as the app holds it, never the text.
                    Text(ProbeControls.countText("SwiftUI secure", secret.count))
                        .accessibilityIdentifier(ProbeControls.swiftUISecureCountIdentifier)
                        .accessibilityValue(String(secret.count))
                }
            }
        }
    }
}

/// The UIKit half of the controls probe, with the SwiftUI form as a child.
final class ProbeControlsViewController: UIViewController, UITableViewDataSource {
    private enum Row: Int, CaseIterable { case toggle, switchState, secure, secureCount, plain, plainCount }

    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let control = UISwitch()
    private let secure = UITextField()
    private let plain = UITextField()
    private let switchState = UILabel()
    private let secureCount = UILabel()
    private let plainCount = UILabel()
    private var refresh: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        control.accessibilityIdentifier = ProbeControls.switchIdentifier
        control.addTarget(self, action: #selector(update), for: .valueChanged)
        for (field, identifier, placeholder, isSecure) in [(secure, ProbeControls.secureIdentifier, "UIKit secret", true),
                                                           (plain, ProbeControls.plainIdentifier, "Plain text", false)] {
            field.accessibilityIdentifier = identifier
            field.accessibilityLabel = isSecure ? "Probe UIKit secure field" : "Probe plain field"
            field.placeholder = placeholder
            field.isSecureTextEntry = isSecure
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.spellCheckingType = .no
            field.addTarget(self, action: #selector(update), for: .editingChanged)
        }
        switchState.accessibilityIdentifier = ProbeControls.switchStateIdentifier
        secureCount.accessibilityIdentifier = ProbeControls.secureCountIdentifier
        plainCount.accessibilityIdentifier = ProbeControls.plainCountIdentifier
        table.dataSource = self
        table.isScrollEnabled = false
        table.register(UITableViewCell.self, forCellReuseIdentifier: "row")

        let form = UIHostingController(rootView: ProbeControls.FormView())
        addChild(form)
        for subview in [table, form.view!] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        form.didMove(toParent: self)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: guide.topAnchor),
            table.leadingAnchor.constraint(equalTo: guide.leadingAnchor), table.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            table.heightAnchor.constraint(equalToConstant: 360),
            form.view.topAnchor.constraint(equalTo: table.bottomAnchor),
            form.view.leadingAnchor.constraint(equalTo: guide.leadingAnchor), form.view.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            form.view.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
        ])
        update()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // An accessibility value set on a field may send no editing event, so
        // the readouts also follow the controls' own state twice a second.
        refresh = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        refresh?.invalidate()
        refresh = nil
    }

    @objc private func update() {
        let switchText = ProbeControls.stateText("Switch", control.isOn)
        if switchState.text != switchText {
            switchState.text = switchText
            switchState.accessibilityValue = control.isOn ? "on" : "off"
        }
        for (label, field, name) in [(secureCount, secure, "UIKit secure"), (plainCount, plain, "Plain")] {
            let count = field.text?.count ?? 0
            let text = ProbeControls.countText(name, count)
            if label.text != text {
                label.text = text
                label.accessibilityValue = String(count)
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { Row.allCases.count }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { "UIKit" }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        cell.selectionStyle = .none
        guard let row = Row(rawValue: indexPath.row) else { return cell }
        switch row {
        case .toggle:
            var content = cell.defaultContentConfiguration()
            content.text = "Probe switch"
            cell.contentConfiguration = content
            cell.accessoryView = control
            cell.accessibilityIdentifier = ProbeControls.switchRowIdentifier
        case .switchState: embed(switchState, in: cell)
        case .secure: embed(secure, in: cell)
        case .secureCount: embed(secureCount, in: cell)
        case .plain: embed(plain, in: cell)
        case .plainCount: embed(plainCount, in: cell)
        }
        return cell
    }

    private func embed(_ content: UIView, in cell: UITableViewCell) {
        content.removeFromSuperview()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(content)
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            content.topAnchor.constraint(equalTo: margins.topAnchor),
            content.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),
        ])
    }
}
