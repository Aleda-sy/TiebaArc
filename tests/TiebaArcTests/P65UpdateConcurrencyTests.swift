import Foundation
import XCTest
@testable import TiebaArc

private actor P65FetchRecorder {
    private var requested: [String] = []
    private var cancelled: [String] = []

    func recordRequest(_ host: String) {
        requested.append(host)
    }

    func recordCancellation(_ host: String) {
        cancelled.append(host)
    }

    func requestedHosts() -> Set<String> {
        Set(requested)
    }

    func cancelledHosts() -> Set<String> {
        Set(cancelled)
    }
}

final class P65UpdateConcurrencyTests: XCTestCase {
    @MainActor
    func testNonAuthoritativeGraceWindowFindsNewerLateSource() async {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 1) { host in
            switch host {
            case "fastly.jsdelivr.net":
                return Self.release("1.1.2", summary: "旧版", size: 1)
            case "ghfast.top":
                try await Task.sleep(for: .milliseconds(120))
                return Self.release("1.1.4", summary: "新版", size: 2)
            case "api.github.com":
                try await Task.sleep(for: .seconds(5))
                throw URLError(.timedOut)
            default:
                throw URLError(.cannotConnectToHost)
            }
        }
        let clock = ContinuousClock()
        let startedAt = clock.now

        let release = await model.check(currentVersion: "1.1.3", prioritizeGitHubAPI: false)

