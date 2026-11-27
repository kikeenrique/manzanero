import UIKit

/// The many-elements probe (docs/internals/probe-app.md#many-elements-probe):
/// shown instead of the touch surface when the app is launched with
/// `-ProbeMany <n>`. A scroll view of n labels that all stay in the view
/// hierarchy, so the accessibility tree holds every one of them, for trees
/// larger than `tree`'s bound. Above it, a button nested several views deep,
/// which sits after every label in the tree's breadth-first order although it
/// is on the screen, and a label that counts its presses.
final class ProbeManyViewController: UIViewController {
    /// The number of labels asked for, 1...5000; nil when the option is absent.
    static var requestedCount: Int? {
        let count = UserDefaults.standard.integer(forKey: "ProbeMany")
        return count > 0 ? min(count, maximumCount) : nil
    }
    static let maximumCount = 5000
    /// Labels per section: a device answers at most 512 children per element.
    static let sectionSize = 50
    static func itemIdentifier(_ number: Int) -> String { "probe.many.item.\(number)" }
    static let deepIdentifier = "probe.many.deep"
    static let pressesIdentifier = "probe.many.presses"
    static let countIdentifier = "probe.many.count"
    /// How many plain views the button is nested in: enough to put it one
    /// level below the labels, few enough to stay within the depth of 10 that
    /// a simulator falls back to for a large tree.
    static let nesting = 3

    private let count: Int
    private let presses = UILabel()
    private var pressCount = 0

    init(count: Int) {
        self.count = count
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let total = UILabel()
        total.text = "Items: \(count)"
        total.accessibilityIdentifier = Self.countIdentifier
        total.accessibilityValue = String(count)
        presses.text = "Presses: 0"
        presses.accessibilityIdentifier = Self.pressesIdentifier
        presses.accessibilityValue = "0"

        let button = UIButton(configuration: .filled(), primaryAction: UIAction(title: "Deep button") { [weak self] _ in self?.pressed() })
        button.accessibilityIdentifier = Self.deepIdentifier
        var holder: UIView = button
        for _ in 0..<Self.nesting {
            let wrapper = UIView()
            holder.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(holder)
            NSLayoutConstraint.activate([
                holder.topAnchor.constraint(equalTo: wrapper.topAnchor), holder.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
                holder.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor), holder.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            ])
            holder = wrapper
        }

        let header = UIStackView(arrangedSubviews: [total, presses, holder])
        header.axis = .horizontal
        header.spacing = 12
        header.alignment = .center

        let items = UIStackView()
        items.axis = .vertical
        items.spacing = 4
        var number = 1
        while number <= count {
            let section = UIStackView()
            section.axis = .vertical
            section.spacing = 4
            for item in number...min(number + Self.sectionSize - 1, count) {
                let label = UILabel()
                label.text = "Item \(item)"
                label.accessibilityIdentifier = Self.itemIdentifier(item)
                section.addArrangedSubview(label)
            }
            items.addArrangedSubview(section)
            number += Self.sectionSize
        }
        let scroll = UIScrollView()
        scroll.addSubview(items)

        for subview in [header, scroll] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        items.translatesAutoresizingMaskIntoConstraints = false
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: guide.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            items.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            items.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            items.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            items.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            items.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
        ])
    }

    private func pressed() {
        pressCount += 1
        presses.text = "Presses: \(pressCount)"
        presses.accessibilityValue = String(pressCount)
    }
}
