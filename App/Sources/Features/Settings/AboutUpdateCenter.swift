import Foundation
import Observation

struct AboutVersion: Equatable {
    static var installed: String {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["TIEBA_DEBUG_INSTALLED_VERSION"] {
            let version = AboutVersion(override)
            if version.isNumeric { return version.rawValue }
        }
        #endif
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    let rawValue: String

    var isNumeric: Bool {
        let parts = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.allSatisfy { part in
            !part.isEmpty && part.utf8.allSatisfy { (48...57).contains($0) } && Int(part) != nil
        }
    }

    private var components: [Int] {
        rawValue.split(separator: ".").compactMap { Int($0) }
    }

    init(_ value: String) {
        rawValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
    }

    func compare(to other: AboutVersion) -> ComparisonResult {
        let left = components
        let right = other.components
        for index in 0..<max(left.count, right.count) {
            let lhs = index < left.count ? left[index] : 0
            let rhs = index < right.count ? right[index] : 0
            if lhs != rhs { return lhs < rhs ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

enum AboutInstalledBuild {
    static var current: Int {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["TIEBA_DEBUG_INSTALLED_BUILD"] {
            return parsed(override)
        }
        #endif
        return parsed(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
    }

    static func parsed(_ rawValue: String?) -> Int {
        guard let rawValue else { return 0 }
        let digits = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix { (48...57).contains($0.asciiValue ?? 0) }
        return Int(digits) ?? 0
    }
}

struct AboutRelease: Decodable, Identifiable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let downloadURL: URL
        let size: Int64?

        enum CodingKeys: String, CodingKey {
            case name
            case downloadURL = "browser_download_url"
            case size
        }
    }

    let tagName: String
    let buildNumber: Int?
    let summary: String?
    let body: String?
    let pageURL: URL
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case buildNumber = "build_number"
        case summary
        case body
        case pageURL = "html_url"
        case assets
    }

    init(
        tagName: String,
        buildNumber: Int? = nil,
        summary: String? = nil,
        body: String? = nil,
        pageURL: URL,
        assets: [Asset]
    ) {
        self.tagName = tagName
        self.buildNumber = buildNumber
        self.summary = summary
        self.body = body
        self.pageURL = pageURL
        self.assets = assets
    }

    var version: AboutVersion { AboutVersion(tagName) }
    var displayVersion: String {
        buildNumber.map { "\(version.rawValue) (\($0))" } ?? version.rawValue
    }
    var ignoredToken: String {
        "\(version.rawValue)#\(buildNumber ?? 0)"
    }
    var id: String { ignoredToken }
    var displaySummary: String {
        if let summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            return summary
        }
        return AboutReleaseSummary.make(from: body)
    }
    var fullReleaseNotes: String? {
        guard let body = body?.trimmingCharacters(in: .whitespacesAndNewlines),
              !body.isEmpty else { return nil }
        return body
    }

    func comparison(currentVersion: String, currentBuild: Int) -> ComparisonResult? {
        let current = AboutVersion(currentVersion)
        let versionComparison = version.compare(to: current)
        guard versionComparison == .orderedSame else { return versionComparison }
        guard let releaseBuild = buildNumber else { return nil }
        let installedBuild = max(currentBuild, 0)
        if releaseBuild > installedBuild { return .orderedDescending }
        if releaseBuild < installedBuild { return .orderedAscending }
        return .orderedSame
    }

    func shouldPrompt(
        currentVersion: String,
        currentBuild: Int = 0,
        ignoredVersion: String
    ) -> Bool {
        guard version.isNumeric,
              AboutVersion(currentVersion).isNumeric,
              comparison(currentVersion: currentVersion, currentBuild: currentBuild) == .orderedDescending
        else { return false }

        let ignoredParts = ignoredVersion.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let ignored = AboutVersion(String(ignoredParts.first ?? ""))
        guard ignored.isNumeric, ignored.compare(to: version) == .orderedSame else { return true }
        guard ignoredParts.count == 2, let ignoredBuild = Int(ignoredParts[1]) else { return false }
        guard let buildNumber else { return false }
        return buildNumber > ignoredBuild
    }

    var ipaAsset: Asset? {
        assets.first(where: {
            $0.name.hasPrefix("TiebaArc-") && $0.name.hasSuffix("-adhoc.ipa")
        }) ?? assets.first(where: { $0.name.lowercased().hasSuffix(".ipa") })
    }

    var ipaURL: URL? { ipaAsset?.downloadURL }

    func merged(with other: AboutRelease) -> AboutRelease {
        switch version.compare(to: other.version) {
        case .orderedDescending:
            return self
        case .orderedAscending:
            return other
        case .orderedSame:
            let firstBuild = buildNumber ?? 0
            let secondBuild = other.buildNumber ?? 0
            let preferred = firstBuild >= secondBuild ? self : other
            let fallback = firstBuild >= secondBuild ? other : self
            let hasConflictingBuilds = buildNumber != nil &&
                other.buildNumber != nil &&
                buildNumber != other.buildNumber
            // 不同构建号对应不同产物：高构建号的摘要、正文与附件只能取自同一份响应。
            // 若仍从低构建号回填，会出现「构建号是 21、却展示 20 的更新日志」，
            // 并且后续同构建号的完整响应也会因 firstBuild >= secondBuild 无法覆盖。
            let summary = hasConflictingBuilds
                ? Self.nonempty(preferred.summary)
                : Self.nonempty(preferred.summary) ?? Self.nonempty(fallback.summary)
            let body = hasConflictingBuilds
                ? Self.nonempty(preferred.body)
                : Self.nonempty(preferred.body) ?? Self.nonempty(fallback.body)
            return AboutRelease(
                tagName: preferred.tagName,
                buildNumber: [buildNumber, other.buildNumber].compactMap { $0 }.max(),
                summary: summary,
                body: body,
                pageURL: preferred.pageURL,
                assets: hasConflictingBuilds
                    ? preferred.assets
                    : Self.mergeAssets(preferred.assets, fallback.assets)
            )
        }
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func mergeAssets(_ first: [Asset], _ second: [Asset]) -> [Asset] {
        var order: [String] = []
        var assetsByName: [String: Asset] = [:]
        for asset in first + second {
            if let existing = assetsByName[asset.name] {
                if existing.size == nil, asset.size != nil {
                    assetsByName[asset.name] = asset
                }
            } else {
                order.append(asset.name)
                assetsByName[asset.name] = asset
            }
        }
        return order.compactMap { assetsByName[$0] }
    }
}

enum AboutReleaseSummary {
    static let fallback = "此版本带来了体验改进与问题修复，查看更新页面了解详情。"

    static func make(from markdown: String?) -> String {
        let body = markdown?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !body.isEmpty else { return fallback }

        let highlights = body
            .split(whereSeparator: \.isNewline)
            .compactMap { rawLine -> String? in
                var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
                if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                    line.removeFirst(2)
                }
                line = line
                    .replacingOccurrences(
                        of: #"\[([^\]]+)\]\([^)]+\)"#,
                        with: "$1",
                        options: .regularExpression
                    )
                    .replacingOccurrences(
                        of: #"\*\*|__|~~|`|(?<!\*)\*(?!\*)|(?<!_)_(?!_)"#,
                        with: "",
                        options: .regularExpression
                    )
                let cleaned = line.trimmingCharacters(in: .whitespacesAndNewlines)
                return cleaned.isEmpty ? nil : String(cleaned.prefix(180))
            }
            .prefix(2)

        let summary = highlights.joined(separator: "\n")
        return summary.isEmpty ? fallback : summary
    }
}

enum AboutUpdateEndpoints {
    static var checkURLs: [URL] { metadataURLs() }

    static func metadataURLs(cacheToken: String = currentCacheToken,
                             prioritizeAPI: Bool = false) -> [URL] {
        let mirrored = [
            URL(string: "https://fastly.jsdelivr.net/gh/Tesget512/TiebaArc@main/docs/latest-release.json")!,
            URL(string: "https://cdn.jsdelivr.net/gh/Tesget512/TiebaArc@main/docs/latest-release.json")!,
            URL(string: "https://ghfast.top/https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/latest-release.json")!,
            URL(string: "https://gh-proxy.com/https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/latest-release.json")!
        ].compactMap { url in
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            var items = components?.queryItems ?? []
            items.append(URLQueryItem(name: "cache_bust", value: cacheToken))
            components?.queryItems = items
            return components?.url
        }
        let api = URL(string: "https://api.github.com/repos/Tesget512/TiebaArc/releases/latest")!
        return prioritizeAPI ? [api] + mirrored : mirrored + [api]
    }

    private static var currentCacheToken: String {
        String(Int64(Date().timeIntervalSince1970 * 1_000))
    }

    static func downloadURLs(for release: AboutRelease) -> [URL] {
        guard let asset = release.ipaAsset else { return [] }
        let official = asset.downloadURL
        let accelerated = [
            URL(string: "https://ghfast.top/\(official.absoluteString)"),
            URL(string: "https://gh-proxy.com/\(official.absoluteString)")
        ].compactMap { $0 }
        return accelerated + [official]
    }
}

enum AutomaticUpdateCheckPolicy {
    static func shouldCheck(
        isStartupResolved: Bool = true,
        isOnboardingPresented: Bool,
        isChecking: Bool,
        didCheckThisLaunch: Bool
    ) -> Bool {
        guard isStartupResolved, !isOnboardingPresented, !isChecking else { return false }
        return !didCheckThisLaunch
    }
}

struct AutomaticUpdateCheckState: Equatable {
    private(set) var didCheckThisLaunch = false
    private(set) var isStartupResolved = false

    mutating func resolveStartup() {
        isStartupResolved = true
    }

    func shouldCheck(
        isStartupResolved: Bool? = nil,
        isOnboardingPresented: Bool,
        isChecking: Bool
    ) -> Bool {
        AutomaticUpdateCheckPolicy.shouldCheck(
            isStartupResolved: isStartupResolved ?? self.isStartupResolved,
            isOnboardingPresented: isOnboardingPresented,
            isChecking: isChecking,
            didCheckThisLaunch: didCheckThisLaunch
        )
    }

    mutating func record(success: Bool) {
        guard success else { return }
        didCheckThisLaunch = true
    }
}

enum AboutUpdatePresentation {
    static func shouldShowStatusMessage(_ message: String?, release: AboutRelease?) -> Bool {
        guard let message, !message.isEmpty else { return false }
        guard let release else { return true }
        return [release.version.rawValue, release.displayVersion].allSatisfy { version in
            let banner = "发现新版本 \(version)"
            return message != banner && !message.hasPrefix(banner + "，")
        }
    }
}

private enum AboutUpdateSource {
    static func fetch(
        endpoint: URL,
        session: URLSession,
        requestTimeout: TimeInterval
    ) async throws -> AboutRelease {
        var request = URLRequest(url: endpoint, timeoutInterval: requestTimeout)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        if endpoint.host == "api.github.com" {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("TiebaArc iOS app", forHTTPHeaderField: "User-Agent")
        }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let response = response as? HTTPURLResponse else {
            throw AboutUpdateError.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            throw AboutUpdateError.httpStatus(response.statusCode)
        }
        let result = try JSONDecoder().decode(AboutRelease.self, from: data)
        guard result.version.isNumeric, result.version.rawValue != "0" else {
            throw AboutUpdateError.invalidVersion
        }
        return result
    }
}

private enum AboutUpdateFetchEvent: Sendable {
    case success(release: AboutRelease, isAuthoritative: Bool)
    case failure(index: Int, message: String)
    case cancelled
    case graceExpired
}

private struct AboutUpdateCheckResult: Sendable {
    let release: AboutRelease?
    let failures: [String]
    let wasCancelled: Bool
}

private struct AboutUpdateCheckRunner: Sendable {
    let endpoints: [URL]
    let currentVersion: String
    let requestTimeout: TimeInterval
    let graceInterval: Duration
    let fetchRelease: @Sendable (URL, TimeInterval) async throws -> AboutRelease
    let sleeper: @Sendable (Duration) async throws -> Void

    func run() async -> AboutUpdateCheckResult {
        if Task.isCancelled {
            return AboutUpdateCheckResult(release: nil, failures: [], wasCancelled: true)
        }

        return await withTaskGroup(of: AboutUpdateFetchEvent.self) { group in
            for (index, endpoint) in endpoints.enumerated() {
                group.addTask {
                    if Task.isCancelled { return .cancelled }
                    do {
                        let release = try await self.fetchOne(endpoint)
                        return .success(
                            release: release,
                            isAuthoritative: endpoint.host == "api.github.com"
                        )
                    } catch is CancellationError {
                        return .cancelled
                    } catch {
                        return .failure(index: index, message: error.localizedDescription)
                    }
                }
            }

            var bestRelease: AboutRelease?
            var failures = Array<String?>(repeating: nil, count: endpoints.count)
            var remainingSources = endpoints.count
            var graceScheduled = false
            var stopCollecting = false
            var parentCancelled = false

            while remainingSources > 0 {
                if Task.isCancelled {
                    parentCancelled = true
                    stopCollecting = true
                    group.cancelAll()
                }
                guard let event = await group.next() else { break }
                if Task.isCancelled {
                    parentCancelled = true
                    stopCollecting = true
                    group.cancelAll()
                }

                switch event {
                case .success(let release, let isAuthoritative):
                    remainingSources -= 1
                    let selected = bestRelease?.merged(with: release) ?? release
                    bestRelease = selected
                    let apiMatchesInstalledVersion = release.version.compare(
                        to: AboutVersion(currentVersion)
                    ) == .orderedSame
                    let authoritativeEndsCollection = !apiMatchesInstalledVersion ||
                        release.buildNumber != nil
                    if isAuthoritative, authoritativeEndsCollection {
                        stopCollecting = true
                        group.cancelAll()
                    } else if !stopCollecting, !graceScheduled {
                        graceScheduled = true
                        group.addTask { [sleeper, graceInterval] in
                            do {
                                try await sleeper(graceInterval)
                            } catch {
                                return .graceExpired
                            }
                            return .graceExpired
                        }
                    }
                case .failure(let index, let message):
                    remainingSources -= 1
                    failures[index] = message
                case .cancelled:
                    remainingSources -= 1
                case .graceExpired:
                    if !stopCollecting {
                        stopCollecting = true
                        group.cancelAll()
                    }
                }

                if remainingSources == 0 {
                    group.cancelAll()
                }
            }

            if parentCancelled || Task.isCancelled {
                return AboutUpdateCheckResult(release: nil, failures: [], wasCancelled: true)
            }
            return AboutUpdateCheckResult(
                release: bestRelease,
                failures: failures.compactMap { $0 },
                wasCancelled: false
            )
        }
    }

    private func fetchOne(_ endpoint: URL) async throws -> AboutRelease {
        try await withThrowingTaskGroup(of: AboutRelease.self) { group in
            group.addTask { [fetchRelease, requestTimeout] in
                try await fetchRelease(endpoint, requestTimeout)
            }
            group.addTask { [sleeper, requestTimeout] in
                let milliseconds = max(1, Int64(requestTimeout * 1_000))
                try await sleeper(.milliseconds(milliseconds))
                throw AboutUpdateError.timedOut
            }
            defer { group.cancelAll() }
            guard let release = try await group.next() else {
                throw AboutUpdateError.timedOut
            }
            return release
        }
    }
}

enum UpdateProgress {
    static func expectedBytes(responseLength: Int64, assetSize: Int64?) -> Int64? {
        if responseLength > 0 { return responseLength }
        guard let assetSize, assetSize > 0 else { return nil }
        return assetSize
    }

    static func fraction(downloadedBytes: Int64, totalBytes: Int64?) -> Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        return min(max(Double(downloadedBytes) / Double(totalBytes), 0), 1)
    }
}

enum IPADownloadValidation {
    static func hasValidArchiveHeader(_ data: Data) -> Bool {
        data.count >= 4 && data.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04])
    }

    static func hasValidArchiveHeader(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return hasValidArchiveHeader((try? handle.read(upToCount: 4)) ?? Data())
    }
}

