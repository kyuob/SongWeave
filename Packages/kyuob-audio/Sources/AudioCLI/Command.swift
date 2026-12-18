import Foundation
import KyuobAudio
import LyricSplice

struct Permit: Codable {
  let uuid: UUID
  let scope: String
  let role: String
  let start, end, rate: Int
  let hashes: [String: String]
  let source: [String]
  let louder: Bool
}
struct Record: Codable {
  let packet: String
  let blind: Bool
  let words: String
  let quality: AudioEvidence.Quality
}
func url(_ path: String) -> URL { URL(fileURLWithPath: path) }
func data(_ path: URL, _ limit: Int = 20000) throws -> Data {
  let info = try path.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
  guard info.isSymbolicLink != true, info.isRegularFile == true, (info.fileSize ?? -1) >= 0,
    (info.fileSize ?? Int.max) <= limit
  else { throw StudioError.input }
  return try Data(contentsOf: path)
}
func readText(_ path: String) throws -> String {
  let text = String(decoding: try data(url(path)), as: UTF8.self).trimmingCharacters(
    in: .whitespacesAndNewlines)
  guard !text.isEmpty else { throw StudioError.input }
  return text
}
func emit(_ object: [String: Any]) throws {
  let d = try JSONSerialization.data(
    withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
  print(String(decoding: d, as: UTF8.self))
}
func authorized(_ s: String) -> Bool {
  s == "generated"
    || s.range(of: "^authorized-[A-Za-z0-9_]{6,48}$", options: .regularExpression) != nil
}
func guardSource(_ ids: [String]) throws {
  let list = try data(Engine.root.appendingPathComponent("private-reference.sha256"), 1_000_000)
  let blocked = Set(String(decoding: list, as: UTF8.self).split(separator: "\n").map(String.init))
  guard !ids.isEmpty,
    (ids + Array(blocked)).allSatisfy({ $0.count == 64 && $0.allSatisfy(\.isHexDigit) }),
    blocked.isDisjoint(with: ids)
  else { throw StudioError.input }
}
func issued(_ packet: URL, _ role: String, _ id: String) throws {
  guard try data(packet.appendingPathComponent(role + ".issued")) == Data(id.utf8) else {
    throw StudioError.damaged
  }
}
func checkRole(_ packet: URL, _ name: String) throws -> (Permit, Data, String) {
  let body = try data(packet.appendingPathComponent("scope.json"))
  let p = try JSONDecoder().decode(Permit.self, from: body)
  guard authorized(p.scope),
    ["mix", "voice", "control", "quieter"].contains(name),
    p.rate >= 16000, p.rate <= 96000, p.start >= 0, p.end > p.start, p.end - p.start <= 15 * p.rate,
    let hash = p.hashes[name]
  else { throw StudioError.input }
  try guardSource(p.source)
  let clip = try data(packet.appendingPathComponent(name + ".wav"), 720044)
  guard clip.count == 44 + 2 * ((p.end - p.start) * 24000 / p.rate), digest(clip) == hash else {
    throw StudioError.damaged
  }
  return (p, clip, digest(body) + ":" + name)
}
func prepareTake(_ args: [String]) throws {
  let root = url(args[0])
  guard root.pathExtension == "kyuobace",
    try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
    ["before", "song"].contains(args[4])
  else { throw StudioError.input }
  let t = try Take.load(root)
  let hash = args[5]
  guard (args[4] == "before" ? t.parent : t.hash) == hash else { throw StudioError.damaged }
  try prepare(
    [
      root.appendingPathComponent(args[4] + ".wav").path, args[1], args[2], args[3], "master",
      "authorized-ace_" + String(hash.prefix(16)),
    ], pinned: hash)
}
func prepare(_ args: [String], pinned: String? = nil) throws {
  guard [6, 7].contains(args.count), authorized(args[5]),
    ["master", "solo", "pair"].contains(args[4]), (args[4] == "pair") == (args.count == 7),
    let start = Double(args[1]), let end = Double(args[2])
  else { throw StudioError.input }
  let packet = url(args[3])
  let sources = args.count == 7 ? [args[0], args[6]] : [args[0]]
  let original = try sources.map { digest(try data(url($0), 192_000_000)) }
  if let pinned {
    guard original == [pinned] else { throw StudioError.damaged }
  } else if sources.contains(where: {
    url($0).resolvingSymlinksInPath().deletingLastPathComponent().pathExtension == "kyuobace"
  }) {
    throw StudioError.input
  }
  try guardSource(original)
  let voice = try Fragment(url(args[0]), from: start, to: end)
  let backing = args.count == 7 ? try Fragment(url(args[6]), from: start, to: end) : nil
  if let b = backing {
    guard sources.allSatisfy({ url($0).pathExtension.lowercased() == "wav" }),
      b.sourceFrames == voice.sourceFrames, b.rate == voice.rate
    else { throw StudioError.selection }
  }
  let mix = try voice.wave(plus: backing)
  var clips = ["mix": mix]
  if let b = backing {
    clips["voice"] = try voice.wave()
    clips["control"] = mix
    clips["quieter"] = try voice.wave(plus: b, quieter: true)
  }
  guard try sources.map({ digest(try data(url($0), 192_000_000)) }) == original else {
    throw StudioError.damaged
  }
  let p = Permit(
    uuid: UUID(), scope: args[5], role: args[4], start: voice.lower, end: voice.upper,
    rate: voice.rate,
    hashes: clips.mapValues(digest), source: original,
    louder: (backing?.power ?? 0) > voice.power && voice.power > 1e-8)
  try FileManager.default.createDirectory(
    at: packet, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
  for (name, clip) in clips {
    try clip.write(to: packet.appendingPathComponent(name + ".wav"), options: .withoutOverwriting)
  }
  try JSONEncoder().encode(p).write(
    to: packet.appendingPathComponent("scope.json"), options: .withoutOverwriting)
  try emit(["clips": clips.keys.sorted(), "rate": 24000, "scope": p.scope])
}

func report(_ path: String, _ expected: String) async throws -> [String: Any] {
  let packet = url(path)
  let (p, _, _) = try checkRole(packet, "mix")
  guard let layout = LyricDiagnosis.Layout(rawValue: p.role) else { throw StudioError.damaged }
  func get(_ role: String) throws -> Record {
    let (_, _, id) = try checkRole(packet, role)
    try issued(packet, role, id)
    let r = try JSONDecoder().decode(
      Record.self, from: data(packet.appendingPathComponent(role + ".json")))
    guard r.packet == id else { throw StudioError.damaged }
    return r
  }
  let m = try get("mix")
  let v = layout == .pair ? try get("voice") : nil
  let c = layout == .pair ? try get("control") : nil
  let q = layout == .pair ? try get("quieter") : nil
  guard (1...200).contains(Korean.tokens(expected).count) else { throw StudioError.input }
  let local = await LocalWords.read(packet.appendingPathComponent("mix.wav"))
  let localV =
    layout == .pair ? await LocalWords.read(packet.appendingPathComponent("voice.wav")) : nil
  let evidence = AudioEvidence(
    main: m.quality, voice: v?.quality, control: c?.quality, quieter: q?.quality)
  let readings = RecognitionPasses(
    main: Singing.suggest(m.words), alternate: local.map(Singing.suggest),
    voice: v.map { Singing.suggest($0.words) }, voiceAlternate: localV.map(Singing.suggest),
    control: c.map { Singing.suggest($0.words) }, quieter: q.map { Singing.suggest($0.words) })
  let inference = LyricDiagnosis.assessAudio(
    expected: Singing.suggest(expected), layout: layout, passes: readings, evidence: evidence,
    probeAvailable: layout == .pair && p.louder)
  let distance = Diction.distance(expected, m.words)
  let conflict =
    (local.map { Diction.distance($0, m.words) != 0 } ?? false)
    || (localV.map { Diction.distance($0, v?.words ?? "") != 0 } ?? false)
  let hold = conflict || inference.cause == .recognition || inference.cause == .uncertain
  let status =
    !hold && m.quality == .clear && distance != nil ? (distance == 0 ? "일치" : "문구 차이") : "판단 보류"
  var result: [String: Any] = [
    "blind": [m, v, c, q].compactMap { $0 }.allSatisfy(\.blind), "conflict": conflict,
    "status": status, "cause": String(describing: inference.cause),
    "reason": String(describing: inference.reason),
    "quality": m.quality.rawValue, "localCheck": local != nil, "observation": m.words,
  ]
  if m.quality == .clear, let distance { result["distance"] = distance }
  if let local, let n = Diction.distance(expected, local) { result["localDistance"] = n }
  return result
}

@main struct Command {
  static func main() async {
    umask(0o077)
    var args = Array(CommandLine.arguments.dropFirst())
    let command = args.isEmpty ? "help" : args.removeFirst()
    do {
      switch command {
      case "doctor":
        try Engine.check()
        try emit(["engine": Engine.revision, "installed": true])
      case "suggest" where args.count == 1:
        print(Singing.suggest(try readText(args[0])))
      case "make" where args.count == 2:
        let song = try JSONDecoder().decode(Song.self, from: data(url(args[0])))
        print(try await Engine.make(song, in: url(args[1])).path)
      case "fix" where args.count == 6:
        guard let a = Double(args[1]), let b = Double(args[2]),
          let method = Revision.Method(rawValue: args[4])
        else { throw StudioError.input }
        var song = try Take.load(url(args[0])).song
        song.sung = try readText(args[3])
        if method == .repaint { song.seed = Int.random(in: 1...2_147_483_646) }
        let r = Revision(folder: url(args[0]), start: a, end: b, method: method)
        print(try await Engine.make(song, in: url(args[5]), revision: r).path)
      case "prepare-take" where args.count == 6: try prepareTake(args)
      case "prepare": try prepare(args)
      case "audio" where args.count == 2:
        let (_, clip, id) = try checkRole(url(args[0]), args[1])
        guard isatty(STDOUT_FILENO) == 0 else { throw StudioError.input }
        try Data(id.utf8).write(
          to: url(args[0]).appendingPathComponent(args[1] + ".issued"), options: .withoutOverwriting
        )
        print(clip.base64EncodedString())
      case "seal" where args.count == 4 && ["blind", "known"].contains(args[3]):
        let p = url(args[0])
        let (_, _, id) = try checkRole(p, args[1])
        try issued(p, args[1], id)
        let text = (readLine() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let quality = AudioEvidence.Quality(rawValue: args[2]), text.utf8.count <= 2048,
          quality != .clear || (1...200).contains(Korean.tokens(text).count),
          quality != .noVoice || text.isEmpty
        else { throw StudioError.input }
        let record = Record(packet: id, blind: args[3] == "blind", words: text, quality: quality)
        try JSONEncoder().encode(record).write(
          to: p.appendingPathComponent(args[1] + ".json"), options: .withoutOverwriting)
        print("기록 고정")
      case "report" where args.count == 2: try emit(try await report(args[0], readText(args[1])))
      case "compare" where args.count == 3:
        let (i, _, _) = try checkRole(url(args[0]), "mix")
        let (j, _, _) = try checkRole(url(args[1]), "mix")
        guard i.role == j.role, i.start == j.start, i.end == j.end, i.rate == j.rate else {
          throw StudioError.selection
        }
        let phrase = try readText(args[2])
        let a = try await report(args[0], phrase)
        let b = try await report(args[1], phrase)
        var change = "판단 보류"
        if a["status"] as? String != "판단 보류", b["status"] as? String != "판단 보류",
          let x = a["distance"] as? Int, let y = b["distance"] as? Int
        {
          change = y < x ? "문구 차이 감소" : (y == x ? "동일" : "문구 차이 증가")
        }
        try emit(["before": a, "after": b, "result": change])
      case "help":
        print(
          """
          doctor | make SONG.json LIBRARY | suggest LYRICS.txt
          fix PROJECT START END SUNG.txt aligned|repaint LIBRARY
          prepare-take PROJECT START END NEW_DIR song|before SHA256
          prepare AUDIO START END NEW_DIR master|solo|pair generated|authorized-REFERENCE [BACKING]
          audio DIR ROLE | seal DIR ROLE clear|masked|ambiguous|noVoice blind|known < WORDS.txt
          report DIR EXPECTED.txt | compare DIR_A DIR_B EXPECTED.txt
          """)
      default: throw StudioError.input
      }
    } catch {
      let msg = (error as? StudioError)?.rawValue ?? "분석 파일, 구간, 권한과 기존 기록을 확인하세요."
      FileHandle.standardError.write(Data((msg + "\n").utf8))
      exit(1)
    }
  }
}
