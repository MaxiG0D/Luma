//
//  LumaLaunchStatusClient.swift
//  Luma
//

#if !os(tvOS)
import CoreGraphics
import Foundation
import ImageIO
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct LumaLaunchBlocker: Decodable, Equatable {
    let title: String?
    let exe: String?
    let classification: String?
    let reason: String?
}

struct LumaLaunchStatus: Decodable, Equatable {
    let version: Int?
    let state: String
    let stage: String?
    let appId: Int?
    let appUuid: String?
    let appName: String?
    let trackable: Bool?
    let usesPlaynite: Bool?
    let fullscreen: Bool?
    let matchesApp: Bool?
    let matchingWindowSeen: Bool?
    let elapsedMs: Int?
    let blocker: LumaLaunchBlocker?

    enum CodingKeys: String, CodingKey {
        case version
        case state
        case stage
        case appId = "app_id"
        case appUuid = "app_uuid"
        case appName = "app_name"
        case trackable
        case usesPlaynite = "uses_playnite"
        case fullscreen
        case matchesApp = "matches_app"
        case matchingWindowSeen = "matching_window_seen"
        case elapsedMs = "elapsed_ms"
        case blocker
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = (try? container.decodeIfPresent(Int.self, forKey: .version)) ?? nil
        self.state = try container.decode(String.self, forKey: .state)
        self.stage = (try? container.decodeIfPresent(String.self, forKey: .stage)) ?? nil
        if let intId = try? container.decodeIfPresent(Int.self, forKey: .appId) {
            self.appId = intId
        } else if let strId = try? container.decodeIfPresent(String.self, forKey: .appId) {
            self.appId = Int(strId)
        } else {
            self.appId = nil
        }
        self.appUuid = (try? container.decodeIfPresent(String.self, forKey: .appUuid)) ?? nil
        self.appName = (try? container.decodeIfPresent(String.self, forKey: .appName)) ?? nil
        self.trackable = (try? container.decodeIfPresent(Bool.self, forKey: .trackable)) ?? nil
        self.usesPlaynite = (try? container.decodeIfPresent(Bool.self, forKey: .usesPlaynite)) ?? nil
        self.fullscreen = (try? container.decodeIfPresent(Bool.self, forKey: .fullscreen)) ?? nil
        self.matchesApp = (try? container.decodeIfPresent(Bool.self, forKey: .matchesApp)) ?? nil
        self.matchingWindowSeen = (try? container.decodeIfPresent(Bool.self, forKey: .matchingWindowSeen)) ?? nil
        if let intElapsed = try? container.decodeIfPresent(Int.self, forKey: .elapsedMs) {
            self.elapsedMs = intElapsed
        } else if let doubleElapsed = try? container.decodeIfPresent(Double.self, forKey: .elapsedMs) {
            self.elapsedMs = Int(doubleElapsed)
        } else {
            self.elapsedMs = nil
        }
        self.blocker = (try? container.decodeIfPresent(LumaLaunchBlocker.self, forKey: .blocker)) ?? nil
    }
}

enum LumaLaunchPollResult: Equatable {
    case status(LumaLaunchStatus)
    case unsupported
    case transientError
}

/// Reuses `HttpManager`'s paired mTLS client certificate, server certificate pinning,
/// IPv6 formatting, EasyTier port mapping, and redirect policy over a reusable `URLSession`.
private final class LumaLaunchHTTPSession: HttpManager, @unchecked Sendable {
    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 4
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    @discardableResult
    func dataTask(
        path: String,
        queryItems: [URLQueryItem],
        timeout: TimeInterval,
        completion: @escaping (Data?, HTTPURLResponse?, Error?) -> Void
    ) -> URLSessionDataTask? {
        let intTimeout = Int32(max(1, Int(ceil(timeout))))
        guard let baseRequest = makeHTTPSRequest(path: path, queryItems: queryItems, timeout: intTimeout) else {
            completion(nil, nil, NSError(domain: "LumaLaunchStatus", code: Int(EHOSTDOWN), userInfo: [
                NSLocalizedDescriptionKey: "Host HTTPS endpoint unavailable"
            ]))
            return nil
        }

        let mutable = (baseRequest as NSURLRequest).mutableCopy() as? NSMutableURLRequest ?? NSMutableURLRequest(url: baseRequest.url!)
        mutable.timeoutInterval = timeout
        mutable.cachePolicy = .reloadIgnoringLocalCacheData

        let task = urlSession.dataTask(with: mutable as URLRequest) { data, response, error in
            completion(data, response as? HTTPURLResponse, error)
        }
        task.resume()
        return task
    }

