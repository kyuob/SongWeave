import CryptoKit
import Foundation
import LyricSplice

public enum StudioError: String, Error, LocalizedError {
  case input = "곡 설명, 가사, 속도와 길이를 확인하세요."
  case selection = "노래 안에서 1초 이상인 구간을 정해 주세요."
  case runtime = "음악 엔진을 찾을 수 없습니다. 설치 상태를 확인하세요."
  case weights = "모델 파일이 일치하지 않습니다. 설치 상태를 확인하세요."
  case busy = "다른 곡을 만들고 있습니다. 완료 후 다시 시도하세요."
  case failed = "음악 생성에 실패했습니다. 짧은 길이로 다시 시도하세요."
  case damaged = "곡 파일이 달라졌거나 손상되었습니다."
  case silence = "소리가 너무 작거나 변화가 없습니다. 새 시드로 시도하세요."
  case noDifference = "가창용 표기나 교정 위치를 바꾸세요. 의미 있는 소리 차이를 찾지 못했습니다."
  case plan = "가창 구성을 만들지 못했습니다. 가사 분량과 곡 길이를 확인하세요."
  case duplicate = "같은 이름의 파일이 있습니다. 다른 이름을 선택하세요."
  public var errorDescription: String? { rawValue }
}

public struct Song: Codable, Sendable, Equatable {
  public static let durationRange = 10...600
  public var style: String
  public var lyrics: String
  public var sung: String
  public var seconds: Int
  public var bpm: Int
  public var seed: Int
  public var lmSeed: Int?
  public var keyscale: String?
  public var meter: String?
  public init(
    style: String, lyrics: String, sung: String, seconds: Int, bpm: Int, seed: Int,
    lmSeed: Int? = nil, keyscale: String? = nil, meter: String? = nil
  ) {
    self.style = style
    self.lyrics = lyrics
    self.sung = sung
    self.seconds = seconds
    self.bpm = bpm
    self.seed = seed
    self.lmSeed = lmSeed
    self.keyscale = keyscale
    self.meter = meter
  }
  public func validate() throws {
    if let keyscale,
      keyscale.range(of: #"^[A-G][b#]? (major|minor)$"#, options: .regularExpression) == nil
    {
      throw StudioError.input
    }
    if let meter, !["2", "3", "4", "6"].contains(meter) { throw StudioError.input }
    guard (1...2_147_483_646).contains(lmSeed ?? seed), Self.durationRange.contains(seconds),
      (40...200).contains(bpm),
      (1...2_147_483_646).contains(seed),
      style.utf8.count <= 1600, lyrics.utf8.count <= 6000, sung.utf8.count <= 6000,
      [style, lyrics, sung].allSatisfy({
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.utf8.contains(0)
      })
    else { throw StudioError.input }
  }
}

public enum Singing {
  // Defer ambiguous numerals, names, phone numbers and existing Hangul to the singer's spelling.
  public static func suggest(_ text: String) -> String {
    let pattern =
      #"(?<![\p{L}\p{N}.,:/+\-])([1-9][0-9]?)[ \t]*(시간|시|분|초|명|개|살|잔)(?=$|[^\p{L}\p{N}]|에서|까지|부터|쯤|이|의|에|은|는|만|을|를|도|씩|과|로|가|와|랑)"#
    guard let rx = try? NSRegularExpression(pattern: pattern) else { return text }
    let raw = text as NSString
    let output = NSMutableString(string: text)
    for m in rx.matches(in: text, range: NSRange(location: 0, length: raw.length)).reversed() {
      guard let n = Int(raw.substring(with: m.range(at: 1))) else { continue }
      let unit = raw.substring(with: m.range(at: 2))
      let number: String
      if unit == "분" || unit == "초" || (unit == "시" && n > 12) {
        let letters = ["", "일", "이", "삼", "사", "오", "육", "칠", "팔", "구"]
        number = (n >= 10 ? (n >= 20 ? letters[n / 10] : "") + "십" : "") + letters[n % 10]
      } else {
        let tens = ["", "열", "스물", "서른", "마흔", "쉰", "예순", "일흔", "여든", "아흔"]
        number =
          n == 20
          ? "스무" : tens[n / 10] + ["", "한", "두", "세", "네", "다섯", "여섯", "일곱", "여덟", "아홉"][n % 10]
      }
      output.replaceCharacters(in: m.range, with: number + " " + unit)
    }
    return output as String
  }
}

public func digest(_ d: Data) -> String {
  SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
}

public struct Take: Codable, Sendable, Equatable {
  // The pinned synth accepts 15,000 latent frames, or 3,000 codes at 5 Hz.
  private static let maxCodes = Song.durationRange.upperBound * 5
  public static let metadataByteLimit = 131_072
  public let format: Int
  public let song: Song
  public let hash: String
  public let parent: String?
  public let frames: Int
  public let start: Int?
  public let end: Int?
  public let engine: String
  public let models: [String: String]
  let codes: String?
  public let method: Revision.Method?
  public var canAlign: Bool { codes != nil }
  private static func parsedCodes(_ codes: String, limit: Int) -> [Substring]? {
    guard !codes.isEmpty, codes.utf8.count <= limit * 6 else { return nil }
    let tokens = codes.split(separator: ",", omittingEmptySubsequences: false)
    guard (25...limit).contains(tokens.count),
      tokens.allSatisfy({
        guard let n = Int($0), String(n) == $0 else { return false }
        return (0..<64000).contains(n)
      })
    else { return nil }
    return tokens
  }
  static func synthesisCodes(_ codes: String, seconds: Int) throws -> String {
    // ace-lm budgets up to 100 extra tokens. Never pass an overlong plan to ace-synth.
    guard Song.durationRange.contains(seconds),
      let tokens = parsedCodes(codes, limit: seconds * 5 + 100)
    else { throw StudioError.plan }
    return tokens.count > maxCodes ? tokens.prefix(maxCodes).joined(separator: ",") : codes
  }
  public var duration: Double { Double(frames) / 48000 }
  public static func load(_ folder: URL) throws -> Take {
    let file = folder.appendingPathComponent("take.json")
    let meta = try file.resourceValues(forKeys: [
      .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
    ])
    guard meta.isRegularFile == true, meta.isSymbolicLink != true,
      (meta.fileSize ?? 0) <= metadataByteLimit
    else { throw StudioError.damaged }
    let t = try JSONDecoder().decode(Take.self, from: Data(contentsOf: file))
    try t.song.validate()
    guard t.format == 1, (240000...(Song.durationRange.upperBound * 48000)).contains(t.frames),
      abs(t.frames - t.song.seconds * 48000) <= 48000 * max(5, t.song.seconds / 8)
    else { throw StudioError.damaged }
    if let codes = t.codes {
      guard let tokens = parsedCodes(codes, limit: maxCodes),
        abs(tokens.count * 9600 - t.frames) <= 9600
      else { throw StudioError.damaged }
    }
    _ = try t.data(folder)
    if t.parent != nil {
      guard let a = t.start, let b = t.end, a >= 0, b <= t.frames, a < b, b - a >= 48000 else {
        throw StudioError.damaged
      }
      _ = try t.data(folder, original: true)
    } else if t.start != nil || t.end != nil {
      throw StudioError.damaged
    }
    return t
  }
  public func data(_ folder: URL, original: Bool = false) throws -> Data {
    let url = folder.appendingPathComponent(original ? "before.wav" : "song.wav")
    let metadata = try url.resourceValues(forKeys: [
      .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
    ])
    guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
      metadata.fileSize == 44 + 4 * frames
    else { throw StudioError.damaged }
    let d = try Data(contentsOf: url)
    guard digest(d) == (original ? parent : hash), try PCM.frames(d) == frames else {
      throw StudioError.damaged
    }
    return d
  }
  public func export(_ folder: URL, to dest: URL, original: Bool = false) throws {
    guard !FileManager.default.fileExists(atPath: dest.path) else { throw StudioError.duplicate }
    try data(folder, original: original).write(to: dest, options: .withoutOverwriting)
  }
}

enum PCM {
  static func frames(_ d: Data) throws -> Int {
    let wave = try Wave(data: d)
    guard wave.rate == 48000, wave.channels == 2, wave.bits == 16, d.count == 44 + 4 * wave.frames,
      d[36..<40].elementsEqual("data".utf8)
    else { throw StudioError.damaged }
    return wave.frames
  }
  static func region(start: Double, end: Double, frames: Int) throws -> Range<Int> {
    guard start.isFinite, end.isFinite, start >= 0, end <= Double(frames) / 48000, end - start >= 1
    else { throw StudioError.selection }
    return Int((start * 48000).rounded())..<Int((end * 48000).rounded())
  }
  static func replace(_ src: Data, _ alt: Data, range: Range<Int>) throws -> Data {
    let n = try frames(src)
    let m = try frames(alt)
    guard abs(n - m) <= 9600, range.lowerBound >= 0, range.upperBound <= min(n, m),
      range.count >= 48000
    else { throw StudioError.selection }
    var out = src
    var energy = 0.0
    out.withUnsafeMutableBytes { dst in
      alt.withUnsafeBytes { input in
        let a = dst.bindMemory(to: Int16.self)
        let b = input.bindMemory(to: Int16.self)
        for frame in range {
          let weight =
            Double(min(1920, min(frame - range.lowerBound, range.upperBound - 1 - frame))) / 1920
          for c in 0...1 {
            let i = 22 + frame * 2 + c
            let x = Double(a[i])
            let y = Double(b[i])
            let value = Int16(clamping: Int((x + (y - x) * weight).rounded()))
            energy += pow(Double(value) - x, 2)
            a[i] = value
          }
        }
      }
    }
    guard energy / Double(2 * range.count) > 16 else { throw StudioError.noDifference }
    return out
  }
}
