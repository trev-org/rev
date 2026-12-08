#if os(macOS)
import RevCore
import SwiftUI

struct KeepAwakePanelOption: Identifiable, Equatable {
    enum Action: Equatable {
        case turnOff
        case indefinite
        case preset(KeepAwakeDurationPreset)
        case until
        case toggleAllowDisplaySleep
    }

    let id: String
    let title: String
    let subtitle: String?
    let systemImageName: String
    let isSelectedState: Bool
    let keywords: [String]
    let action: Action
}

@MainActor
protocol KeepAwakePanelStateProviding {
    var isActive: Bool { get }
    var statusSummary: String? { get }
    var shortcutDisplay: String? { get }
    var activeUntilLabel: String? { get }
    var isIndefiniteActive: Bool { get }
    var isUntilActive: Bool { get }
    func isPresetActive(_ preset: KeepAwakeDurationPreset) -> Bool
}

@MainActor
final class KeepAwakePanelModel: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { refresh(selectingFirst: true) } }
    }
    @Published private(set) var options: [KeepAwakePanelOption] = []
    @Published var selection = 0

    private var allOptions: [KeepAwakePanelOption] = []

    var selected: KeepAwakePanelOption? {
        options.indices.contains(selection) ? options[selection] : nil
    }

    func reset(from controller: KeepAwakePanelStateProviding, allowDisplaySleep: Bool) {
        query = ""
        selection = 0
        reload(from: controller, allowDisplaySleep: allowDisplaySleep, selectingFirst: true)
    }

    func reload(
        from controller: KeepAwakePanelStateProviding,
        allowDisplaySleep: Bool,
        selectingFirst: Bool = false
    ) {
        var items: [KeepAwakePanelOption] = []
        if controller.isActive {
            items.append(KeepAwakePanelOption(
                id: "turn-off",
                title: "Turn Off Keep Awake",
                subtitle: controller.statusSummary,
                systemImageName: "power",
                isSelectedState: false,
                keywords: ["off", "stop", "disable", "cancel", "end", "sleep"],
                action: .turnOff
            ))
        }
        items.append(KeepAwakePanelOption(
            id: "indefinite",
            title: "Indefinitely",
            subtitle: controller.shortcutDisplay,
            systemImageName: "infinity",
            isSelectedState: controller.isIndefiniteActive,
            keywords: ["indefinitely", "forever", "always", "on", "awake", "start"],
            action: .indefinite
        ))
        for preset in KeepAwakeDurationPreset.allCases {
            items.append(KeepAwakePanelOption(
                id: "preset-\(preset.rawValue)",
                title: preset.label,
                subtitle: nil,
                systemImageName: "timer",
                isSelectedState: controller.isPresetActive(preset),
                keywords: [preset.label, "timer", "duration", "minutes", "hours"],
                action: .preset(preset)
            ))
        }
        items.append(KeepAwakePanelOption(
            id: "until",
            title: controller.activeUntilLabel.map { "Until \($0)…" } ?? "Until…",
            subtitle: "Pick a time",
            systemImageName: "clock",
            isSelectedState: controller.isUntilActive,
            keywords: ["until", "time", "clock", "schedule"],
            action: .until
        ))
        items.append(KeepAwakePanelOption(
            id: "allow-display-sleep",
            title: "Allow display to sleep",
            subtitle: allowDisplaySleep ? "On" : "Off",
            systemImageName: "display",
            isSelectedState: allowDisplaySleep,
            keywords: ["display", "screen", "monitor", "sleep", "dim"],
            action: .toggleAllowDisplaySleep
        ))
        allOptions = items
        refresh(selectingFirst: selectingFirst)
    }

    func refresh(selectingFirst: Bool = false) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty {
            options = allOptions
        } else {
            options = allOptions.filter { option in
                if option.title.lowercased().contains(trimmed) { return true }
                if let subtitle = option.subtitle, subtitle.lowercased().contains(trimmed) {
                    return true
                }
                return option.keywords.contains { $0.lowercased().contains(trimmed) }
            }
        }
        selection = selectingFirst ? 0 : min(selection, max(0, options.count - 1))
    }

    func select(_ index: Int) {
        guard options.indices.contains(index) else { return }
        selection = index
    }

    func move(_ delta: Int) {
        guard !options.isEmpty else { return }
        selection = (selection + delta + options.count) % options.count
    }
}

struct KeepAwakePanelView: View {
    static let panelSize = CGSize(width: 430, height: 400)

    @ObservedObject var model: KeepAwakePanelModel
    let onChoose: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Keep Awake", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
            }
            .padding(14)
            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(model.options.enumerated()), id: \.element.id) { index, option in
                            let selected = index == model.selection
                            HStack(spacing: 10) {
                                Image(systemName: option.systemImageName)
                                    .frame(width: 24)
                                Text(option.title)
                                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                Spacer()
                                if let subtitle = option.subtitle {
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                                }
                                if option.isSelectedState {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(
                                selected ? Color.accentColor : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .id(option.id)
                            .contentShape(Rectangle())
                            .onTapGesture { model.select(index) }
                            .onTapGesture(count: 2) { model.select(index); onChoose() }
                        }
                        if model.options.isEmpty {
                            ContentUnavailableView("No Options", systemImage: "bolt.slash")
                                .padding(.top, 48)
                        }
                    }
                    .padding(6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .onChange(of: model.selection) { _, index in
                    guard model.options.indices.contains(index) else { return }
                    proxy.scrollTo(model.options[index].id, anchor: .center)
                }
            }

            Divider()
            Text("↑↓ Select   ↩ Apply   Esc Close")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25))
        )
    }
}
#endif