    func invalidate() {
        cancelRequests()
        urlSession.invalidateAndCancel()
    }
}

/// Paired Vibepollo HTTPS client for widescreen hero backdrops (`/api/app-backdrop`)
/// and live launch progress polling (`/api/launch-status`).
final class LumaLaunchStatusClient {
    private static let maxBackdropBytes = 25 * 1024 * 1024
    private static let maxBackdropPixelSize = 2560
    private static let missingBackdropTTL: TimeInterval = 60.0

    private static let memoryCache: NSCache<NSString, LumaPlatformImage> = {
        let cache = NSCache<NSString, LumaPlatformImage>()
        cache.countLimit = 24
        return cache
    }()

    private static let missingLock = NSLock()
    private static var missingBackdropExpiry: [String: Date] = [:]

    private let hostUUID: String
    private let httpSession: LumaLaunchHTTPSession
    private let workQueue = DispatchQueue(label: "com.max.luma.launchStatus", qos: .userInitiated)

    private var backdropTask: URLSessionDataTask?
    private var pollTask: URLSessionDataTask?
    private var pollWorkItem: DispatchWorkItem?
    private var pollGeneration: UInt64 = 0
    private var isInvalidated = false

    init?(
        hostAddress: String,
        httpsPort: UInt16,
        serverCert: Data?,
        hostUUID: String,
        requiresPinnedServer: Bool = false
    ) {
        guard !hostAddress.isEmpty,
              let session = LumaLaunchHTTPSession(address: hostAddress, httpsPort: httpsPort, serverCert: serverCert) else {
            return nil
        }
        session.requiresPinnedServer = requiresPinnedServer
        self.hostUUID = hostUUID
        self.httpSession = session
    }

    convenience init?(host: TemporaryHost) {
        guard let address = host.activeAddress ?? host.localAddress ?? host.address, !address.isEmpty else {
            return nil
        }
        self.init(
            hostAddress: address,
            httpsPort: host.httpsPort,
            serverCert: host.serverCert,
            hostUUID: host.uuid,
            requiresPinnedServer: host.usesUSBStreamTunnel
        )
    }

    convenience init?(streamConfig: StreamConfiguration) {
        guard let address = streamConfig.host, !address.isEmpty else {
            return nil
        }
        let requiresPinned = streamConfig.usesUSBStreamTunnel || !(streamConfig.easyTierEndpoint?.isEmpty ?? true)
        self.init(
            hostAddress: address,
            httpsPort: streamConfig.httpsPort,
            serverCert: streamConfig.serverCert,
            hostUUID: streamConfig.hostUUID ?? "",
            requiresPinnedServer: requiresPinned
        )
    }

    deinit {
        pollWorkItem?.cancel()
        pollTask?.cancel()
        backdropTask?.cancel()
        httpSession.invalidate()
    }

    // MARK: - Backdrop Cache Helpers

    private static func cacheKey(hostUUID: String, appID: String) -> String {
        "\(hostUUID)/\(appID)"
    }

    static func backdropDiskURL(hostUUID: String, appID: String) -> URL? {
        guard !hostUUID.isEmpty, !appID.isEmpty,
              let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let safeHost = sanitizePathComponent(hostUUID)
        let safeApp = sanitizePathComponent(appID)
        return cachesDir
            .appendingPathComponent(safeHost, isDirectory: true)
            .appendingPathComponent("\(safeApp)_backdrop.img", isDirectory: false)
    }