@MainActor
@Observable
final class AboutUpdateModel {
    private(set) var release: AboutRelease?
    private(set) var isChecking = false
    private(set) var isDownloading = false
    private(set) var statusMessage: String?
    private(set) var downloadedIPAURL: URL?
    private(set) var downloadProgress: Double?
    private(set) var downloadedBytes: Int64 = 0
    private(set) var expectedBytes: Int64?
    private(set) var shouldOfferDirectLinks = false

    private let session: URLSession
    private let requestTimeout: TimeInterval
    private let graceInterval: Duration
    private let fetchRelease: @Sendable (URL, TimeInterval) async throws -> AboutRelease
    private let sleeper: @Sendable (Duration) async throws -> Void
    private var activeTransfer: AboutDownloadTransfer?
    private var userCancelledDownload = false

    init(
        session: URLSession = .shared,
        requestTimeout: TimeInterval = 6,
        graceInterval: Duration = .milliseconds(1_750),
        fetchRelease: (@Sendable (URL, TimeInterval) async throws -> AboutRelease)? = nil,
        sleeper: (@Sendable (Duration) async throws -> Void)? = nil
    ) {
        self.session = session
        self.requestTimeout = requestTimeout
        self.graceInterval = graceInterval
        self.fetchRelease = fetchRelease ?? { endpoint, timeout in
            try await AboutUpdateSource.fetch(
                endpoint: endpoint,
                session: session,
                requestTimeout: timeout
            )
        }
        self.sleeper = sleeper ?? { duration in
            try await Task.sleep(for: duration)
        }
    }

