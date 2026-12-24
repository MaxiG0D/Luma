//
//  LumaShortcutStore.swift
//  Luma
//

#if !os(tvOS)
import Foundation
import Combine

struct LumaShortcut: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var keys: [String]
    var isBuiltIn: Bool

    init(id: UUID = UUID(), name: String, keys: [String], isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.keys = keys
        self.isBuiltIn = isBuiltIn
    }

    var legend: String {
        LumaShortcutStore.formatLegend(for: keys)
    }
}

final class LumaShortcutStore: ObservableObject {
    static let shared = LumaShortcutStore()

    private static let storageKey = "LumaCustomShortcutsV1"

    static let availableModifiers: [String] = ["CTRL", "ALT", "SHIFT", "WIN"]

    static let availablePrimaryKeys: [String] = [
        "ESC", "TAB", "ENTER", "SPACE", "DEL",
        "F1", "F2", "F3", "F4", "F5", "F6",
        "F7", "F8", "F9", "F10", "F11", "F12",
        "D", "G", "M", "N", "S"
    ]

    static let defaultShortcuts: [LumaShortcut] = [
        LumaShortcut(name: "Escape", keys: ["ESC"], isBuiltIn: true),
        LumaShortcut(name: "Switch App", keys: ["ALT", "TAB"], isBuiltIn: true),
        LumaShortcut(name: "Quick Save", keys: ["F5"], isBuiltIn: true),
        LumaShortcut(name: "Steam", keys: ["SHIFT", "TAB"], isBuiltIn: true),
        LumaShortcut(name: "Fullscreen", keys: ["ALT", "ENTER"], isBuiltIn: true),
        LumaShortcut(name: "Save Clip", keys: ["ALT", "F10"], isBuiltIn: true),
        LumaShortcut(name: "Task Menu", keys: ["CTRL", "ALT", "DEL"], isBuiltIn: true)
    ]

    @Published private(set) var shortcuts: [LumaShortcut]

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([LumaShortcut].self, from: data) {
            self.shortcuts = decoded
        } else {
            self.shortcuts = Self.defaultShortcuts
        }
    }

    static func displayLabel(for key: String) -> String {
        switch key.uppercased() {
        case "CTRL": return "Ctrl"
        case "ALT": return "Alt"
        case "SHIFT": return "Shift"
        case "WIN": return "Win"
        case "ESC": return "Esc"
        case "TAB": return "Tab"
        case "ENTER": return "Enter"
        case "SPACE": return "Space"
        case "DEL": return "Del"
        default: return key.uppercased()
        }
    }

    static func formatLegend(for keys: [String]) -> String {
        keys.map { displayLabel(for: $0) }.joined(separator: " + ")
    }

    func addShortcut(name: String, keys: [String]) {
        var normalized: [String] = []
        for raw in keys {
            let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !upper.isEmpty,
                  CommandManager.keyboardButtonMappings[upper] != nil,
                  !normalized.contains(upper) else { continue }
            normalized.append(upper)
        }
        guard !normalized.isEmpty else { return }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? Self.formatLegend(for: normalized) : trimmedName
        shortcuts.append(LumaShortcut(name: resolvedName, keys: normalized, isBuiltIn: false))
        persist()
    }

    func removeShortcut(id: UUID) {
        shortcuts.removeAll { $0.id == id }
        persist()
    }

    func resetDefaults() {
        shortcuts = Self.defaultShortcuts
        persist()
    }

    private func persist() {
        guard let encoded = try? JSONEncoder().encode(shortcuts) else { return }
        UserDefaults.standard.set(encoded, forKey: Self.storageKey)
    }
}
#endif
