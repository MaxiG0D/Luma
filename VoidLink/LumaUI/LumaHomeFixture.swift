//
//  LumaHomeFixture.swift
//  Luma
//

#if DEBUG && !os(tvOS)
import Foundation

/// Debug-only stand-in for a PC, so the library can be checked without one. Never contacts a host.
/// Launch with `LUMA_FIXTURE=/path/to/fixture.json`:
/// `{"name": "PC", "uuid": "…", "state": "paired|unpaired|offline|searching", "running": "id", "apps": [{"id": "1", "name": "Desktop"}]}`
/// Covers are read from the normal cache folder for that uuid.
final class LumaHomeFixture: LumaHostControlling {
    static let active = ProcessInfo.processInfo.environment["LUMA_FIXTURE"].flatMap(LumaHomeFixture.init(path:))

    private struct Contents: Decodable {
        struct Entry: Decodable {
            let id: String
            let name: String
        }

        let name: String
        let uuid: String
        let state: String
        let running: String?
        let apps: [Entry]
    }

    private let host: TemporaryHost
    /// Set where a launch should run for real, against a host that never answers.
    var onLaunch: ((TemporaryApp) -> Void)?

    private init?(path: String) {
        guard let data = FileManager.default.contents(atPath: path),
              let contents = try? JSONDecoder().decode(Contents.self, from: data) else { return nil }
        let host = TemporaryHost()
        host.name = contents.name
        host.uuid = contents.uuid
        host.currentGame = contents.running ?? "0"
        // Reserved for documentation (RFC 5737): no machine ever answers here.
        host.address = (ProcessInfo.processInfo.environment["LUMA_FIXTURE_HOST"] ?? "192.0.2.1:47989")
        host.localAddress = host.address
        host.activeAddress = host.address
        host.pairState = contents.state == "unpaired" ? .unpaired : .paired
        switch contents.state {
        case "offline": host.state = .offline
        case "searching": host.state = .unknown
        default: host.state = .online
        }
        host.appList = Set(contents.apps.map { entry -> TemporaryApp in
            let app = TemporaryApp()
            app.id = entry.id
            app.name = entry.name
            app.host = host
            return app
        })
        self.host = host
    }

    func lumaHostsSnapshot() -> [TemporaryHost]! { [host] }
    func lumaDetectedUSBHostCount() -> Int { 0 }
    func lumaBoxArt(for app: TemporaryApp) -> LumaPlatformImage? { AppAssetManager.loadBoxArt(for: app) }
    func lumaLaunchOrSelect(_ app: TemporaryApp) {
        NSLog("LumaFixture launch %@", app.name ?? "")
        onLaunch?(app)
    }
    func lumaQuitRunningApp(for host: TemporaryHost) { NSLog("LumaFixture quit") }
    func lumaRefreshApps(for host: TemporaryHost) {}
    func lumaPairHost(_ host: TemporaryHost) {}
    func lumaWake(_ host: TemporaryHost) {}
    func lumaOpenHostSettings(_ host: TemporaryHost) {}
    func lumaShowHostContextMenu(_ host: TemporaryHost) {}
    func lumaShowAppContextMenu(_ app: TemporaryApp) {}
    func lumaAddHost() {}
    func lumaShowUSBHosts() {}
    func lumaShowHelp() {}
    func openLumaSettings() {}
}
#endif
