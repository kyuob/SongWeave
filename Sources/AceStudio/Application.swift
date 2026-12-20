import AVFoundation
import AppKit
import KyuobAudio
import SwiftUI

enum AppIdentity {
  static var name: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "SongWeave"
  }
}

@main @MainActor final class Application: NSObject, NSApplicationDelegate {
  var window: NSWindow!
  var studio: Studio!
  var closing: UUID?
  static func main() {
    umask(0o077)
    let app = NSApplication.shared
    let delegate = Application()
    app.delegate = delegate
    app.setActivationPolicy(
      CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "--smoke"
        ? .accessory : .regular)
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let args = CommandLine.arguments
    if args.count == 3, args[1] == "--smoke" {
      let dest = URL(fileURLWithPath: args[2], isDirectory: true)
      Task {
        do {
          try await smoke(dest)
          exit(0)
        } catch {
          FileHandle.standardError.write(
            Data("Smoke failed \(error) \(studio?.notice ?? "")\n".utf8))
          exit(1)
        }
      }
      return
    }
    studio = Studio()
    setupMenu()
    makeWindow()
    window.center()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    if !studio.ready && studio.entries.isEmpty { studio.showSetup = true }
    Updates.shared.mayRestart = { [weak self] automatic in
      guard let self, self.closing == nil, self.window.attachedSheet == nil,
        NSApp.modalWindow == nil else { return false }
      return self.studio.canRestartForUpdate(automatic: automatic)
    }
    Updates.shared.configure()
  }
  @objc private func openUpdates() { UpdateWindow.shared.open() }
  @objc private func openSetup() {
    guard !studio.busy, window.attachedSheet == nil else { return }
    studio.showSetup = true
  }
  func setupMenu() {
    let menu = NSMenu()
    let app = NSMenu()
    menu.addItem(withTitle: AppIdentity.name, action: nil, keyEquivalent: "").submenu = app
    app.addItem(withTitle: updateText("업데이트 확인…", "Check for Updates…"), action: #selector(openUpdates), keyEquivalent: "").target = self
    app.addItem(withTitle: "설정…", action: #selector(openSetup), keyEquivalent: ",").target = self
    app.addItem(.separator())
    app.addItem(
      withTitle: "\(AppIdentity.name) 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = NSMenu(title: "편집")
    menu.addItem(withTitle: "편집", action: nil, keyEquivalent: "").submenu = edit
    for (label, action, key) in [
      ("실행 취소", "undo:", "z"), ("다시 실행", "redo:", "Z"), ("오려두기", "cut:", "x"), ("복사", "copy:", "c"),
      ("붙여넣기", "paste:", "v"), ("전체 선택", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: label, action: Selector(action), keyEquivalent: key)
    }
    NSApp.mainMenu = menu
  }
  func makeWindow() {
    let r = NSRect(x: 0, y: 0, width: 1170, height: 780)
    let w = NSWindow(
      contentRect: r, styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered, defer: false)
    w.title = AppIdentity.name
    w.appearance = NSAppearance(named: .darkAqua)
    w.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: StudioView(s: studio))
    host.sizingOptions = []
    host.frame = r
    w.contentView = host
    w.contentMinSize = NSSize(width: 1090, height: 740)
    window = w
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    let updates = Updates.shared
    if updates.phase == .restarting {
      guard updates.mayRestart(updates.automaticInstall) else {
        updates.restartCancelled()
        return .terminateCancel
      }
      if studio.hasUpdateDraft {
        let alert = NSAlert()
        alert.messageText = "보관함에 저장되지 않은 초안이 있습니다."
        alert.informativeText = "재시작하면 작성 중인 가사와 초안이 사라집니다. 먼저 따로 보관하세요."
        alert.addButton(withTitle: "취소").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "초안을 버리고 설치").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else {
          updates.restartCancelled()
          return .terminateCancel
        }
      }
    }
    studio?.stop()
    guard let job = studio?.job else {
      return updates.finishQuit() ? .terminateNow : .terminateCancel
    }
    let id = UUID()
    closing = id
    job.cancel()
    Task {
      await job.value
      guard closing == id else { return }
      closing = nil
      sender.reply(toApplicationShouldTerminate: updates.finishQuit())
    }
    Task {
      try? await Task.sleep(for: .seconds(8))
      guard closing == id else { return }
      closing = nil
      sender.reply(toApplicationShouldTerminate: false)
      window.makeKeyAndOrderFront(nil)
      studio.message("정리에 시간이 걸려 종료를 보류했습니다. 잠시 뒤 다시 시도하세요.", true)
    }
    return .terminateLater
  }
  func capture(_ url: URL) async throws {
    try await Task.sleep(for: .milliseconds(380))
    guard let v = window.contentView else { throw StudioError.failed }
    v.layoutSubtreeIfNeeded()
    v.displayIfNeeded()
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else {
      throw StudioError.failed
    }
    v.cacheDisplay(in: v.bounds, to: rep)
    guard let d = rep.representation(using: .png, properties: [:]) else { throw StudioError.failed }
    try d.write(to: url, options: .withoutOverwriting)
  }
  func smoke(_ root: URL) async throws {
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let s = Studio(root.appendingPathComponent("Takes"))
    studio = s
    makeWindow()
    try await capture(root.appendingPathComponent("start.png"))
    s.create()
    await s.job?.value
    guard let first = s.opened, s.entries.count == 1, s.peaks.max() ?? 0 > 0 else {
      throw StudioError.failed
    }
    let original = try first.audio(false)
    try s.export(root.appendingPathComponent("before.wav"))
    s.region(0, 4)
    s.suggestion()
    guard s.canSubmit else { throw StudioError.input }
    s.create()
    await s.job?.value
    guard let second = s.opened, s.entries.count == 2, second.take.parent == first.take.hash,
      try second.audio(true) == original, try first.audio(false) == original
    else { throw StudioError.damaged }
    s.chooseVersion(true)
    guard s.previous, try AVAudioPlayer(data: second.audio(true)).duration > 4 else {
      throw StudioError.damaged
    }
    s.play(true, muted: true)
    try await Task.sleep(for: .milliseconds(450))
    guard s.playing, s.current > 0 else { throw StudioError.failed }
    s.chooseVersion(false)
    let after = try second.audio(false)
    let decoder = try AVAudioPlayer(data: after)
    guard !s.previous, decoder.duration > 4, decoder.numberOfChannels == 2, decoder.prepareToPlay(),
      after != original, after.dropFirst(44 + 4 * 192000) == original.dropFirst(44 + 4 * 192000)
    else { throw StudioError.damaged }
    s.play(false, muted: true)
    try await Task.sleep(for: .milliseconds(450))
    guard s.playing, s.current > 0 else { throw StudioError.failed }
    s.stop()
    try s.export(root.appendingPathComponent("after.wav"))
    do {
      try s.export(root.appendingPathComponent("after.wav"))
      throw StudioError.failed
    } catch StudioError.duplicate {}
    s.compose()
    try s.open(second.folder)
    let request = try s.prompt()
    guard s.canCompare, s.song.sung.contains("열 시"), request.contains(first.take.hash),
      request.contains(second.take.hash), request.contains("0.00~4.00")
    else {
      throw StudioError.failed
    }
    s.expected = "밤 열 시 작은 정류장"
    try await capture(root.appendingPathComponent("edit.png"))
    s.check()
    await s.job?.value
    guard !s.issue, s.reading.contains("문구 일치") || s.reading.contains("문구 차이") else {
      throw StudioError.failed
    }
    try await capture(root.appendingPathComponent("check.png"))
    s.region(8, 12)
    s.song.sung = s.song.sung.replacingOccurrences(of: "접어 둔", with: "저버 둔")
    s.create()
    await s.job?.value
    guard let middle = s.opened, middle.take.start == 384000, middle.take.end == 576000,
      try middle.audio(true) == after
    else { throw StudioError.damaged }
    let version = try middle.audio(false)
    guard version != after, version.prefix(44 + 4 * 384000) == after.prefix(44 + 4 * 384000),
      version.dropFirst(44 + 4 * 576000) == after.dropFirst(44 + 4 * 576000)
    else { throw StudioError.damaged }
    s.compose(.sample)
    s.create()
    let fm = FileManager.default
    var child: pid_t?
    for _ in 0..<200 {
      let items = try fm.contentsOfDirectory(at: s.library, includingPropertiesForKeys: nil)
      if let job = items.first(where: { $0.lastPathComponent.hasPrefix(".work-") }),
        let text = try? String(
          contentsOf: job.appendingPathComponent("child.pid"), encoding: .utf8),
        let id = pid_t(text), id > 1, kill(id, 0) == 0
      {
        child = id
        break
      }
      try await Task.sleep(for: .milliseconds(50))
    }
    s.job?.cancel()
    await s.job?.value
    s.refresh()
    let contents = try fm.contentsOfDirectory(at: s.library, includingPropertiesForKeys: nil)
    guard let child, kill(child, 0) == -1, errno == ESRCH, contents.count == 3, !s.busy,
      s.entries.count == 3, s.notice.contains("취소"), try first.audio(false) == original
    else { throw StudioError.failed }
    print(
      "PASS packaged app generation, 0–4s + 8–12s aligned, muted A/B playback, export, duplicate refused, reopen, local check, hash-bound prompt, cancel PID gone + clean library. \(second.take.frames) frames"
    )
  }
}
