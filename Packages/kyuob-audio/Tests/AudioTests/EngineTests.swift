import Foundation
import Testing

@testable import KyuobAudio

@Test func songLengthAndPlanLimits() throws {
  var song = Song(style: "Piano", lyrics: "안녕", sung: "안녕", seconds: 10, bpm: 80, seed: 1)
  for seconds in [10, 180, 185, 240, 300, 595, 600] {
    song.seconds = seconds
    try song.validate()
  }
  for seconds in [9, 601] {
    song.seconds = seconds
    #expect(throws: StudioError.input) { try song.validate() }
  }
  let full = Array(repeating: "63999", count: 3000).joined(separator: ",")
  #expect(try Take.synthesisCodes(full, seconds: 600) == full)
  #expect(try Take.synthesisCodes(full + ",0", seconds: 600) == full)
  for bad in [full + ",64000", full + ",", full + String(repeating: ",0", count: 101)] {
    #expect(throws: StudioError.plan) { try Take.synthesisCodes(bad, seconds: 600) }
  }
  #expect(throws: StudioError.plan) { try Take.synthesisCodes(full, seconds: 180) }
}

@Test func singingSpellings() {
  #expect(Singing.suggest("밤 10시 15분에 우산 2개") == "밤 열 시 십오 분에 우산 두 개")
  #expect(Singing.suggest("내 나이 20살, 3시간") == "내 나이 스무 살, 세 시간")
  #expect(Singing.suggest("A10시와 2.5분, 2026년 2월 3일") == "A10시와 2.5분, 2026년 2월 3일")
  #expect(Singing.suggest("24시간 3번 3개가 2잔과 2시와") == "스물네 시간 3번 세 개가 두 잔과 두 시와")
  #expect(Singing.suggest("오늘도 넌 안 왔어") == "오늘도 넌 안 왔어")
}
@Test func unsafeRange() {
  for p: (Double, Double) in [(-1, 4), (5, 4), (0, 0.01), (0, 21), (.nan, 2), (0, .infinity)] {
    #expect(throws: StudioError.selection) { try PCM.region(start: p.0, end: p.1, frames: 960000) }
  }
}
@Test func tamperedProject() throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: root) }
  try Data("{}".utf8).write(to: root.appendingPathComponent("take.json"))
  #expect(throws: (any Error).self) { try Take.load(root) }
}
@Test(.enabled(if: ProcessInfo.processInfo.environment["ACE_SMOKE"] != nil))
func realSynthesisAndCorrection() async throws {
  let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ACE_SMOKE"]))
  let lyrics =
    "[Verse]\n밤 10시 작은 정류장\n그대는 아직 안 왔어\n접어 둔 우산 하나\n가만히 나를 기다려\n\n[Chorus]\n마지막 버스가 지나면\n둘이서 걸어가자\n빛나는 젖은 골목길\n오늘은 함께 걷자"
  var s = Song(
    style:
      "Korean pop song, intimate clear solo female lead vocals singing Korean lyrics, vocals enter immediately and carry the song throughout, mellow bright acoustic pop, guitar, soft drums and piano",
    lyrics: lyrics, sung: lyrics, seconds: 30, bpm: 84, seed: 2841, lmSeed: 1_221_452_368,
    keyscale: "C major", meter: "4")
  let a = try await Engine.make(s, in: folder)
  let source = try Take.load(a)
  let data = try source.data(a)
  #expect(throws: StudioError.noDifference) { try PCM.replace(data, data, range: 0..<48000) }
  s.sung = Singing.suggest(lyrics)
  let r = Revision(folder: a, start: 0, end: 4)
  let b = try await Engine.make(s, in: folder, revision: r)
  let t = try Take.load(b)
  let result = try t.data(b)
  #expect(t.parent == source.hash && t.hash != source.hash && t.song.lyrics == lyrics)
  #expect(t.song.sung.contains("열 시") && t.start == 0 && t.end == 192000)
  #expect(try source.data(a) == data)
  #expect(try t.data(b, original: true) == data)
  #expect(data.prefix(44 + 4) == result.prefix(44 + 4))
  #expect(data.dropFirst(44 + 192000 * 4) == result.dropFirst(44 + 192000 * 4))
  s.seed = 1946
  let free = try await Engine.make(
    s, in: folder, revision: Revision(folder: a, start: 2, end: 6, method: .repaint))
  let freeTake = try Take.load(free)
  #expect(freeTake.method == .repaint && !freeTake.canAlign)
  let freeData = try freeTake.data(free)
  #expect(data.prefix(44 + 96000 * 4) == freeData.prefix(44 + 96000 * 4))
  #expect(data.dropFirst(44 + 288000 * 4) == freeData.dropFirst(44 + 288000 * 4))
  let dest = b.appendingPathComponent("song.wav")
  #expect(throws: StudioError.duplicate) { try t.export(b, to: dest) }
  #expect(try t.data(b) == result)
}