    @discardableResult
    func check(currentVersion: String, currentBuild: Int = 0, reportsStatus: Bool = true,
               prioritizeGitHubAPI: Bool? = nil) async -> AboutRelease? {
        guard !isChecking else { return nil }
        isChecking = true
        defer { isChecking = false }

        let endpoints = AboutUpdateEndpoints.metadataURLs(
            prioritizeAPI: prioritizeGitHubAPI ?? reportsStatus
        )
        let outcome = await AboutUpdateCheckRunner(
            endpoints: endpoints,
            currentVersion: currentVersion,
            requestTimeout: requestTimeout,
            graceInterval: graceInterval,
            fetchRelease: fetchRelease,
            sleeper: sleeper
        ).run()
        guard !outcome.wasCancelled, !Task.isCancelled else { return nil }
        if let selected = outcome.release {
            release = selected
            updateStatus(
                for: selected,
                currentVersion: currentVersion,
                currentBuild: currentBuild,
                reportsStatus: reportsStatus
            )
            return selected
        }
        if reportsStatus, !Task.isCancelled {
            statusMessage = "检查更新失败：\(outcome.failures.first ?? "暂时无法连接更新服务")"
        }
        return nil
    }

    func downloadIPA() async {
        guard !isDownloading, let release, let asset = release.ipaAsset else { return }
        isDownloading = true
        userCancelledDownload = false
        shouldOfferDirectLinks = false
        downloadedIPAURL = nil
        statusMessage = nil
        resetProgress()
        defer {
            isDownloading = false
            activeTransfer = nil
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TiebaArc/Downloads", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            shouldOfferDirectLinks = true
            statusMessage = "无法准备 IPA 保存位置"
            return
        }

        for url in AboutUpdateEndpoints.downloadURLs(for: release) {
            guard !Task.isCancelled else { return }
            resetProgress()
            let transfer = AboutDownloadTransfer(assetSize: asset.size) { [weak self] bytes, total in
                guard let self else { return }
                self.downloadedBytes = bytes
                self.expectedBytes = UpdateProgress.expectedBytes(responseLength: total, assetSize: asset.size)
                self.downloadProgress = UpdateProgress.fraction(
                    downloadedBytes: bytes,
                    totalBytes: self.expectedBytes
                )
            }
            activeTransfer = transfer
            do {
                let result = try await transfer.download(from: url)
                guard IPADownloadValidation.hasValidArchiveHeader(at: result.fileURL) else {
                    try? FileManager.default.removeItem(at: result.fileURL)
                    throw AboutUpdateError.invalidIPA
                }
                let fileName = "TiebaArc-\(release.version.rawValue)-adhoc.ipa"
                let destination = directory.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: result.fileURL, to: destination)
                downloadedIPAURL = destination
                downloadedBytes = result.expectedBytes ?? downloadedBytes
                expectedBytes = result.expectedBytes ?? expectedBytes
                downloadProgress = 1
                statusMessage = "IPA 已下载，可通过分享面板交给侧载工具"
                return
            } catch {
                if Task.isCancelled || userCancelledDownload { return }
                continue
            }
        }

