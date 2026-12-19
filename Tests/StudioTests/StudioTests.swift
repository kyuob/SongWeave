import Foundation
import KyuobAudio
import Testing

@testable import AceStudio

private func writeProject(_ folder: URL, revised: Bool = false) throws {
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  var song = Song.sample
  song.seconds = 10
  let frames = 480_000
  var wave = Data()
  func append(_ value: UInt32) {
    withUnsafeBytes(of: value.littleEndian) { wave.append(contentsOf: $0) }
  }
  wave.append(contentsOf: "RIFF".utf8)
  append(UInt32(frames * 4 + 36))
  wave.append(contentsOf: "WAVEfmt ".utf8)
  for word: UInt32 in [16, 1 | (2 << 16), 48_000, 192_000, 4 | (16 << 16)] { append(word) }
  wave.append(contentsOf: "data".utf8)
  append(UInt32(frames * 4))
  wave.append(Data(count: frames * 4))
  var take: [String: Any] = [
    "format": 1, "song": try JSONSerialization.jsonObject(with: JSONEncoder().encode(song)),
    "hash": digest(wave), "frames": frames, "engine": "fixture", "models": [String: String](),
  ]
  try wave.write(to: folder.appendingPathComponent("song.wav"))
  if revised {
    try wave.write(to: folder.appendingPathComponent("before.wav"))
    take["parent"] = digest(wave)
    take["start"] = 0
    take["end"] = 48_000
  }
  try JSONSerialization.data(withJSONObject: take).write(to: folder.appendingPathComponent("take.json"))
}

@MainActor @Test func trashOnlyOneLibraryVersion() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? fm.removeItem(at: root) }
  let library = root.appendingPathComponent("Library")
  try writeProject(library.appendingPathComponent("original.kyuobace"))
  try writeProject(library.appendingPathComponent("edit.kyuobace"), revised: true)
  let s = Studio(library)
  let original = try #require(s.entries.first { !$0.revised })
  let edit = try #require(s.entries.first { $0.revised })
  #expect(original.title == edit.title)
  s.song.style = "새 초안"
  try s.open(edit.id)
  s.song.sung = "편집 중"
  s.compose()
  try s.open(library.appendingPathComponent("edit.kyuobace"))
  #expect(s.opened?.fileID == edit.fileID && s.song.sung == "편집 중")
  try s.open(edit.id)
  s.chooseVersion(true)
  s.trash(original) { try fm.moveItem(at: $0, to: root.appendingPathComponent("old")) }
  #expect(s.entries == [edit] && s.opened?.folder == edit.id)
  #expect(s.song.sung == "편집 중" && s.previous && !s.issue)
  #expect(try s.opened?.audio(true).count == 1_920_044)
  s.trash(edit) { _ in throw CocoaError(.fileWriteNoPermission) }
  #expect(s.issue && s.opened?.folder == edit.id && s.entries == [edit])
  s.activity = "작업 중"
  s.trash(edit) { _ in Issue.record("Busy projects cannot be trashed") }
  s.activity = ""
  let saved = root.appendingPathComponent("saved")
  s.trash(edit) { try fm.moveItem(at: $0, to: saved) }
  #expect(!s.issue && s.entries.isEmpty && s.opened == nil && s.peaks.isEmpty && !s.previous)
  #expect(s.song.lyrics.isEmpty && s.previousDraft?.style == "새 초안")
  try fm.moveItem(at: saved, to: edit.id)
  s.refresh()
  try s.open(edit.id)
  #expect(s.entries.count == 1 && s.song.sung == Song.sample.sung)
}

@MainActor @Test func trashRejectsReplacedAndExternalFolders() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? fm.removeItem(at: root) }
  let library = root.appendingPathComponent("Library")
  let folder = library.appendingPathComponent("song.kyuobace")
  let outside = root.appendingPathComponent("other.kyuobace")
  try writeProject(folder)
  let s = Studio(library)
  let old = try #require(s.entries.first)
  let info = folder.appendingPathComponent("take.json")
  let metadata = try Data(contentsOf: info)
  try (metadata + Data(" ".utf8)).write(to: info)
  s.trash(old) { _ in Issue.record("Metadata changed after selection") }
  #expect(s.issue && s.entries.first != old)
  let updated = try #require(s.entries.first)
  try fm.moveItem(at: folder, to: outside)
  try writeProject(folder)
  try (metadata + Data(" ".utf8)).write(to: info)
  s.trash(updated) { _ in Issue.record("The confirmed folder was replaced") }
  #expect(s.issue && s.entries.count == 1)
  let replacement = try #require(s.entries.first)
  try fm.moveItem(at: folder, to: root.appendingPathComponent("moved"))
  try fm.createSymbolicLink(at: folder, withDestinationURL: outside)
  s.trash(replacement) { _ in Issue.record("Cannot trash a symlink") }
  #expect(s.issue && s.entries.isEmpty)
  let external = try #require(Entry(outside))
  s.trash(external) { _ in Issue.record("Cannot trash an external project") }
  #expect(fm.fileExists(atPath: outside.path))
}