        XCTAssertEqual(release?.version.rawValue, "1.1.4")
        XCTAssertLessThan(startedAt.duration(to: clock.now), .seconds(1))
        let cancelled = await recorder.cancelledHosts()
        XCTAssertTrue(cancelled.contains("api.github.com"))
    }

    @MainActor
    func testAuthoritativeAPIWinsTieAndPreservesManifestMetadata() async {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 1) { host in
            switch host {
            case "ghfast.top":
                try await Task.sleep(for: .milliseconds(50))
                return Self.release("1.1.4", summary: "manifest 摘要", size: nil)
            case "api.github.com":
                try await Task.sleep(for: .milliseconds(120))
                return Self.release("1.1.4", summary: nil, size: 12_345)
            case "fastly.jsdelivr.net", "gh-proxy.com":
                try await Task.sleep(for: .seconds(5))
                throw URLError(.timedOut)
            default:
                throw URLError(.cannotConnectToHost)
            }
        }
        let clock = ContinuousClock()
        let startedAt = clock.now

        let release = await model.check(currentVersion: "1.1.3", prioritizeGitHubAPI: false)

        XCTAssertEqual(release?.version.rawValue, "1.1.4")
        XCTAssertEqual(release?.summary, "manifest 摘要")
        XCTAssertEqual(release?.ipaAsset?.size, 12_345)
        XCTAssertLessThan(startedAt.duration(to: clock.now), .seconds(1))
        let cancelled = await recorder.cancelledHosts()
        XCTAssertTrue(cancelled.contains("fastly.jsdelivr.net"))
        XCTAssertTrue(cancelled.contains("gh-proxy.com"))
    }

    @MainActor
    func testAuthoritativeAPIWaitsForManifestBuildNumber() async {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 1) { host in
            switch host {
            case "ghfast.top":
                try await Task.sleep(for: .milliseconds(150))
                return Self.release("1.1.4", summary: "Hotfix", size: 10, buildNumber: 10)
            case "api.github.com":
                try await Task.sleep(for: .milliseconds(50))
                return Self.release("1.1.4", summary: nil, size: nil, buildNumber: nil)
            default:
                throw URLError(.cannotConnectToHost)
            }
        }

        let release = await model.check(
            currentVersion: "1.1.4",
            currentBuild: 9,
            prioritizeGitHubAPI: false
        )

        XCTAssertEqual(release?.buildNumber, 10)
        XCTAssertEqual(release?.summary, "Hotfix")
    }

    @MainActor
    func testAuthoritativeSameVersionWithoutBuildWaitsForHighestManifestBuild() async {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 1) { host in
            switch host {
            case "fastly.jsdelivr.net":
                try await Task.sleep(for: .milliseconds(30))
                return Self.release("1.1.5", summary: "build 10", size: 10, buildNumber: 10)
            case "api.github.com":
                try await Task.sleep(for: .milliseconds(100))
                return Self.release("1.1.5", summary: nil, size: 12_345, buildNumber: nil)
            case "cdn.jsdelivr.net":
                try await Task.sleep(for: .milliseconds(250))
                return Self.release("1.1.5", summary: "build 11", size: 11, buildNumber: 11)
            default:
                throw URLError(.cannotConnectToHost)
            }
        }

        let release = await model.check(
            currentVersion: "1.1.5",
            currentBuild: 9,
            prioritizeGitHubAPI: false
        )

        XCTAssertEqual(release?.buildNumber, 11)
    }

    @MainActor
    func testAuthoritativeAPIReturnsHighestAlreadyReceivedAndCancelsSlowSources() async {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 1) { host in
            switch host {
            case "fastly.jsdelivr.net":
                return Self.release("1.1.5", summary: "已收到的新版", size: 5)
            case "api.github.com":
                try await Task.sleep(for: .milliseconds(100))
                return Self.release("1.1.4", summary: "API", size: 4)
            case "ghfast.top", "gh-proxy.com":
                try await Task.sleep(for: .seconds(5))
                throw URLError(.timedOut)
            default:
                throw URLError(.cannotConnectToHost)
            }
        }
        let clock = ContinuousClock()
        let startedAt = clock.now

        let release = await model.check(currentVersion: "1.1.3", prioritizeGitHubAPI: false)

        XCTAssertEqual(release?.version.rawValue, "1.1.5")
        XCTAssertEqual(release?.summary, "已收到的新版")
        XCTAssertLessThan(startedAt.duration(to: clock.now), .seconds(1))
    }

    @MainActor
    func testAllSourcesFailQuicklyAndDoNotMarkLaunchChecked() async {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 1) { _ in
            throw URLError(.cannotConnectToHost)
        }
        let clock = ContinuousClock()
        let startedAt = clock.now

        let release = await model.check(currentVersion: "1.1.3", prioritizeGitHubAPI: false)

        XCTAssertNil(release)
        XCTAssertLessThan(startedAt.duration(to: clock.now), .seconds(1))
        var state = AutomaticUpdateCheckState()
        state.resolveStartup()
        state.record(success: release != nil)
        XCTAssertTrue(state.shouldCheck(isOnboardingPresented: false, isChecking: false))
    }

    @MainActor
    func testPerSourceTimeoutReturnsNilWithoutWaitingForTestRunnerTimeout() async {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 0.15) { _ in
            try await Task.sleep(for: .seconds(5))
            throw URLError(.timedOut)
        }
        let clock = ContinuousClock()
        let startedAt = clock.now

        let release = await model.check(currentVersion: "1.1.3", prioritizeGitHubAPI: false)

        XCTAssertNil(release)
        XCTAssertLessThan(startedAt.duration(to: clock.now), .seconds(1))
    }

    @MainActor
    func testCancelledCheckReturnsNilWithoutFailureStatus() async throws {
        let recorder = P65FetchRecorder()
        let model = makeModel(recorder: recorder, graceInterval: .milliseconds(500), requestTimeout: 2) { _ in
            try await Task.sleep(for: .seconds(5))
            throw URLError(.timedOut)
        }

        let task = Task { @MainActor in
            await model.check(currentVersion: "1.1.3", prioritizeGitHubAPI: false)
        }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        let release = await task.value

        XCTAssertNil(release)
        XCTAssertNil(model.statusMessage)
    }

    @MainActor
    private func makeModel(
        recorder: P65FetchRecorder,
        graceInterval: Duration,
        requestTimeout: TimeInterval,
        handler: @escaping @Sendable (String) async throws -> AboutRelease
    ) -> AboutUpdateModel {
        AboutUpdateModel(
            requestTimeout: requestTimeout,
            graceInterval: graceInterval,
            fetchRelease: { endpoint, _ in
                guard let host = endpoint.host else { throw URLError(.badURL) }
                await recorder.recordRequest(host)
                do {
                    return try await handler(host)
                } catch {
                    await recorder.recordCancellation(host)
                    throw error
                }
            }
        )
    }

    private nonisolated static func release(
        _ version: String,
        summary: String?,
        size: Int64?,
        buildNumber: Int? = nil
    ) -> AboutRelease {
        AboutRelease(
            tagName: version,
            buildNumber: buildNumber,
            summary: summary,
            body: "完整更新日志",
            pageURL: URL(string: "https://example.com/\(version)")!,
            assets: [
                .init(
                    name: "TiebaArc-\(version)-adhoc.ipa",
                    downloadURL: URL(string: "https://example.com/\(version).ipa")!,
                    size: size
                )
            ]
        )
    }
}