        shouldOfferDirectLinks = !Task.isCancelled
        if !Task.isCancelled { statusMessage = "自动下载失败，可尝试备用下载链接" }
    }

    func cancelDownload() {
        userCancelledDownload = true
        activeTransfer?.cancel()
        activeTransfer = nil
        isDownloading = false
        resetProgress()
    }

    func clearDownloadFailure() {
        shouldOfferDirectLinks = false
    }

    private func updateStatus(
        for release: AboutRelease,
        currentVersion: String,
        currentBuild: Int,
        reportsStatus: Bool
    ) {
        guard reportsStatus else { return }
        let message: String
        switch release.comparison(currentVersion: currentVersion, currentBuild: currentBuild) {
        case .orderedDescending?:
            message = "发现新版本 \(release.displayVersion)"
        case .orderedAscending?:
            message = "当前版本高于最新公开版本 (\(release.displayVersion))"
        case .orderedSame?:
            message = "当前已是最新版本 (\(currentVersion))"
        case nil:
            message = "已获取公开版本 \(release.displayVersion)，当前内部构建号未知"
        }
        statusMessage = release.ipaURL == nil ? message + "，该版本暂无 IPA 附件" : message
    }

    private func resetProgress() {
        downloadProgress = nil
        downloadedBytes = 0
        expectedBytes = nil
    }
}

