import MapKit
import SwiftUI
import UIKit

/// A map with no location of the device: a fixed region, nothing asked for.
struct ProbeSheetMap: View {
    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 41.39, longitude: 2.17),
                                                        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))))
    }
}

/// The sheet probe (docs/internals/probe-app.md#sheet-probe): shown instead of
/// the touch surface when the app is launched with `-ProbeSheet YES`. Content
/// behind a SwiftUI sheet that rests at a low detent with background
/// interaction enabled, as an app's bottom panel over a map is built: a
/// button, a list of rows and a label whose text changes on a timer, inside
/// the sheet, and a button behind the sheet that the sheet covers.
/// `-ProbeSheetOverlay YES` draws the same panel as a custom overlay at the
/// bottom of the screen instead of a system sheet, and `-ProbeSheetMap YES`
/// puts a MapKit map behind either.
enum ProbeSheet {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "ProbeSheet") }
    static var isOverlay: Bool { UserDefaults.standard.bool(forKey: "ProbeSheetOverlay") }
    static var hasMap: Bool { UserDefaults.standard.bool(forKey: "ProbeSheetMap") }
    static let buttonIdentifier = "probe.sheet.button"
    static let pressesIdentifier = "probe.sheet.presses"
    static let listTapsIdentifier = "probe.sheet.listTaps"
    static let tickIdentifier = "probe.sheet.tick"
    static let advanceIdentifier = "probe.sheet.advance"
    static let coveredIdentifier = "probe.sheet.covered"
    static let backgroundIdentifier = "probe.sheet.background"
    static func rowIdentifier(_ number: Int) -> String { "probe.sheet.row.\(number)" }
    static let rowCount = 20
    /// The resting detent: the button, the press count and the first rows show.
    static let peekHeight: CGFloat = 300
    /// How often the tick label turns over, in seconds.
    static let tickSeconds: TimeInterval = 20

    @MainActor static func controller() -> UIViewController { UIHostingController(rootView: ContentView()) }

    struct ContentView: View {
        @State private var presented = true
        @State private var backgroundPresses = 0

        var body: some View {
            ZStack(alignment: .bottom) {
                background
                // Behind the panel at its peek: covered, so a press by
                // accessibility must be refused and a tap lands on the panel.
                Button("Covered button (\(backgroundPresses))") { backgroundPresses += 1 }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier(ProbeSheet.coveredIdentifier)
                    .padding(.bottom, 80)
                if ProbeSheet.isOverlay {
                    PanelView()
                        .frame(height: ProbeSheet.peekHeight)
                        .background(.regularMaterial, in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .sheet(isPresented: ProbeSheet.isOverlay ? .constant(false) : $presented) {
                PanelView()
                    .presentationDetents([.height(ProbeSheet.peekHeight), .medium, .large], selection: .constant(.height(ProbeSheet.peekHeight)))
                    .presentationBackgroundInteraction(.enabled(upThrough: .height(ProbeSheet.peekHeight)))
                    .presentationDragIndicator(.visible)
                    .interactiveDismissDisabled()
            }
        }

        @ViewBuilder private var background: some View {
            if ProbeSheet.hasMap {
                ProbeSheetMap().ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    Text("Sheet probe").font(.headline)
                    Text("Content behind the panel").accessibilityIdentifier(ProbeSheet.backgroundIdentifier)
                    Spacer()
                }
                .padding(.top, 60)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemTeal).opacity(0.25))
            }
        }
    }

    struct PanelView: View {
        @State private var presses = 0
        @State private var listTaps = 0
        @State private var ticks = 0

        var body: some View {
            VStack(spacing: 8) {
                Button("Open details") { presses += 1 }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier(ProbeSheet.buttonIdentifier)
                // One line, so the panel's layout is as before the count.
                HStack(spacing: 16) {
                    Text("Presses: \(presses)")
                        .accessibilityIdentifier(ProbeSheet.pressesIdentifier)
                        .accessibilityValue(String(presses))
                    Text("List taps: \(listTaps)")
                        .accessibilityIdentifier(ProbeSheet.listTapsIdentifier)
                        .accessibilityValue(String(listTaps))
                }
                List {
                    // A label that changes by itself, as a relative time does,
                    // for `wait --label`; the button beside it turns it over at once.
                    HStack {
                        Text("Tick \(ticks)").accessibilityIdentifier(ProbeSheet.tickIdentifier)
                        Spacer()
                        Button("Advance") { ticks += 1 }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier(ProbeSheet.advanceIdentifier)
                    }
                    ForEach(1...ProbeSheet.rowCount, id: \.self) { number in
                        Text("Row \(number)").accessibilityIdentifier(ProbeSheet.rowIdentifier(number))
                    }
                }
                .listStyle(.plain)
                // Counts every tap the list receives (its rows, and its
                // button too), so a tap meant for an element under the
                // panel can be seen landing on the list instead.
                .simultaneousGesture(TapGesture().onEnded { listTaps += 1 })
            }
            .padding(.top, 20)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(ProbeSheet.tickSeconds))
                    ticks += 1
                }
            }
        }
    }
}
