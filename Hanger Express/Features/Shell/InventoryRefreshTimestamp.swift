import SwiftUI

extension View {
    func inventoryPullToRefresh(_ date: Date?, appModel: AppModel, scope: AppModel.RefreshScope) -> some View {
        modifier(InventoryRefreshTimestamp(date: date, appModel: appModel, scope: scope))
    }
}

struct InventoryPull: Equatable {
    let visibility: Double
    let hintVisibility: Double
    let ready: Bool

    init(distance: CGFloat) {
        visibility = min(1, max(0, (distance - 38) / 20))
        hintVisibility = min(1, max(0, (distance - 68) / 16))
        ready = distance >= 110
    }

    init(_ geometry: ScrollGeometry) {
        self.init(distance: -(geometry.contentOffset.y + geometry.contentInsets.top))
    }

    static func age(of date: Date, at now: Date, locale: Locale) -> String {
        let seconds = now.timeIntervalSince(date)
        guard seconds >= 60 else { return AppLocalizer.string("Just now") }
        let elapsed: DateComponents
        if seconds >= 86_400 {
            elapsed = DateComponents(day: -Int(seconds / 86_400))
        } else if seconds >= 3_600 {
            elapsed = DateComponents(hour: -Int(seconds / 3_600))
        } else {
            elapsed = DateComponents(minute: -Int(seconds / 60))
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.dateTimeStyle = .numeric
        return formatter.localizedString(from: elapsed)
    }
}

private struct InventoryRefreshTimestamp: ViewModifier {
    let date: Date?
    let appModel: AppModel
    let scope: AppModel.RefreshScope
    @Environment(\.isScrollEnabled) private var isScrollEnabled
    @State private var pull = InventoryPull(distance: 0)
    @State private var dragGeneration: UInt64?

    private var canRefresh: Bool {
        isScrollEnabled && dragGeneration == appModel.accountContextGeneration && !appModel.isRefreshing
    }

    private var pullHint: String {
        if scope == .full {
            return AppLocalizer.string(pull.ready ? "Release for full refresh" : "Pull further for full refresh")
        }
        return AppLocalizer.string(pull.ready ? "Release to refresh" : "Pull further to refresh")
    }

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always, axes: .vertical)
            .onScrollGeometryChange(for: InventoryPull.self) { InventoryPull($0) } action: { _, value in
                pull = value
            }
            // Track the finger separately from overscroll so momentum and scroll-to-top
            // animations cannot request a refresh. List and ScrollView share this gesture.
            .simultaneousGesture(
                DragGesture()
                    .onChanged { _ in
                        if dragGeneration == nil { dragGeneration = appModel.accountContextGeneration }
                    }
                    .onEnded { value in
                        defer { dragGeneration = nil }
                        guard value.translation.height > 0, pull.ready, canRefresh,
                              let generation = dragGeneration else { return }
                        Task {
                            guard generation == appModel.accountContextGeneration else { return }
                            await appModel.refresh(scope: scope)
                        }
                    }
            )
            .sensoryFeedback(.impact(weight: .light), trigger: pull.ready && canRefresh) { _, ready in ready }
            .overlay(alignment: .top) {
                if pull.visibility > 0 {
                    VStack(spacing: 4) {
                        RefreshTimeLabel(date: date)
                        if canRefresh && pull.hintVisibility > 0 {
                            Label {
                                Text(pullHint)
                            } icon: {
                                Image(systemName: "arrow.down")
                                    .rotationEffect(.degrees(pull.ready ? 180 : 0))
                                    .animation(.easeOut(duration: 0.15), value: pull.ready)
                            }
                            .foregroundStyle(Color.accentColor)
                            .opacity(pull.hintVisibility)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    // The large navigation title moves down with the list.
                    .offset(y: -34)
                    .opacity(pull.visibility)
                    .allowsHitTesting(false)
                }
            }
    }
}

private struct RefreshTimeLabel: View {
    let date: Date?

    var body: some View {
        VStack(spacing: 2) {
            if let date {
                let age = InventoryPull.age(of: date, at: .now, locale: AppLocalizer.currentLocale)
                Label(AppLocalizer.format("Last refresh · %@", age), systemImage: "clock")
                    .fontWeight(.medium)
                Text(AppLocalizer.displayDateTime(date))
                    .font(.caption2)
            } else {
                Label("Not refreshed", systemImage: "clock")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("inventory.lastRefresh")
    }
}