    private static func sanitizePathComponent(_ value: String) -> String {
        value.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "..", with: "_")
    }

    /// Synchronous lookup from memory cache, falling back to a quick disk read for 0ms splash display.
    static func cachedBackdrop(hostUUID: String, appID: String) -> LumaPlatformImage? {
        guard !hostUUID.isEmpty, !appID.isEmpty else { return nil }
        let key = cacheKey(hostUUID: hostUUID, appID: appID)
        if let image = memoryCache.object(forKey: key as NSString) {
            return image
        }
        guard let diskURL = backdropDiskURL(hostUUID: hostUUID, appID: appID),
              let data = try? Data(contentsOf: diskURL, options: .mappedIfSafe),
              let image = decodeBackdropImage(from: data) else {
            return nil
        }
        memoryCache.setObject(image, forKey: key as NSString)
        return image
    }

    /// Fast memory-only check (guaranteed non-blocking on main thread).
    static func memoryCachedBackdrop(hostUUID: String, appID: String) -> LumaPlatformImage? {
        guard !hostUUID.isEmpty, !appID.isEmpty else { return nil }
        return memoryCache.object(forKey: cacheKey(hostUUID: hostUUID, appID: appID) as NSString)
    }

    private static func isMarkedMissing(key: String) -> Bool {
        let now = Date()
        missingLock.lock()
        defer { missingLock.unlock() }
        guard let expiry = missingBackdropExpiry[key] else {
            return false
        }
        if now >= expiry {
            missingBackdropExpiry.removeValue(forKey: key)
            return false
        }
        return true
    }

    private static func markMissing(key: String) {
        let expiry = Date().addingTimeInterval(missingBackdropTTL)
        missingLock.lock()
        missingBackdropExpiry[key] = expiry
        missingLock.unlock()
    }

    private static func clearMissing(key: String) {
        missingLock.lock()
        missingBackdropExpiry.removeValue(forKey: key)
        missingLock.unlock()
    }

    // MARK: - Backdrop Fetch

    func fetchBackdrop(appID: String, completion: @escaping (LumaPlatformImage?) -> Void) {
        guard !appID.isEmpty else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        let key = Self.cacheKey(hostUUID: hostUUID, appID: appID)
        if let cached = Self.memoryCache.object(forKey: key as NSString) {
            DispatchQueue.main.async { completion(cached) }
            return
        }

        if Self.isMarkedMissing(key: key) {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        let hostUUID = self.hostUUID
        workQueue.async { [weak self] in
            guard let self, !self.isInvalidated else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            // Check disk cache off the main thread before hitting the network.
            if let diskURL = Self.backdropDiskURL(hostUUID: hostUUID, appID: appID),
               let data = try? Data(contentsOf: diskURL, options: .mappedIfSafe),
               let image = Self.decodeBackdropImage(from: data) {
                Self.memoryCache.setObject(image, forKey: key as NSString)
                DispatchQueue.main.async { completion(image) }
                return
            }

            self.backdropTask?.cancel()
            self.backdropTask = self.httpSession.dataTask(
                path: "/api/app-backdrop",
                queryItems: [URLQueryItem(name: "appid", value: appID)],
                timeout: 6.0
            ) { [weak self] data, httpResponse, error in
                guard let self else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }

                if let httpResponse, httpResponse.statusCode == 404 {
                    Self.markMissing(key: key)
                    DispatchQueue.main.async { completion(nil) }
                    return
                }

                guard error == nil,
                      let httpResponse,
                      httpResponse.statusCode == 200,
                      let data,
                      !data.isEmpty,
                      data.count <= Self.maxBackdropBytes,
                      let image = Self.decodeBackdropImage(from: data) else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }

                Self.clearMissing(key: key)
                Self.memoryCache.setObject(image, forKey: key as NSString)
                if let diskURL = Self.backdropDiskURL(hostUUID: hostUUID, appID: appID) {
                    let dir = diskURL.deletingLastPathComponent()
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? data.write(to: diskURL, options: .atomic)
                }

                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.isInvalidated else { return }
                    completion(image)
                }
            }
        }
    }

    // MARK: - Launch Status Polling

    func startPolling(
        appID: String,
        interval: TimeInterval = 0.3,
        requestTimeout: TimeInterval = 1.5,
        onResult: @escaping (LumaLaunchPollResult) -> Void
    ) {
        workQueue.async { [weak self] in
            guard let self, !self.isInvalidated else { return }
            self.pollGeneration &+= 1
            let generation = self.pollGeneration
            self.pollWorkItem?.cancel()
            self.pollWorkItem = nil
            self.pollTask?.cancel()
            self.pollTask = nil

            self.performPoll(
                appID: appID,
                interval: interval,
                requestTimeout: requestTimeout,
                generation: generation,
                onResult: onResult
            )
        }
    }

    func stopPolling() {
        workQueue.async { [weak self] in
            guard let self else { return }
            self.pollGeneration &+= 1
            self.pollWorkItem?.cancel()
            self.pollWorkItem = nil
            self.pollTask?.cancel()
            self.pollTask = nil
        }
    }

    func invalidate() {
        workQueue.async { [weak self] in
            guard let self, !self.isInvalidated else { return }
            self.isInvalidated = true
            self.pollGeneration &+= 1
            self.pollWorkItem?.cancel()
            self.pollWorkItem = nil
            self.pollTask?.cancel()
            self.pollTask = nil
            self.backdropTask?.cancel()
            self.backdropTask = nil
            self.httpSession.invalidate()
        }
    }

    private func performPoll(
        appID: String,
        interval: TimeInterval,
        requestTimeout: TimeInterval,
        generation: UInt64,
        onResult: @escaping (LumaLaunchPollResult) -> Void
    ) {
        guard !isInvalidated, pollGeneration == generation else { return }

        let startTime = Date()
        let queryItems = appID.isEmpty ? [] : [URLQueryItem(name: "appid", value: appID)]

        pollTask = httpSession.dataTask(
            path: "/api/launch-status",
            queryItems: queryItems,
            timeout: requestTimeout
        ) { [weak self] data, httpResponse, error in
            guard let self else { return }

            let result: LumaLaunchPollResult
            if let httpResponse {
                switch httpResponse.statusCode {
                case 200:
                    if let data, let decoded = try? JSONDecoder().decode(LumaLaunchStatus.self, from: data) {
                        result = .status(decoded)
                    } else {
                        result = .transientError
                    }
                case 404, 405, 501:
                    result = .unsupported
                default:
                    result = .transientError
                }
            } else if error != nil {
                result = .transientError
            } else {
                result = .transientError
            }

            self.workQueue.async { [weak self] in
                guard let self, !self.isInvalidated, self.pollGeneration == generation else { return }
                self.pollTask = nil

                DispatchQueue.main.async {
                    onResult(result)
                }

                // Stop automatically if endpoint is unsupported; otherwise schedule next poll.
                guard result != .unsupported else { return }

                let elapsed = Date().timeIntervalSince(startTime)
                let delay = max(0.05, interval - elapsed)
                let nextWork = DispatchWorkItem { [weak self] in
                    self?.performPoll(
                        appID: appID,
                        interval: interval,
                        requestTimeout: requestTimeout,
                        generation: generation,
                        onResult: onResult
                    )
                }
                self.pollWorkItem = nextWork
                self.workQueue.asyncAfter(deadline: .now() + delay, execute: nextWork)
            }
        }
    }

    // MARK: - Image Decoding

    private static func decodeBackdropImage(from data: Data) -> LumaPlatformImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxBackdropPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              cgImage.width > 0, cgImage.height > 0 else {
            return nil
        }
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage)
        #elseif canImport(AppKit)
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #endif
    }
}
#endif