@MainActor @Test func rangeAndDraft() {
  let s = Studio(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
  s.region(-4, 0)
  #expect(s.start == 0 && s.end == 1)
  s.region(5, 30)
  #expect(s.start == 3 && s.end == 4)
  s.suggestion()
  #expect(s.song.sung.contains("열 시") && s.song.lyrics.contains("10시"))
  #expect(throws: StudioError.selection) { try s.prompt() }
}
@MainActor @Test func newSong() throws {
  var song = Song.sample
  try song.validate()
  song.vary()
  #expect(song.lmSeed == nil)
  #expect(!song.heading.contains("Verse"))
  song.lyrics = ""
  #expect(throws: StudioError.input) { try song.validate() }
}
@MainActor @Test func newSongClearsAllThreeEditors() {
  let studio = Studio(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
  studio.refreshEngine(true)
  studio.song.style = "Piano"
  studio.song.lyrics = "밤 10시"
  studio.song.sung = "밤 열 시"
  studio.song.seconds = 90
  studio.song.bpm = 118
  studio.compose()
  #expect(studio.song.style.isEmpty)
  #expect(studio.song.lyrics.isEmpty)
  #expect(studio.song.sung.isEmpty)
  #expect(studio.song.seconds == 30 && studio.song.bpm == 84)
  #expect(studio.song.lmSeed == nil)
  #expect(!studio.canSubmit)
  studio.compose()
  studio.compose(.previousDraft)
  #expect(studio.song.style == "Piano" && studio.song.lyrics == "밤 10시")
  #expect(studio.song.sung == "밤 열 시" && studio.song.seconds == 90 && studio.song.bpm == 118)
  #expect(studio.previousDraft == nil && studio.canSubmit)
}
@MainActor @Test func previousDraftAndExampleAreIndependent() {
  let s = Studio(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
  s.compose()
  #expect(s.song.style.isEmpty && s.song.lyrics.isEmpty && s.previousDraft == nil)
  s.song.style = "First"
  let first = s.song
  s.compose(.sample)
  #expect(s.song == .sample && s.previousDraft == first)
  s.compose()
  s.song.lyrics = "두 번째"
  let second = s.song
  s.compose(.previousDraft)
  #expect(s.song == first && s.previousDraft == second)
  s.compose(.previousDraft)
  #expect(s.song == second && s.previousDraft == first)
}
@MainActor @Test func copyingKeepsTheSongAndNewSongResetsTheTimeline() {
  let s = Studio(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
  s.song.style = "Piano"
  let original = s.song
  s.compose(.copy)
  #expect(s.song.style == original.style && s.song.lyrics == original.lyrics)
  #expect(s.song.sung == original.sung && s.song.lmSeed == nil)
  s.region(1, 3)
  s.peaks = [0.5]
  s.expected = "확인"
  s.reading = "결과"
  s.message("오류", true)
  s.compose()
  #expect(s.start == 0 && s.end == 4 && s.current == 0 && s.peaks.isEmpty)
  #expect(s.expected.isEmpty && s.reading.isEmpty && s.notice.isEmpty && !s.issue)
}
@MainActor @Test func busyState() async {
  let s = Studio()
  s.operation("처리 중") { try await Task.sleep(for: .seconds(10)) }
  #expect(s.busy && !s.canSubmit)
  s.compose()
  #expect(s.song == .sample && s.previousDraft == nil)
  s.job?.cancel()
  await s.job?.value
  #expect(!s.busy && s.job == nil && !s.issue)
}
@Test func numbers() {
  #expect(Diction.distance("밤 10시", "밤 열 시") == 0)
  #expect(Diction.distance("그댄 안 왔어", "그댄 왔어") == 1)
}

@MainActor @Test func installationRefresh() {
  let s = Studio(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
  s.refreshEngine(false)
  #expect(!s.ready && !s.canSubmit)
  s.refreshEngine(true)
  #expect(s.ready && s.canSubmit)
  s.refreshEngine()
  #expect(s.ready == Engine.installed)
}

@Test func installationDiagnostics() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + " 'song' $(test)")
  try fm.createDirectory(at: root, withIntermediateDirectories: false)
  defer { try? fm.removeItem(at: root) }
  #expect(!Engine.inventory(at: root).ready)
  #expect(SongEnvironment.installCommand(resources: root) == nil)
  for folder in ["setup", "models", "bin"] {
    try fm.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: false)
  }
  for item in ["setup/install.sh", "setup/models.sh", "setup/models.sha256", "bin/ace-lm", "bin/ace-synth"] {
    let url = root.appendingPathComponent(item)
    try Data("fixture".utf8).write(to: url)
    if item.hasPrefix("bin/") { try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path) }
  }
  let command = try #require(SongEnvironment.installCommand(resources: root))
  #expect(command.contains("/Applications/CMake.app/Contents/bin") && command.contains("/bin/bash '") && command.contains("'\\''song'\\''") && command.hasSuffix("setup/install.sh'"))
  for model in ["acestep-v15-turbo-Q8_0.gguf", "acestep-5Hz-lm-0.6B-Q8_0.gguf",
                "vae-BF16.gguf", "Qwen3-Embedding-0.6B-Q8_0.gguf"] {
    try Data([1]).write(to: root.appendingPathComponent("models/" + model))
  }
  #expect(Engine.inventory(at: root).executables && !Engine.inventory(at: root).ready)
  try Data(Engine.revision.utf8).write(to: root.appendingPathComponent("revision"))
  #expect(Engine.inventory(at: root).ready)
  try Data().write(to: root.appendingPathComponent("models/vae-BF16.gguf"))
  #expect(!Engine.inventory(at: root).ready && Engine.inventory(at: root).modelCount == 3)
}
