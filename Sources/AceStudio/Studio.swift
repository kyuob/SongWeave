import AVFoundation
import AppKit
import KyuobAudio
import Observation
import UniformTypeIdentifiers

extension Song {
  static func blank() -> Song {
    Song(
      style: "", lyrics: "", sung: "", seconds: 30, bpm: 84,
      seed: Int.random(in: 1...2_147_483_646))
  }
  static let sample: Song = {
    let lyric =
      "[Verse]\n밤 10시 작은 정류장\n그대는 아직 안 왔어\n접어 둔 우산 하나\n가만히 나를 기다려\n\n[Chorus]\n마지막 버스가 지나면\n둘이서 걸어가자\n빛나는 젖은 골목길\n오늘은 함께 걷자"
    return Song(
      style:
        "Korean pop song, intimate clear solo female lead vocals singing Korean lyrics, vocals enter immediately and carry the song throughout, mellow bright acoustic pop, guitar, soft drums and piano",
      lyrics: lyric, sung: lyric, seconds: 30, bpm: 84, seed: 2841, lmSeed: 1_221_452_368,
      keyscale: "C major", meter: "4")
  }()
  var heading: String {
    String(
      lyrics.split(whereSeparator: \.isNewline).first { !$0.hasPrefix("[") }?.prefix(36) ?? "새 노래")
  }
  mutating func vary() {
    seed = Int.random(in: 1...2_147_483_646)
    lmSeed = nil
  }
}
struct Entry: Identifiable, Equatable {
  let id: URL
  let title: String
  let revised: Bool
  let date: Date
  let fileID: NSObject
  private let metadataHash: String

