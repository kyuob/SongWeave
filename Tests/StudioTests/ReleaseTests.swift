import Foundation
import Testing

@testable import AceStudio

struct ReleaseTests {
    private static func requireUpdate(_ value: Bool) throws {
        guard value else { throw UpdateProblem.rejected }
    }
    @Test static func verifyUpdate() throws {
        let disk = "https://github.com/kyuob/SongWeave/releases/download/v1.10.1/SongWeave-1.10.1-arm64.dmg"
        func response(_ tag: String, state: String = "uploaded", draft: Bool = false,
                      preview: Bool = false, url: String? = nil) throws -> ReleaseStatus {
            let asset: [String: Any] = ["name": ReleaseStatus.product + "-1.10.1-arm64.dmg",
                                       "state": state, "size": 100, "browser_download_url": url ?? disk]
            let json = try JSONSerialization.data(withJSONObject: [
                "tag_name": tag, "draft": draft, "prerelease": preview, "assets": [asset]
            ])
            return ReleaseStatus.parse(json, installed: "1.9.12")
        }
        try requireUpdate(ReleaseStatus.disk("v1.10.1")?.absoluteString == disk)
        try requireUpdate(ReleaseStatus.archive("v1.10.1")?.absoluteString == String(disk.dropLast(3)) + "zip")
        try requireUpdate(try response("v1.10.1") == .newer("v1.10.1", hasDisk: true))
        try requireUpdate(try response("v1.10.1", url: "https://example.invalid/") == .newer("v1.10.1"))
        try requireUpdate(try response("v1.10.1", state: "open") == .newer("v1.10.1"))
        try requireUpdate(try response("v1.10.1", preview: true) == .unavailable)
        try requireUpdate(try response("v1.10.1", draft: true) == .unavailable)
        try requireUpdate(try response("v1.9.12") == .current)
        try requireUpdate(try response("v1.8.99") == .current)
        for tag in ["v01.10.1", "v1.10.1\n", "v1.10.1-beta", "v1.2", "v1.2.3/other", "10.0.0", "v9999999.1.1"] {
            try requireUpdate(try response(tag) == .unavailable)
        }
        try requireUpdate(ReleaseStatus.parse(Data(), installed: "1.0.0") == .unavailable)
        let bytes = Data("abc".utf8)
        try Release.validate(bytes, digest: "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        try requireUpdate((try? Release.validate(bytes, digest: "sha256:wrong")) == nil)
        print("PASS update metadata, stable versions, official DMG, ZIP URL and digest")
    }

    @Test @MainActor static func verifyUpdateChoices() async throws {
        let suite = "local.\(ReleaseStatus.product).tests." + UUID().uuidString
        guard let prefs = UserDefaults(suiteName: suite) else { throw UpdateProblem.rejected }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            prefs.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        var prompts = 0, restarts = 0
        var installed = [Bool]()
        func launch(_ tag: String = "v2.0.0", background: Bool = true, idle: Bool = true) async throws -> Updates {
            guard let asset = ReleaseStatus.archive(tag) else { throw UpdateProblem.rejected }
            let data = try JSONSerialization.data(withJSONObject: [
                "tag_name": tag, "draft": false, "prerelease": false, "body": "- **Update**",
                "assets": [["name": asset.lastPathComponent, "size": 42, "state": "uploaded",
                            "browser_download_url": asset.absoluteString,
                            "digest": "sha256:" + String(repeating: "a", count: 64)]]
            ])
            let updates = Updates(defaults: prefs, installed: "1.0.0", locationOK: { true },
                                  response: { data }, download: { _ in
                let folder = root.appendingPathComponent("update/" + ReleaseStatus.product + ".app")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return folder
            }, install: { _, _, restart in installed.append(restart) })
            updates.mayRestart = { _ in idle }
            updates.present = { prompts += 1 }
            updates.terminate = { restarts += 1 }
            if background { updates.configure() } else { updates.check() }
            try await waitForUpdate(updates)
            return updates
        }
        let korean = ReleaseNote.parse("**업데이트 확인…**을 선택하세요.", korean: true)
        try requireUpdate(korean.first?.text == "업데이트 확인…을 선택하세요.")
        let first = try await launch()
        try requireUpdate(prompts == 1 && first.notes.first?.text == "Update" && first.canUpdate)
        first.skip()
        let skipped = try await launch()
        try requireUpdate(prompts == 1 && !skipped.canUpdate)
        let manual = try await launch(background: false)
        try requireUpdate(manual.canUpdate)
        let newer = try await launch("v2.1.0")
        try requireUpdate(prompts == 2)
        newer.setEnabled(true)
        newer.remindLater()
        try requireUpdate(newer.finishQuit() && installed.isEmpty)
        let reminded = try await launch("v2.1.0")
        try requireUpdate(prompts == 3 && restarts == 0)
        reminded.installNow()
        try await waitForUpdate(reminded)
        try requireUpdate(restarts == 1 && reminded.finishQuit() && installed == [true])
        let automatic = try await launch("v2.2.0")
        try requireUpdate(prompts == 3 && restarts == 2 && automatic.finishQuit() && installed == [true, true])
        let active = try await launch("v2.3.0", idle: false)
        try requireUpdate(active.ready && restarts == 2 && installed.count == 2)
        active.setEnabled(false)
        try requireUpdate(active.finishQuit() && installed.count == 2)
        let cancelled = try await launch("v2.3.0")
        cancelled.installNow()
        try await waitForUpdate(cancelled)
        try requireUpdate(restarts == 3 && cancelled.phase == .restarting)
        cancelled.restartCancelled()
        try requireUpdate(cancelled.ready && cancelled.canUpdate)
        cancelled.remindLater()
        try requireUpdate(cancelled.finishQuit() && installed.count == 2)
        print("PASS release notes, skip, reminder, manual and automatic update")
    }

    @MainActor private static func waitForUpdate(_ updates: Updates) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while updates.phase == .checking || updates.phase == .downloading {
            guard ContinuousClock.now < deadline else { throw UpdateProblem.rejected }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

@MainActor @Test func updatePreservesSongDraftAndPlayback() {
    let studio = Studio(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    #expect(studio.canRestartForUpdate(automatic: true))
    studio.playing = true
    #expect(!studio.canRestartForUpdate(automatic: false))
    studio.playing = false
    studio.activity = "생성 중"
    #expect(!studio.canRestartForUpdate(automatic: false))
    studio.activity = ""
    studio.song.lyrics += "수정"
    #expect(studio.hasUpdateDraft && !studio.canRestartForUpdate(automatic: true))
    studio.compose(.sample)
    #expect(studio.hasUpdateDraft && !studio.canRestartForUpdate(automatic: true))
}
