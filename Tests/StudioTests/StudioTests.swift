import Foundation
import KyuobAudio
import Testing

@testable import AceStudio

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
@MainActor @Test func busyState() async {
  let s = Studio()
  s.operation("처리 중") { try await Task.sleep(for: .seconds(10)) }
  #expect(s.busy && !s.canSubmit)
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
