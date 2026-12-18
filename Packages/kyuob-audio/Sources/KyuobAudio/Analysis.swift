import AVFoundation
import Foundation
import LyricSplice
import Speech

public enum LocalWords {
  /// Installed Korean speech assets only. Absence or timeout means unknown.
  public static func read(_ url: URL) async -> String? {
    guard #available(macOS 26, *), SpeechTranscriber.isAvailable,
      let locale = await SpeechTranscriber.installedLocales.first(where: {
        $0.language.languageCode?.identifier == "ko"
      })
    else { return nil }
    do {
      return try await withThrowingTaskGroup(of: String?.self) { group in
        defer { group.cancelAll() }
        group.addTask {
          let module = SpeechTranscriber(locale: locale, preset: .transcription)
          let analyzer = SpeechAnalyzer(modules: [module])
          return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await analyzer.start(
              inputAudioFile: AVAudioFile(forReading: url), finishAfterFile: true)
            var words = [String]()
            for try await result in module.results where result.isFinal {
              words.append(String(result.text.characters))
            }
            let text = words.joined(separator: " ")
            return (1...200).contains(Korean.tokens(text).count) ? text : nil
          } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
          }
        }
        group.addTask {
          try await Task.sleep(for: .seconds(40))
          return nil
        }
        return try await group.next() ?? nil
      }
    } catch { return nil }
  }
}

public struct Fragment: Sendable {
  let samples: [Float]
  public let rate: Int
  public let sourceFrames: Int64
  public let lower: Int
  public let upper: Int
  public init(_ file: URL, from: Double, to: Double) throws {
    guard file.isFileURL, ["mp3", "wav", "m4a"].contains(file.pathExtension.lowercased()),
      try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
      from.isFinite, to.isFinite, from >= 0, to <= 36000, to - from >= 0.399999,
      to - from <= 15.000001
    else { throw StudioError.input }
    let f = try AVAudioFile(forReading: file, commonFormat: .pcmFormatFloat32, interleaved: false)
    let fmt = f.processingFormat
    sourceFrames = f.length
    rate = Int(fmt.sampleRate)
    guard (16000...96000).contains(rate), (1...2).contains(fmt.channelCount) else {
      throw StudioError.input
    }
    lower = Int((from * fmt.sampleRate).rounded(.up))
    upper = Int((to * fmt.sampleRate).rounded(.down))
    let n = upper - lower
    guard n > 0, Int64(upper) <= f.length,
      let raw = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))
    else { throw StudioError.selection }
    f.framePosition = Int64(lower)
    try f.read(into: raw, frameCount: AVAudioFrameCount(n))
    guard raw.frameLength == n, let data = raw.floatChannelData else { throw StudioError.selection }
    let last = Int(fmt.channelCount) - 1
    samples = (0..<n).map { (data[0][$0] + data[last][$0]) * 0.5 }
    guard samples.allSatisfy({ $0.isFinite && abs($0) < 16 }) else { throw StudioError.damaged }
  }
  public var power: Double {
    samples.reduce(0) { $0 + Double($1) * Double($1) } / Double(samples.count)
  }
  public func wave(plus backing: Fragment? = nil, quieter: Bool = false) throws -> Data {
    var x = samples
    if let b = backing {
      guard b.rate == rate, b.lower == lower, b.upper == upper else { throw StudioError.input }
      let g: Float = quieter ? 0.7943282 : 1
      x = x.indices.map { (x[$0] + b.samples[$0] * g) * 0.49 }
    } else {
      x = x.map { $0 * 0.49 }
    }
    guard let input = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1),
      let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1),
      let converter = AVAudioConverter(from: input, to: format),
      let src = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(x.count)),
      let dst = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(x.count * 24000 / rate)),
      let ch = src.floatChannelData
    else { throw StudioError.damaged }
    src.frameLength = src.frameCapacity
    x.withUnsafeBufferPointer { buffer in
      if let address = buffer.baseAddress { ch[0].update(from: address, count: x.count) }
    }
    var consumed = false
    var err: NSError?
    let result = converter.convert(to: dst, error: &err) { _, status in
      if consumed {
        status.pointee = .endOfStream
        return nil
      }
      consumed = true
      status.pointee = .haveData
      return src
    }
    guard result != .error, err == nil, dst.frameLength == dst.frameCapacity,
      let out = dst.floatChannelData
    else { throw StudioError.damaged }
    let count = Int(dst.frameLength)
    var d = Data()
    func word(_ n: Int, _ bytes: Int = 4) {
      for j in 0..<bytes { d.append(UInt8(truncatingIfNeeded: n >> (j * 8))) }
    }
    d.append(contentsOf: "RIFF".utf8)
    word(36 + count * 2)
    d.append(contentsOf: "WAVEfmt ".utf8)
    word(16)
    word(1, 2)
    word(1, 2)
    word(24000)
    word(48000)
    word(2, 2)
    word(16, 2)
    d.append(contentsOf: "data".utf8)
    word(count * 2)
    for i in 0..<count { word(Int(Int16(clamping: Int((out[0][i] * 32767).rounded()))), 2) }
    return d
  }
  public func localRead() async throws -> String? {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: tmp) }
    let file = tmp.appendingPathComponent("clip.wav")
    try wave().write(to: file)
    return await LocalWords.read(file)
  }
}

public enum Diction {
  public static func distance(_ a: String, _ b: String) -> Int? {
    let x = Korean.tokens(Singing.suggest(a))
    let y = Korean.tokens(Singing.suggest(b))
    guard (1...200).contains(x.count), (1...200).contains(y.count) else { return nil }
    var prev = Array(0...y.count)
    for i in x.indices {
      var row = [i + 1]
      for j in y.indices {
        row.append(min(row[j] + 1, prev[j + 1] + 1, prev[j] + (x[i] == y[j] ? 0 : 1)))
      }
      prev = row
    }
    return prev.last
  }
}
