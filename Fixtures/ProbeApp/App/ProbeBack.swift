import SwiftUI
import UIKit

/// The back probe (docs/internals/probe-app.md#back-probe): shown instead of
/// the touch surface when the app is launched with `-ProbeBack uikit` or
/// `-ProbeBack swiftui`. A navigation stack whose root offers a pushed
/// detail screen, an ordinary (dismissable) sheet and an alert with a
/// cancel button, each made the toolkit's standard way, so what "go back"
/// does on each can be read from a tree: the readout `probe.back.state`
/// names the last thing that happened (`root`, `pushed`, `popped`,
/// `sheet`, `sheet-dismissed`, `alert`, `alert-cancel`, `alert-ok`).
enum ProbeBack {
    static var requested: String? {
        switch UserDefaults.standard.string(forKey: "ProbeBack")?.lowercased() {
        case "uikit", "yes": "uikit"
        case "swiftui": "swiftui"
        default: nil
        }
    }

    static let stateIdentifier = "probe.back.state"
    static let pushIdentifier = "probe.back.push"
    static let sheetIdentifier = "probe.back.sheet"
    static let alertIdentifier = "probe.back.alert"
    static let detailIdentifier = "probe.back.detail"
    static let detailButtonIdentifier = "probe.back.detail.button"
    static let sheetContentIdentifier = "probe.back.sheet.content"
    static let sheetButtonIdentifier = "probe.back.sheet.button"

    @MainActor static func controller(_ kind: String) -> UIViewController {
        kind == "swiftui" ? Hosting(rootView: RootView()) : Navigation(rootViewController: UIKitRoot())
    }

    /// The two root controllers keep the probe's own rule for turning
    /// (`-ProbeAllowRotation NO`: portrait only), so the back probe can be
    /// letterboxed on an iPhone Duo's inner display as the touch surface is.
    final class Hosting: UIHostingController<RootView> {
        override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ProbeViewController.allowsRotation ? .all : .portrait }
    }

    final class Navigation: UINavigationController {
        override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ProbeViewController.allowsRotation ? .all : .portrait }
    }

    // MARK: SwiftUI

    struct RootView: View {
        @State private var path: [Int] = []
        @State private var state = "root"
        @State private var sheet = false
        @State private var alert = false

        var body: some View {
            NavigationStack(path: $path) {
                List {
                    Text("State: \(state)").accessibilityIdentifier(ProbeBack.stateIdentifier).accessibilityValue(state)
                    Button("Push detail") { path.append(1) }.accessibilityIdentifier(ProbeBack.pushIdentifier)
                    Button("Show sheet") { sheet = true }.accessibilityIdentifier(ProbeBack.sheetIdentifier)
                    Button("Show alert") { alert = true }.accessibilityIdentifier(ProbeBack.alertIdentifier)
                }
                .navigationTitle("Back probe (SwiftUI)")
                .navigationDestination(for: Int.self) { _ in
                    VStack(spacing: 16) {
                        Text("Detail").accessibilityIdentifier(ProbeBack.detailIdentifier)
                        Button("Detail button") {}.accessibilityIdentifier(ProbeBack.detailButtonIdentifier)
                    }
                    .navigationTitle("Detail")
                    .onAppear { state = "pushed" }
                }
            }
            .onChange(of: path) { _, new in if new.isEmpty, state == "pushed" { state = "popped" } }
            .sheet(isPresented: $sheet, onDismiss: { state = "sheet-dismissed" }) {
                VStack(spacing: 16) {
                    Text("Sheet").accessibilityIdentifier(ProbeBack.sheetContentIdentifier)
                    Button("Sheet button") {}.accessibilityIdentifier(ProbeBack.sheetButtonIdentifier)
                }
                .onAppear { state = "sheet" }
            }
            .alert("Probe alert", isPresented: $alert) {
                Button("Cancel", role: .cancel) { state = "alert-cancel" }
                Button("OK") { state = "alert-ok" }
            }
            .onChange(of: alert) { _, shown in if shown { state = "alert" } }
        }
    }

    // MARK: UIKit

    @MainActor final class UIKitRoot: UIViewController {
        private let stateLabel = UILabel()
        private var state = "root" {
            didSet {
                stateLabel.text = "State: \(state)"
                stateLabel.accessibilityValue = state
            }
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "Back probe (UIKit)"
            view.backgroundColor = .systemBackground
            stateLabel.accessibilityIdentifier = ProbeBack.stateIdentifier
            state = "root"
            let stack = UIStackView(arrangedSubviews: [
                stateLabel,
                button("Push detail", ProbeBack.pushIdentifier) { [weak self] in self?.push() },
                button("Show sheet", ProbeBack.sheetIdentifier) { [weak self] in self?.showSheet() },
                button("Show alert", ProbeBack.alertIdentifier) { [weak self] in self?.showAlert() },
            ])
            stack.axis = .vertical
            stack.spacing = 16
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 40),
            ])
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            if state == "pushed" { state = "popped" }
        }

        private func button(_ title: String, _ identifier: String, _ action: @escaping () -> Void) -> UIButton {
            let button = UIButton(configuration: .bordered(), primaryAction: UIAction(title: title) { _ in action() })
            button.accessibilityIdentifier = identifier
            return button
        }

        private func push() {
            let detail = UIViewController()
            detail.title = "Detail"
            detail.view.backgroundColor = .systemBackground
            detail.view.addSubview(content(label: "Detail", ProbeBack.detailIdentifier,
                                           button: "Detail button", ProbeBack.detailButtonIdentifier, in: detail.view))
            navigationController?.pushViewController(detail, animated: true)
            state = "pushed"
        }

        private func showSheet() {
            let sheet = Gone { [weak self] in self?.state = "sheet-dismissed" }
            sheet.view.backgroundColor = .systemBackground
            sheet.view.addSubview(content(label: "Sheet", ProbeBack.sheetContentIdentifier,
                                          button: "Sheet button", ProbeBack.sheetButtonIdentifier, in: sheet.view))
            sheet.modalPresentationStyle = .pageSheet
            present(sheet, animated: true)
            state = "sheet"
        }

        private func showAlert() {
            let alert = UIAlertController(title: "Probe alert", message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.state = "alert-cancel" })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.state = "alert-ok" })
            present(alert, animated: true)
            state = "alert"
        }


        private func content(label: String, _ labelIdentifier: String, button title: String, _ buttonIdentifier: String,
                             in parent: UIView) -> UIView {
            let text = UILabel()
            text.text = label
            text.accessibilityIdentifier = labelIdentifier
            let stack = UIStackView(arrangedSubviews: [text, button(title, buttonIdentifier) {}])
            stack.axis = .vertical
            stack.spacing = 16
            stack.frame = CGRect(x: 40, y: 160, width: 240, height: 120)
            return stack
        }
    }

    /// A sheet that reports when it has gone, however it was dismissed.
    @MainActor final class Gone: UIViewController {
        private let onGone: () -> Void
        init(_ onGone: @escaping () -> Void) {
            self.onGone = onGone
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }
        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if isBeingDismissed || presentingViewController == nil { onGone() }
        }
    }
}
