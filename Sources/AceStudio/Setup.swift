import KyuobAudio
import Speech
import SwiftUI

struct SongEnvironment {
  let inventory: Engine.Inventory
  let tools: Bool
  let cmake: Bool
  let space: String

  init(root: URL = Engine.root) {
    inventory = Engine.inventory(at: root)
    let fm = FileManager.default
    let developer = ["/var/db/xcode_select_link", "/Library/Developer/CommandLineTools",
                     "/Applications/Xcode.app/Contents/Developer"]
    tools = developer.contains {
      fm.isExecutableFile(atPath: $0 + "/usr/bin/git") &&
      (fm.isExecutableFile(atPath: $0 + "/usr/bin/clang") ||
       fm.isExecutableFile(atPath: $0 + "/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang"))
    }
    cmake = ["/opt/homebrew/bin/cmake", "/usr/local/bin/cmake", "/opt/local/bin/cmake",
             "/Applications/CMake.app/Contents/bin/cmake"]
      .contains { fm.isExecutableFile(atPath: $0) }
    let bytes = try? fm.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeAvailableCapacityKey])
    space = bytes?.volumeAvailableCapacity.map {
      ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
    } ?? "확인 불가"
  }

  static func installCommand(resources: URL?) -> String? {
    guard let base = resources?.appendingPathComponent("setup"),
      ["install.sh", "models.sh", "models.sha256"].allSatisfy({
        let f = base.appendingPathComponent($0)
        return (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
      }) else { return nil }
    let path = base.appendingPathComponent("install.sh").path
    guard path.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
    let search = "/Applications/CMake.app/Contents/bin:/opt/homebrew/bin:/usr/local/bin:/opt/local/bin"
    return "/usr/bin/env PATH=\"$PATH:\(search)\" /bin/bash '" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  enum SpeechState: String {
    case checking = "확인 중…", system = "macOS 26 이상 필요", unsupported = "이 Mac에서 사용 불가"
    case missing = "한국어 음성 데이터 필요", ready = "사용 가능"
  }
  static func speechStatus() async -> SpeechState {
    guard #available(macOS 26, *) else { return .system }
    guard SpeechTranscriber.isAvailable else { return .unsupported }
    let installed = await SpeechTranscriber.installedLocales
    if installed.contains(where: { $0.language.languageCode?.identifier == "ko" }) { return .ready }
    return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ko_KR")) == nil ? .unsupported : .missing
  }
}

struct SongSetup: View {
  @Bindable var s: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var env: SongEnvironment
  @State private var speech = SongEnvironment.SpeechState.checking
  @State private var loadingSpeech = false
  @State private var speechMessage = ""
  @State private var message = ""
  @State private var copied = false
  @State private var reinstall = false
  @State private var checking = false
  @State private var tab: Int
  @State private var revision = 0
  private let command = SongEnvironment.installCommand(resources: Bundle.main.resourceURL)
  private let accent = Color(red: 0.49, green: 0.91, blue: 0.8)

  init(s: Studio, environment: SongEnvironment = SongEnvironment(), tab: Int = 0) {
    self.s = s
    _env = State(initialValue: environment)
    _tab = State(initialValue: tab)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Image(systemName: "waveform").font(.title).foregroundStyle(accent)
        Text(s.ready ? "노랫결 설정" : "노랫결 시작하기").font(.title2.bold())
        Spacer()
        Text(s.ready ? "엔진 설치됨" : "엔진 설치 필요").foregroundStyle(s.ready ? accent : .orange)
      }
      Picker("설정 항목", selection: $tab) {
        Text("음악 엔진").tag(0)
        Text("첫 곡과 발음 대조").tag(1)
        Text("보관함과 앱 정보").tag(2)
      }.pickerStyle(.segmented).labelsHidden()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          switch tab {
          case 1: guide
          case 2: storage
          default: engine
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
          .lineSpacing(3).textSelection(.enabled)
      }.id(tab)
      Divider()
      HStack {
        Button("설치 다시 확인") { refresh(notify: true) }.disabled(checking || loadingSpeech)
        Spacer()
        Button(s.ready ? "닫기" : "먼저 둘러보기") { dismiss() }
          .keyboardShortcut(.cancelAction)
        if tab == 0 && (!s.ready || reinstall), let command {
          Button(copied ? "복사 완료 · 터미널에 붙여넣기" : "설치 명령어 복사") {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            copied = pasteboard.setString(command, forType: .string)
            message = copied ? "" : "복사하지 못했어요. 다시 시도하세요."
          }.buttonStyle(Action(primary: true))
        }
      }
    }.padding(24).frame(width: 668, height: 568)
      .background(Color(red: 0.09, green: 0.103, blue: 0.13))
      .buttonStyle(Action()).preferredColorScheme(.dark)
      .task(id: revision) { speech = await SongEnvironment.speechStatus() }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        if !checking { refresh() }
      }
  }

  private func refresh(notify: Bool = false) {
    speechMessage = ""
    env = SongEnvironment()
    s.refreshEngine(env.inventory.ready)
    copied = false
    message = notify ? (s.ready ? "설치 파일을 확인했습니다." : "설치가 끝나지 않았어요. 터미널에서 설치 결과를 확인하세요.") : ""
    revision += 1
  }

  @ViewBuilder private var engine: some View {
    if !message.isEmpty { Text(message).foregroundStyle(accent) }
    Text("ACE-Step 1.5로 이 Mac에서 작곡하고 발음을 고칩니다. API 키나 음악 서비스 구독은 필요 없어요.")
    VStack(alignment: .leading, spacing: 9) {
      row("음악 엔진", env.inventory.executables ? (env.inventory.current ? "버전 일치" : "다시 설치 필요") : "설치 필요")
      row("모델 파일", "\(env.inventory.modelCount) / \(env.inventory.total)개")
      if !s.ready {
        row("Git과 Apple 개발 도구", env.tools ? "찾음" : "설치 경로 확인 필요")
        row("CMake", env.cmake ? "찾음" : "설치 경로 확인 필요")
      }
      row("남은 저장 공간", env.space)
    }.padding(14).background(.white.opacity(0.06), in: .rect(cornerRadius: 12))
    if s.ready {
      Text("‘예시 가사와 설정’으로 시작하거나 ‘새 노래’에서 직접 가사를 써 보세요. 모델 파일은 노래를 만들 때마다 검사합니다.")
      HStack {
        Button("모델 파일 검사") { checking = true }.disabled(checking)
        if checking { ProgressView().controlSize(.small) }
        Button("첫 곡 만드는 법") { tab = 1 }
      }
      .task(id: checking) {
        guard checking else { return }
        let task = Task.detached(priority: .utility) { try Engine.check() }
        let result = await withTaskCancellationHandler { await task.result } onCancel: { task.cancel() }
        checking = false
        guard !Task.isCancelled else { return }
        switch result {
        case .success: message = "엔진 버전과 모델 파일 4개를 확인했습니다."
        case .failure: message = "모델 파일을 확인할 수 없어요. 보관함을 백업하고 설치 안내를 확인하세요."
        }
      }
      DisclosureGroup("다시 설치하는 방법", isExpanded: $reinstall) { install }
    } else {
      install
    }

  }

  @ViewBuilder private var install: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("한 번만 설치하면 됩니다").font(.headline)
      Text("1. 앱을 응용 프로그램 폴더에서 여세요. 개발 도구가 없다면 터미널에서 xcode-select --install 명령을 실행하세요. CMake 앱은 응용 프로그램 폴더에 넣어 주세요.")
      Link("CMake 다운로드 ↗", destination: URL(string: "https://cmake.org/download/")!).buttonStyle(.link)
      Text("2. 아래 명령어를 복사해 터미널에 붙여 넣고 확인 후 Return을 누르세요. GitHub와 Hugging Face에서 엔진 소스와 모델 약 4.38GB를 받습니다. 빌드 공간도 필요해요.")
      Text("3. 설치가 끝나면 앱으로 돌아와 ‘설치 다시 확인’을 누르세요.")
      if command == nil {
        Text("앱에서 설치 도구를 찾지 못했어요. 배포 파일의 ‘시작하기.txt’를 확인하세요.").foregroundStyle(.orange)
      }
    }.font(.callout)
  }

  @ViewBuilder private var guide: some View {
    Text("첫 곡 만들기").font(.headline)
    Text("‘예시 가사와 설정’을 누른 뒤 ‘노래 만들기’를 선택하세요. 직접 쓸 때는 곡의 분위기와 악기, 표시용 가사, 가창용 표기를 모두 채워 주세요.")
    Text("표시용 가사는 그대로 두고, 가창용 표기에서 ‘밤 10시’를 ‘밤 열 시’로 고쳐 보세요. 파형에서 해당 구간을 선택한 뒤 ‘교정본 만들기’를 누르면 별도 버전이 저장됩니다.")
    Divider()
    row("기기 내 한국어 인식", speech.rawValue)
    if #available(macOS 26, *), speech == .missing {
      Button(loadingSpeech ? "다운로드 중…" : "Apple에서 한국어 음성 데이터 받기") {
        loadingSpeech = true
        speechMessage = ""
        Task {
          defer { loadingSpeech = false }
          do {
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ko_KR"))
            else { speech = .unsupported; return }
            let module = SpeechTranscriber(locale: locale, preset: .transcription)
            try await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
            speech = await SongEnvironment.speechStatus()
            if speech == .missing { speechMessage = "설치가 완료되지 않았어요. 잠시 후 다시 확인하세요." }
          } catch { speechMessage = "인터넷 연결과 저장 공간을 확인하고 다시 시도하세요." }
        }
      }.disabled(loadingSpeech)
      if !speechMessage.isEmpty { Text(speechMessage).foregroundStyle(.orange) }
    }
    Text("macOS 26 이상에서 한국어 음성 데이터가 필요해요. 15초 이내 구간과 기대하는 문구를 지정하고 ‘기기에서 대조’를 누르세요. 받아쓰기가 없어도 작곡할 수 있습니다.")
    Text("Astra 요청문 복사 · 선택 사항").font(.headline)
    Text("복사할 때는 음원을 보내지 않습니다. 오디오 입력과 로컬 파일 접근을 지원하는 Astra 대화에 전용 스킬이 필요합니다. 경로와 구간을 확인한 뒤 붙여 넣으세요. 요청하면 허용한 구간이 외부에서 처리됩니다.")
    Link("Astra 스킬 안내 ↗", destination: URL(string: "https://github.com/kyuob/SongWeave/tree/main/skills/astra-korean-audio")!)
  }

  @ViewBuilder private var storage: some View {
    row("노랫결", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "개발 빌드")
    row("남은 저장 공간", env.space)
    Text("완성한 곡과 교정본은 이 Mac에 자동 저장됩니다. 보관함에는 음성과 가사가 들어 있습니다. 앱을 닫기 전에 작성 중인 초안을 따로 보관하세요.")
    Text(s.library.path).font(.callout).foregroundStyle(.secondary)
    Button("보관함 폴더 열기") { NSWorkspace.shared.open(s.library) }
      .disabled(!FileManager.default.fileExists(atPath: s.library.path))
    Text("엔진을 다시 설치할 때도 보관함 폴더는 지우지 마세요. 모델 검사에 실패하면 설치 도구가 보고한 손상 파일만 별도로 옮기고 다시 설치하세요.")
    Button(updateText("업데이트 확인…", "Check for Updates…"), systemImage: "arrow.down.circle") {
      // An attached setup sheet would prevent the update panel from restarting the app.
      dismiss()
      UpdateWindow.shared.open()
    }.disabled(checking || loadingSpeech)
  }

  private func row(_ title: String, _ value: String) -> some View {
    HStack { Text(title); Spacer(); Text(value).foregroundStyle(.secondary) }
  }
}