private final class AboutDownloadTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    struct Result {
        let fileURL: URL
        let expectedBytes: Int64?
    }

    private let assetSize: Int64?
    private let onProgress: @MainActor @Sendable (Int64, Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var resultFileURL: URL?
    private var expectedBytes: Int64?

    init(
        assetSize: Int64?,
        onProgress: @escaping @MainActor @Sendable (Int64, Int64) -> Void
    ) {
        self.assetSize = assetSize
        self.onProgress = onProgress
    }

    func download(from url: URL) async throws -> Result {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                self.continuation = continuation
                let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
                self.session = session
                let task = session.downloadTask(with: url)
                self.task = task
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            self.cancel()
        }
    }

    func cancel() {
        lock.lock()
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite
        let assetFallback = assetSize ?? -1
        let expected = UpdateProgress.expectedBytes(responseLength: total, assetSize: assetSize) ?? assetFallback
        lock.lock()
        expectedBytes = expected > 0 ? expected : nil
        lock.unlock()
        Task { @MainActor in onProgress(totalBytesWritten, expected) }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let response = downloadTask.response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else { return }
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("TiebaArc-\(UUID().uuidString).download")
        do {
            try FileManager.default.moveItem(at: location, to: temporary)
            lock.lock()
            resultFileURL = temporary
            if expectedBytes == nil, response.expectedContentLength > 0 {
                expectedBytes = response.expectedContentLength
            }
            lock.unlock()
        } catch {
            lock.lock()
            resultFileURL = nil
            lock.unlock()
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let fileURL = resultFileURL
        let expectedBytes = self.expectedBytes
        let response = task.response as? HTTPURLResponse
        self.session = nil
        self.task = nil
        lock.unlock()

        if let error {
            if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
            continuation?.resume(throwing: error)
        } else if let response, (200..<300).contains(response.statusCode), let fileURL {
            continuation?.resume(returning: Result(fileURL: fileURL, expectedBytes: expectedBytes))
        } else {
            if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
            continuation?.resume(throwing: AboutUpdateError.downloadFailed)
        }
        session.finishTasksAndInvalidate()
    }
}

private enum AboutUpdateError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case invalidVersion
    case timedOut
    case downloadFailed
    case invalidIPA

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "更新服务返回了无效响应"
        case .httpStatus(let status): "更新服务请求失败 (HTTP \(status))"
        case .invalidVersion: "更新服务返回的版本号无效"
        case .timedOut: "更新服务请求超时"
        case .downloadFailed: "下载服务器返回了无效响应"
        case .invalidIPA: "下载文件不是有效的 IPA 安装包"
        }
    }
}
