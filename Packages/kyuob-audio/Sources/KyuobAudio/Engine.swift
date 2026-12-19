import CryptoKit
import Darwin
import Foundation
import LyricSplice

public struct Revision: Sendable {
  public enum Method: String, Codable, Sendable { case aligned, repaint }
  public let method: Method
  public let folder: URL
  public let start, end: Double
  public init(folder: URL, start: Double, end: Double, method: Method = .aligned) {
    self.method = method
    self.folder = folder
    self.start = start
    self.end = end
  }
}

public enum Engine {
  public static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Application Support/kyuob ACE")
  public static let revision = "dea01b490beb0a58dfd6d4b8d37bfb8392236176"
  static let dit = "acestep-v15-turbo-Q8_0.gguf"
  static let lm = "acestep-5Hz-lm-0.6B-Q8_0.gguf"
  static let files = [
    lm: "bdaf9e292d4470f31c19cafeaca1b74936a114667e3a85e5d33b65247e9908ec",
    dit: "288f708a61cfc241013a98a62f98ba331f83fe34d0d3559acdd9b0f6a2f7cd6b",
    "vae-BF16.gguf": "0599862ac5d15cd308e1d2e368373aea6c02e25ebd1737ad4a4562a0901b0ef8",
    "Qwen3-Embedding-0.6B-Q8_0.gguf":
      "972f23255e46adfe744a0eb9a0039f3c63988f65753b0968d776e8b27168c321",
  ]
  static var language: URL { root.appendingPathComponent("bin/ace-lm") }
  static var program: URL { root.appendingPathComponent("bin/ace-synth") }
  static var models: URL { root.appendingPathComponent("models") }
  public struct Inventory: Sendable {
    public let executables: Bool
    public let current: Bool
    public let modelCount: Int
    public var total: Int { Engine.files.count }
    public var ready: Bool { executables && current && modelCount == total }
  }

  // Quick file check only. Verify each model's checksum before rendering.
  public static func inventory(at folder: URL = root) -> Inventory {
    let fm = FileManager.default
    func regular(_ url: URL) -> Bool {
      let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      return info?.isRegularFile == true && (info?.fileSize ?? 0) > 0
    }
    let executables = ["ace-synth", "ace-lm"].allSatisfy { name in
      let url = folder.appendingPathComponent("bin").appendingPathComponent(name)
      return regular(url) && fm.isExecutableFile(atPath: url.path)
    }
    let count = files.keys.filter {
      regular(folder.appendingPathComponent("models").appendingPathComponent($0))
    }.count
    let stamp = folder.appendingPathComponent("revision")
    let current = regular(stamp) && (try? String(contentsOf: stamp, encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)) == revision
    return Inventory(executables: executables, current: current, modelCount: count)
  }
  public static var installed: Bool { inventory().ready }
  public static func check() throws {
    guard installed else { throw StudioError.runtime }
    for (name, expected) in files {
      let handle = try FileHandle(forReadingFrom: models.appendingPathComponent(name))
      defer { try? handle.close() }
      var sha = SHA256()
      while let bytes = try handle.read(upToCount: 4 * 1024 * 1024), !bytes.isEmpty {
        try Task.checkCancellation()
        sha.update(data: bytes)
      }
      guard sha.finalize().map({ String(format: "%02x", $0) }).joined() == expected else {
        throw StudioError.weights
      }
    }
  }

  static func run(_ program: URL, _ args: [String], _ tmp: URL) async throws {
    let process = Process()
    process.executableURL = program
    process.currentDirectoryURL = tmp
    process.arguments = args
    process.environment = [
      "PATH": "/usr/bin:/bin", "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
      "LANG": "en_US.UTF-8",
    ]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    let debug = tmp.appendingPathComponent(program.lastPathComponent + ".log")
    FileManager.default.createFile(
      atPath: debug.path, contents: nil, attributes: [.posixPermissions: 0o600])
    let stream = try FileHandle(forWritingTo: debug)
    defer { try? stream.close() }
    process.standardError = stream
    try Task.checkCancellation()
    try process.run()
    do {
      try Data(String(process.processIdentifier).utf8).write(
        to: tmp.appendingPathComponent("child.pid"), options: .atomic)
      let deadline = ContinuousClock.now.advanced(by: .seconds(1200))
      while process.isRunning {
        if ContinuousClock.now > deadline { throw StudioError.failed }
        try await Task.sleep(for: .milliseconds(160))
      }
    } catch {
      if process.isRunning { process.terminate() }
      for _ in 0..<20 where process.isRunning { ThreadSafePause.shortWait() }
      if process.isRunning { kill(process.processIdentifier, SIGKILL) }
      process.waitUntilExit()
      throw error
    }
    guard process.terminationStatus == 0 else {
      // Engine stderr can include captions. Persist a diagnostic code only.
      let reason = "\(program.lastPathComponent) \(process.terminationStatus)\n"
      try? Data(reason.utf8).write(
        to: root.appendingPathComponent("last-error.txt"), options: .atomic)
      throw program == language ? StudioError.plan : StudioError.failed
    }
    try Task.checkCancellation()
  }