  init?(_ folder: URL) {
    guard folder.pathExtension == "kyuobace",
      let attrs = try? folder.resourceValues(forKeys: [
        .creationDateKey, .isDirectoryKey, .isSymbolicLinkKey, .fileResourceIdentifierKey,
      ]),
      attrs.isDirectory == true, attrs.isSymbolicLink == false,
      let identifier = attrs.fileResourceIdentifier as? NSObject
    else { return nil }
    let info = folder.appendingPathComponent("take.json")
    guard let meta = try? info.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
      meta.isRegularFile == true, meta.isSymbolicLink == false,
      let size = meta.fileSize, size <= Take.metadataByteLimit,
      let data = try? Data(contentsOf: info),
      let take = try? JSONDecoder().decode(Take.self, from: data)
    else { return nil }
    id = folder
    title = take.song.heading
    revised = take.parent != nil
    date = attrs.creationDate ?? .distantPast
    fileID = identifier
    metadataHash = digest(data)
  }
}
struct Opened {
  let folder: URL
  let fileID: NSObject
  let take: Take
  init(_ url: URL) throws {
    let attrs = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .fileResourceIdentifierKey])
    guard url.pathExtension == "kyuobace", attrs.isSymbolicLink != true else { throw StudioError.input }
    folder = url
    fileID = attrs.fileResourceIdentifier as? NSObject ?? (url as NSURL)
    take = try Take.load(url)
  }
  func audio(_ prior: Bool) throws -> Data { try take.data(folder, original: prior) }
  func fragment(_ prior: Bool, _ from: Double, _ to: Double) throws -> Fragment {
    _ = try audio(prior)
    return try Fragment(
      folder.appendingPathComponent(prior ? "before.wav" : "song.wav"), from: from, to: to)
  }
}
@MainActor @Observable final class Studio {
  static let home = Engine.root.appendingPathComponent("Library")
  var showSetup = false
  let library: URL
  private(set) var ready = Engine.installed
  func refreshEngine(_ isInstalled: Bool = Engine.installed) {
    ready = isInstalled
  }
  var entries = [Entry]()
  var opened: Opened?
  var song = Song.sample
  var previous = false
  var method = Revision.Method.aligned
  var start = 0.0
  var end = 4.0
  var peaks = [Double]()
  var notice = ""
  var issue = false
  var activity = ""
  var playing = false
  var current = 0.0
  var expected = ""
  var reading = ""
  @ObservationIgnored var job: Task<Void, Never>?
  @ObservationIgnored private var playback: Task<Void, Never>?
  @ObservationIgnored private var player: AVAudioPlayer?
  @ObservationIgnored private var drafts = [NSObject: Song]()
  private(set) var previousDraft: Song?
  var busy: Bool { !activity.isEmpty }
  var hasUpdateDraft: Bool {
    if previousDraft != nil || !drafts.isEmpty || !expected.isEmpty { return true }
    if let opened { return song != opened.take.song }
    return song != .sample && (!song.style.isEmpty || !song.lyrics.isEmpty || !song.sung.isEmpty)
  }
  func canRestartForUpdate(automatic: Bool) -> Bool {
    !busy && job == nil && !playing && !showSetup
      && (!automatic || (opened == nil && !hasUpdateDraft))
  }
  var duration: Double { opened?.take.duration ?? 4 }
  var canCompare: Bool { opened?.take.parent != nil }
  var changed: Bool {
    song.sung.trimmingCharacters(in: .whitespacesAndNewlines)
      != opened?.take.song.sung.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  var canSubmit: Bool {
    !busy && ready && (try? song.validate()) != nil
      && (opened == nil || (end - start >= 1 && (method == .repaint || changed)))
  }
  init(_ library: URL = Studio.home) {
    self.library = library
    refresh()
  }
  func refresh() {
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: library, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles))
      ?? []
    entries = urls.compactMap(Entry.init).sorted { $0.date > $1.date }
  }
  func trash(
    _ item: Entry,
    move: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
  ) {
    guard !busy else { return }
    // Only move a matching direct child from a fresh listing, even if Finder replaced a folder.
    refresh()
    guard let target = entries.first(where: { $0 == item }) else {
      message("보관함이 변경되었습니다. 곡을 다시 선택하세요.", true)
      return
    }
    do {
      try move(target.id)
      if opened?.fileID == target.fileID {
        stop()
        resetEditor(to: .blank())
      }
      drafts.removeValue(forKey: target.fileID)
      entries.removeAll { $0.id == target.id }
      message("선택한 버전을 휴지통으로 옮겼습니다.")
    } catch {
      message("휴지통으로 옮기지 못했습니다. 폴더의 접근 권한을 확인하세요.", true)
    }
  }
  func message(_ t: String, _ bad: Bool = false) {
    issue = bad
    notice = t
  }
  func failure(_ error: Error) {
    message((error as? StudioError)?.rawValue ?? "파일과 폴더의 접근 권한을 확인하세요.", true)
  }
  private func remember() {
    if let opened {
      drafts[opened.fileID] = song == opened.take.song ? nil : song
    } else if song != .sample && (!song.style.isEmpty || !song.lyrics.isEmpty || !song.sung.isEmpty) {
      previousDraft = song
    }
  }
  enum Composition { case blank, copy, sample, previousDraft }
  func compose(_ source: Composition = .blank) {
    guard !busy else { return }
    var next: Song
    switch source {
    case .blank: next = .blank()
    case .copy:
      next = song
      next.vary()
    case .sample: next = .sample
    case .previousDraft:
      guard let previousDraft else { return }
      next = previousDraft
      self.previousDraft = nil
    }
    stop()
    remember()
    resetEditor(to: next)
  }
  private func resetEditor(to next: Song) {
    song = next
    opened = nil
    previous = false
    method = .aligned
    start = 0
    end = 4
    current = 0
    peaks = []
    expected = ""
    reading = ""
    message("")
  }
  func open(_ url: URL, keepDraft: Bool = true) throws {
    let target = try Opened(url)
    let wave = try target.audio(false)
    stop()
    if keepDraft { remember() }
    opened = target
    song = drafts[target.fileID] ?? target.take.song
    previous = false
    method = target.take.canAlign ? .aligned : .repaint
    start = Double(target.take.start ?? 0) / 48000
    end = Double(target.take.end ?? 192000) / 48000
    peaks = Self.envelope(wave)
    current = start
    expected = ""
    reading = ""
    message("")
  }
  func select(_ url: URL) {
    guard !busy else { return }
    do { try open(url) } catch { failure(error) }
  }
  func choose() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.prompt = "곡 열기"
    panel.message = "저장한 곡의 프로젝트 폴더를 선택하세요."
    if panel.runModal() == .OK, let url = panel.url { select(url) }
  }
  func suggestion() { song.sung = Singing.suggest(song.sung) }
  func region(_ left: Double, _ right: Double) {
    guard !busy else { return }
    stop()
    start = min(max((left * 100).rounded() / 100, 0), duration - 1)
    end = min(max((right * 100).rounded() / 100, start + 1), duration)
    current = start
    reading = ""
    message("")
  }
  func operation(_ label: String, _ work: @escaping @MainActor () async throws -> Void) {
    guard !busy else { return }
    stop()
    activity = label
    message("")
    job = Task {
      defer {
        activity = ""
        job = nil
      }
      do { try await work() } catch is CancellationError {
        message("작업을 취소했습니다. 저장한 곡은 그대로입니다.")
      } catch { failure(error) }
    }
  }
  func create() {
    guard canSubmit else { return }
    var input = song
    let edit = opened.map { Revision(folder: $0.folder, start: start, end: end, method: method) }
    if edit?.method == .repaint { input.vary() }
    operation(edit == nil ? "이 Mac에서 노래를 만들고 있어요" : "선택한 구간을 다시 부르고 있어요") { [self] in
      let folder = try await Engine.make(input, in: library, revision: edit)
      refresh()
      if let opened { drafts.removeValue(forKey: opened.fileID) }
      try open(folder, keepDraft: false)
      message(
        edit == nil
          ? "보관함에 저장했습니다. 고칠 구간과 가창용 표기를 선택하세요." : "교정 후보를 따로 저장했습니다. 선택 구간의 반주도 달라질 수 있습니다.")
    }
  }
  func check() {
    guard let opened, end - start <= 15 else { return }
    let phrase = expected
    let a = start
    let b = end
    operation("이 기기에서 가사를 확인하고 있어요") { [self] in
      var lines = [String]()
      for prior in (canCompare ? [true, false] : [false]) {
        let title = prior ? "이전" : (canCompare ? "교정" : "가창")
        let text = try await opened.fragment(prior, a, b).localRead()
        try Task.checkCancellation()
        let delta = text.flatMap { Diction.distance(phrase, $0) }
        let verdict = delta.map { $0 == 0 ? "문구 일치" : "문구 차이 \($0)개 · 판단 보류" } ?? "판단 보류"
        lines.append("\(title)   \(text ?? "인식할 수 없음")  ·  \(verdict)")
      }
      reading = lines.joined(separator: "\n")
      message("기기 내 받아쓰기 결과입니다. 반주나 인식 오류로 다르게 들릴 수 있습니다.")
    }
  }
  func prompt() throws -> String {
    guard let opened, end - start <= 15, start >= 0, end <= duration, end - start >= 1 else {
      throw StudioError.selection
    }
    _ = try opened.audio(false)
    if canCompare { _ = try opened.audio(true) }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    let path = String(decoding: try encoder.encode(opened.folder.path), as: UTF8.self)
    let range = String(format: "%.2f~%.2f", locale: Locale(identifier: "en_US_POSIX"), start, end)
    let kind = canCompare ? "이전과 교정본을 비교해 줘." : "이 곡을 분석해 줘."
    let earlier = opened.take.parent.map { "\nbefore SHA256 \($0)" } ?? ""
    return
      "$astra-korean-audio 프로젝트 \(path)의 \(range)초만 이번 Astra 대화 오디오 입력으로 허용해. \(kind) 아래 해시와 일치하는 파일만 사용해. 먼저 들은 문구를 고정한 뒤 가사와 대조해. 원본 수정, 다른 서비스와 유료 호출은 제외해.\nsong SHA256 \(opened.take.hash)\(earlier)"
  }
  func copyPrompt() {
    do {
      let value = try prompt()
      let pb = NSPasteboard.general
      pb.clearContents()
      pb.setString(value, forType: .string)
      message("요청문만 복사했습니다. 내용을 확인한 뒤 Astra 대화에 붙여 넣으세요.")
    } catch { failure(error) }
  }
  func export(_ url: URL) throws {
    guard let opened else { throw StudioError.input }
    try opened.take.export(opened.folder, to: url, original: previous)
  }
  func save() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.wav]
    panel.nameFieldStringValue = "kyuob-" + (previous ? "이전" : canCompare ? "교정" : "노래") + ".wav"
    panel.message = "기존 파일은 덮어쓰지 않습니다. 새 이름으로 저장하세요."
    if panel.runModal() == .OK, let url = panel.url {
      do {
        try export(url)
        message("선택한 버전을 WAV로 저장했습니다.")
      } catch { failure(error) }
    }
  }
  static func envelope(_ wave: Data) -> [Double] {
    wave.withUnsafeBytes { bytes in
      let values = bytes.bindMemory(to: Int16.self)
      let n = (values.count - 22) / 2
      return (0..<320).map { i -> Double in
        var m = 0
        for f in stride(from: n * i / 320, to: n * (i + 1) / 320, by: 5) {
          m = max(m, abs(Int(values[22 + 2 * f])), abs(Int(values[23 + 2 * f])))
        }
        return sqrt(Double(m) / 32768)
      }
    }
  }
  func chooseVersion(_ prior: Bool) {
    guard prior != previous, let opened else { return }
    do {
      let wave = try opened.audio(prior)
      stop()
      previous = prior
      peaks = Self.envelope(wave)
      current = start
      message("")
    } catch { failure(error) }
  }
  func stop() {
    playback?.cancel()
    playback = nil
    player?.stop()
    player = nil
    playing = false
  }
  func play(_ segment: Bool, muted: Bool = false) {
    guard let opened else { return }
    if playing {
      stop()
      return
    }
    do {
      let p = try AVAudioPlayer(data: opened.audio(previous))
      current = segment ? start : 0
      if muted { p.volume = 0 }
      p.currentTime = current
      let limit = segment ? end : duration
      guard p.play() else { throw StudioError.damaged }
      player = p
      playing = true
      playback = Task {
        while !Task.isCancelled && p.isPlaying && p.currentTime < limit {
          current = p.currentTime
          try? await Task.sleep(for: .milliseconds(20))
        }
        if !Task.isCancelled { stop() }
      }
    } catch { failure(error) }
  }
}
