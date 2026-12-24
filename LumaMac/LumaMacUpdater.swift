//
//  LumaMacUpdater.swift
//  Luma macOS
//

import Combine
import Sparkle
import SwiftUI

/// Luma's automatic updates on macOS via Sparkle.
/// Reads `SUFeedURL` and `SUPublicEDKey` from `Info.plist`.
@MainActor
final class LumaMacUpdater: ObservableObject {
    @Published private(set) var canCheck = false
    private let controller: SPUStandardUpdaterController

    init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        let feedURL = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let configured = !key.isEmpty && !feedURL.isEmpty
        controller = SPUStandardUpdaterController(
            startingUpdater: configured,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }

    func check() {
        controller.checkForUpdates(nil)
    }
}

struct LumaUpdateCommands: Commands {
    @ObservedObject var updater: LumaMacUpdater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…", action: updater.check)
                .disabled(!updater.canCheck)
        }
    }
}