  public static func make(_ song: Song, in library: URL, revision edit: Revision? = nil)
    async throws -> URL
  {
    try song.validate()
    guard installed else { throw StudioError.runtime }
    let lock = open(
      root.appendingPathComponent(".generation-lock").path,
      O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard lock >= 0 else { throw StudioError.runtime }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw StudioError.busy }
    try check()
    try Task.checkCancellation()
    let fm = FileManager.default
    try fm.createDirectory(
      at: library, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let id = UUID().uuidString
    let tmp = library.appendingPathComponent(".work-" + id)
    try fm.createDirectory(
      at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: tmp) }
    let answer = tmp.appendingPathComponent("take")
    try fm.createDirectory(at: answer, withIntermediateDirectories: false)
    var payload: [String: Any] = [
      "caption": song.style, "lyrics": song.sung, "bpm": song.bpm, "duration": song.seconds,
      "vocal_language": "ko", "seed": song.seed, "inference_steps": 8,
      "task_type": "text2music", "output_format": "wav16", "synth_model": dit,
      "synth_batch_size": 1,
    ]
    var settings = song
    var args = ["--models", models.path, "--request", "job.json"]
    var codesUsed: String?
    var before: Data?
    var range: Range<Int>?
    if let edit {
      let t = try Take.load(edit.folder)
      guard t.song.seconds == song.seconds, t.song.lyrics == song.lyrics,
        t.song.style == song.style, t.song.bpm == song.bpm, t.song.keyscale == song.keyscale,
        t.song.meter == song.meter
      else { throw StudioError.input }
      let r = try PCM.region(start: edit.start, end: edit.end, frames: t.frames)
      let d = try t.data(edit.folder)
      try d.write(to: answer.appendingPathComponent("before.wav"), options: .withoutOverwriting)
      if edit.method == .aligned {
        guard
          t.song.sung.trimmingCharacters(in: .whitespacesAndNewlines)
            != song.sung.trimmingCharacters(in: .whitespacesAndNewlines)
        else { throw StudioError.noDifference }
        guard let codes = t.codes, song.seed == t.song.seed, song.lmSeed == t.song.lmSeed else {
          throw StudioError.input
        }
        payload["audio_codes"] = codes

        codesUsed = codes
      } else {
        args += ["--src-audio", "take/before.wav"]
        payload["task_type"] = "repaint"
        payload["repainting_start"] = Double(r.lowerBound) / 48000
        payload["repainting_end"] = Double(r.upperBound) / 48000
      }
      before = d
      range = r
    }
    payload["keyscale"] = settings.keyscale
    payload["timesignature"] = settings.meter
    if edit == nil {
      payload["lm_model"] = lm
      payload["lm_seed"] = song.lmSeed ?? song.seed

      try JSONSerialization.data(withJSONObject: payload).write(
        to: tmp.appendingPathComponent("plan.json"), options: .withoutOverwriting)
      try await run(language, ["--models", models.path, "--request", "plan.json"], tmp)
      let results = try Data(contentsOf: tmp.appendingPathComponent("plan0.json"))
      guard let decoded = try JSONSerialization.jsonObject(with: results) as? [String: Any],
        let codes = decoded["audio_codes"] as? String, !codes.isEmpty, codes.utf8.count < 30000
      else { throw StudioError.failed }
      guard Take.validCodes(codes) else { throw StudioError.failed }
      if settings.keyscale == nil { settings.keyscale = decoded["keyscale"] as? String }
      if settings.meter == nil { settings.meter = decoded["timesignature"] as? String }
      try settings.validate()
      payload["keyscale"] = settings.keyscale
      payload["timesignature"] = settings.meter
      codesUsed = codes
      payload["audio_codes"] = codes
    }
    try JSONSerialization.data(withJSONObject: payload).write(
      to: tmp.appendingPathComponent("job.json"), options: .withoutOverwriting)
    try await run(program, args, tmp)
    let generated = try Data(contentsOf: tmp.appendingPathComponent("job0.wav"))
    let n = try PCM.frames(generated)
    guard abs(n - song.seconds * 48000) <= 48000 * max(5, song.seconds / 8) else {
      throw StudioError.damaged
    }
    let output: Data
    if let before, let range {
      output = try PCM.replace(before, generated, range: range)
    } else {
      output = generated
    }
    let frames = try PCM.frames(output)
    guard frames >= 240000 else { throw StudioError.damaged }
    let checkRange = range ?? (0..<frames)
    let audible = output.withUnsafeBytes { ptr -> Bool in
      let s = ptr.bindMemory(to: Int16.self)
      var power = 0.0
      for i in checkRange {
        let x = Double(s[22 + 2 * i])
        let y = Double(s[23 + 2 * i])
        power += x * x + y * y
      }
      return power / Double(checkRange.count * 2) > 100
    }
    guard audible else { throw StudioError.silence }
    let take = Take(
      format: 1, song: settings, hash: digest(output), parent: before.map(digest), frames: frames,
      start: range?.lowerBound, end: range?.upperBound, engine: revision, models: files,
      codes: codesUsed, method: edit?.method)
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try enc.encode(take).write(to: answer.appendingPathComponent("take.json"))
    try output.write(to: answer.appendingPathComponent("song.wav"))
    _ = try Take.load(answer)
    try Task.checkCancellation()
    let path = library.appendingPathComponent(id + ".kyuobace")
    try fm.moveItem(at: answer, to: path)
    return path
  }
}
private enum ThreadSafePause {
  static func shortWait() { usleep(50000) }
}
