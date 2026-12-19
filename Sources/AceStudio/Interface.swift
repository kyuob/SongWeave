import KyuobAudio
import SwiftUI

private let mint = Color(red: 0.49, green: 0.91, blue: 0.8)
private let secondary = Color(white: 0.72)
private let base = Color(red: 0.09, green: 0.103, blue: 0.13)
private let well = Color.white.opacity(0.055)
private let peach = Color(red: 1, green: 0.76, blue: 0.58)

struct Action: ButtonStyle {
  var primary = false
  func makeBody(configuration c: Configuration) -> some View {
    ActionBody(c: c, primary: primary)
  }
  struct ActionBody: View {
    let c: ButtonStyle.Configuration
    let primary: Bool
    @Environment(\.isEnabled) var enabled
    @State var hover = false
    var body: some View {
      c.label.font(.system(size: 13, weight: .semibold))
        .foregroundStyle(primary ? base : Color.white)
        .padding(.horizontal, 14).frame(height: 35)
        .background(
          primary ? mint : Color.white.opacity(hover ? 0.15 : 0.085), in: .rect(cornerRadius: 9)
        )
        .opacity(!enabled ? 0.38 : (c.isPressed ? 0.66 : 1))
        .onHover { hover = $0 }
    }
  }
}

struct StudioView: View {
  @Bindable var s: Studio
  @State private var pendingTrash: Entry?
  var editing: Bool { s.opened != nil }
  var body: some View {
    HStack(spacing: 0) {
      shelf.frame(width: 222).background(Color.black.opacity(0.21)).disabled(s.busy)
      Divider()
      VStack(spacing: 0) {
        HStack(spacing: 12) {
          Text(editing ? s.song.heading : "새 노래 만들기").font(.system(size: 24, weight: .bold))
            .lineLimit(1)
          Spacer()
          if editing {
            Button {
              s.compose(.copy)
            } label: {
              Label("복제해 작곡", systemImage: "plus.square.on.square")
            }
            Button {
              s.save()
            } label: {
              Label("WAV 저장", systemImage: "square.and.arrow.down")
            }
          } else {
            Button {
              s.compose(.sample)
            } label: {
              Label("예시 가사와 설정", systemImage: "music.note.list")
            }
          }
        }.padding(.horizontal, 26).frame(height: 72).disabled(s.busy)
        Divider()
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            if editing { timeline } else { settings }
            lyrics
            if editing { revision }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 26).padding(
            .vertical, 20)
        }.disabled(s.busy)
        Divider()
        footer
      }
    }
    .frame(minWidth: 1090, minHeight: 740).background(base).foregroundStyle(Color.white)
    .buttonStyle(Action()).tint(mint).preferredColorScheme(.dark)
    .sheet(isPresented: $s.showSetup) { SongSetup(s: s) }
    .alert(
      "이 버전을 휴지통으로 옮길까요?",
      isPresented: Binding(get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } }),
      presenting: pendingTrash
    ) { item in
      Button("취소", role: .cancel) {}
      Button("휴지통으로 이동", role: .destructive) { s.trash(item) }
    } message: { item in
      let date = item.date.formatted(date: .numeric, time: .standard)
      let version = item.revised ? "교정본" : "원곡"
      Text("""
        ‘\(item.title)’ · \(version) · \(date)
        이 버전의 프로젝트 폴더만 이동합니다. 다른 버전과 따로 내보낸 WAV는 그대로 남습니다.
        """)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      s.refreshEngine()
    }
  }
  var shelf: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 9) {
        Image(systemName: "waveform").font(.system(size: 21, weight: .heavy)).foregroundStyle(mint)
        Text(AppIdentity.name).font(.system(size: 22, weight: .heavy, design: .rounded))
          .lineLimit(1).minimumScaleFactor(0.85)
      }.frame(height: 38)
      Button {
        s.compose()
      } label: {
        Label("새 노래", systemImage: "plus").frame(maxWidth: .infinity)
      }.buttonStyle(Action(primary: true))
      if s.previousDraft != nil {
        Button {
          s.compose(.previousDraft)
        } label: {
          Label("이전 초안", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
        }.help("앱을 닫기 전까지 직전의 작성 내용을 다시 엽니다.")
      }
      HStack {
        Text("내 보관함").font(.headline)
        Spacer()
        Button {
          s.refresh()
        } label: {
          Image(systemName: "arrow.clockwise")
        }.help("새로 고침").buttonStyle(.plain)
      }.padding(.top, 8)
      ScrollView {
        VStack(spacing: 7) {
          if s.entries.isEmpty {
            Text("완성한 곡과 교정본이\n이 Mac에 자동 저장됩니다.").fixedSize(horizontal: false, vertical: true)
              .foregroundStyle(secondary).padding(.top, 10)
          }
          ForEach(s.entries) { item in
            Button {
              s.select(item.id)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                  .padding(.trailing, 25)
                HStack(spacing: 5) {
                  Text(item.revised ? "교정" : "원곡").foregroundStyle(item.revised ? mint : peach)
                  Text(
                    item.date,
                    format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute().second()
                  ).foregroundStyle(secondary)
                }.font(.system(size: 11)).monospacedDigit()
              }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background(
                  item.fileID == s.opened?.fileID ? mint.opacity(0.14) : well,
                  in: .rect(cornerRadius: 9))
            }.buttonStyle(.plain)
              .overlay(alignment: .topTrailing) {
                Button {
                  pendingTrash = item
                } label: {
                  Image(systemName: "trash").foregroundStyle(secondary)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(3)
                  .help("이 버전을 휴지통으로 이동")
                  .accessibilityLabel("\(item.title) \(item.revised ? "교정본" : "원곡") 휴지통으로 이동")
              }
          }
        }
      }
      Button {
        s.choose()
      } label: {
        Label("저장한 곡 열기", systemImage: "folder").frame(maxWidth: .infinity)
      }
      Divider()
      Button { s.showSetup = true } label: {
        Label(s.ready ? "설정 및 도움말" : "ACE-Step 초기 설정", systemImage: "gearshape")
          .frame(maxWidth: .infinity)
      }.help("설정 열기 (⌘,)")
      Label(s.ready ? "ACE-Step 1.5  ·  이 Mac" : "로컬 엔진 설치 필요",
            systemImage: s.ready ? "checkmark.circle" : "arrow.down.circle")
        .foregroundStyle(s.ready ? mint : peach).font(.callout)
    }.padding(.horizontal, 16).padding(.vertical, 18)
  }
  var settings: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text("곡의 분위기와 악기").font(.headline)
      editor($s.song.style).frame(height: 80)
      HStack(spacing: 18) {
        Group {
          Text("길이").foregroundStyle(secondary)
          HStack(spacing: 6) {
            Menu {
              let presets = [10, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 360, 420, 480, 540, 600]
              ForEach(presets, id: \.self) { seconds in
                let minutes = seconds >= 60 ? "\(seconds / 60)분" : ""
                let remainder = seconds % 60 == 0 ? "" : "\(seconds % 60)초"
                Button([minutes, remainder].filter { !$0.isEmpty }.joined(separator: " ")) {
                  s.song.seconds = seconds
                }
              }
            } label: {
              Text("\(s.song.seconds)초")
            }.menuStyle(.borderlessButton).help("곡 길이 선택")
            Stepper("곡 길이", value: $s.song.seconds, in: Song.durationRange, step: 5)
              .labelsHidden().accessibilityValue("\(s.song.seconds)초").help("5초씩 조절")
          }
          Divider().frame(height: 17)
          Text("빠르기").foregroundStyle(secondary)
          Stepper("\(s.song.bpm) BPM", value: $s.song.bpm, in: 40...200)
        }.fixedSize()
        Spacer()
        Text("시드  \(String(s.song.seed))").foregroundStyle(secondary)
        Button {
          s.song.vary()
        } label: {
          Label("새 변주", systemImage: "shuffle")
        }
      }.monospacedDigit()
      if s.song.seconds > 180 {
        Text("긴 곡은 생성에 시간과 메모리가 더 필요합니다. 실제 길이는 설정과 조금 다를 수 있습니다.")
          .font(.callout).foregroundStyle(secondary)
      }
    }
  }
  func editor(_ text: Binding<String>) -> some View {
    TextEditor(text: text).font(.system(size: 15)).lineSpacing(4).scrollContentBackground(.hidden)
      .padding(10).background(well, in: .rect(cornerRadius: 10)).overlay(
        RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
  }
  var lyrics: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 9) {
        HStack {
          Text("표시용 가사").font(.headline)
          Spacer()
          if editing { Label("원문 유지", systemImage: "lock").foregroundStyle(secondary) }
        }.frame(height: 35)
        editor(
          Binding(
            get: { s.song.lyrics },
            set: { lyric in
              if !editing {
                if s.song.sung == s.song.lyrics { s.song.sung = lyric }
                s.song.lyrics = lyric
              }
            })
        ).disabled(editing)
      }
      VStack(alignment: .leading, spacing: 9) {
        HStack {
          Text("가창용 표기").font(.headline)
          Spacer()
          Button("원문 복사") { s.song.sung = s.song.lyrics }
          Button {
            s.suggestion()
          } label: {
            Label("숫자 풀어쓰기", systemImage: "textformat.123")
          }
        }.frame(height: 35)
        editor($s.song.sung)
      }
    }.frame(height: editing ? 212 : 326)
  }
  var timeline: some View {
    VStack(spacing: 12) {
      HStack(spacing: 10) {
        if s.canCompare {
          Picker("버전", selection: Binding(get: { s.previous }, set: { s.chooseVersion($0) })) {
            Text("이전").tag(true)
            Text("교정").tag(false)
          }.pickerStyle(.segmented).frame(width: 145).labelsHidden()
        } else {
          Text("원곡").font(.headline).foregroundStyle(peach)
        }
        Text(String(format: "%.2f / %.2f초", s.current, s.duration)).monospacedDigit()
          .foregroundStyle(secondary)
        Spacer()
        Button {
          s.play(false)
        } label: {
          Label(s.playing ? "정지" : "전체 재생", systemImage: s.playing ? "stop.fill" : "play.fill")
        }
        Button {
          s.play(true)
        } label: {
          Label("구간 재생", systemImage: "play.square.stack")
        }.disabled(s.playing)
      }
      Wave(s: s).frame(height: 76)
      HStack(spacing: 14) {
        Text("시작").foregroundStyle(secondary)
        Slider(
          value: Binding(
            get: { s.start }, set: { s.region(min(s.end - 1, ($0 * 20).rounded() / 20), s.end) }),
          in: 0...s.duration)
        Text(String(format: "%.2f초", s.start)).frame(width: 65)
        Divider().frame(height: 16)
        Text("끝").foregroundStyle(secondary)
        Slider(
          value: Binding(get: { s.end }, set: { s.region(s.start, ($0 * 20).rounded() / 20) }),
          in: 0...s.duration)
        Text(String(format: "%.2f초", s.end)).frame(width: 65)
      }.monospacedDigit()
    }
  }
  var revision: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        Text("교정 방법").font(.headline)
        Picker("교정 방법", selection: $s.method) {
          if s.opened?.take.canAlign == true { Text("가창 표기 교정").tag(Revision.Method.aligned) }
          Text("자유 재생성").tag(Revision.Method.repaint)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 232)
        Text(
          s.method == .aligned ? "기존 곡의 박자와 구성을 기준으로 선택한 부분을 다시 부릅니다." : "악기와 멜로디, 가사가 달라질 수 있습니다."
        ).foregroundStyle(secondary).font(.callout)
      }
      Divider()
      HStack(spacing: 12) {
        TextField("선택한 구간에서 기대하는 문구", text: $s.expected).textFieldStyle(.plain).padding(10)
          .background(well, in: .rect(cornerRadius: 8)).onChange(of: s.expected) { s.reading = "" }
        Button("기기에서 대조") { s.check() }.disabled(
          s.expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || s.end - s.start > 15
        )
        Button {
          s.copyPrompt()
        } label: {
          Label("Astra 요청문 복사", systemImage: "doc.on.doc")
        }.disabled(s.end - s.start > 15).help("발음 검토용 문구만 복사합니다. 앱에서 음원을 보내지 않습니다.")
      }
      if !s.reading.isEmpty {
        Text(s.reading).textSelection(.enabled).foregroundStyle(peach)
      } else {
        Text(
          s.end - s.start > 15
            ? "발음 대조는 15초 이내로 구간을 좁혀 주세요." : "복사할 때는 음원을 보내지 않습니다. 별도 Astra 대화에서 검토를 요청하면 선택 구간이 전달됩니다."
        ).font(.callout).foregroundStyle(secondary)
      }
    }
  }
  var footer: some View {
    HStack(spacing: 14) {
      if s.busy {
        ProgressView().controlSize(.small)
        Text(s.activity)
        Spacer()
        Button("취소") { s.job?.cancel() }
      } else if !s.ready && !s.issue {
        Text("새 곡과 교정본을 만들려면 이 Mac에 ACE-Step 1.5를 설치하세요.")
          .foregroundStyle(peach).lineLimit(2)
        Spacer()
        Button("설치 다시 확인") { s.refreshEngine() }
        Button("설치 방법") { s.showSetup = true }.buttonStyle(Action(primary: true))
      } else {
        Text(
          !s.notice.isEmpty
            ? s.notice
            : editing
              ? (s.method == .aligned && !s.changed
                ? "오른쪽에서 고칠 발음을 입력하거나 숫자를 풀어 쓰세요." : "선택 구간만 바꾸고 이전 버전을 보관합니다.")
              : (!s.canSubmit ? "곡의 분위기와 가사 두 칸을 채우거나 ‘예시 가사와 설정’을 선택하세요."
                              : "가창용 표기로 부릅니다. 곡의 실제 길이는 달라질 수 있어요.")
        ).foregroundStyle(s.issue ? peach : secondary).lineLimit(2)
        Spacer()
        Button {
          s.create()
        } label: {
          Label(editing ? "교정본 만들기" : "노래 만들기", systemImage: "waveform")
        }.buttonStyle(Action(primary: true)).disabled(!s.canSubmit)
      }
    }.padding(.horizontal, 26).frame(height: 69)
  }
}

private struct Wave: View {
  let s: Studio
  var body: some View {
    Canvas { c, size in
      let w = size.width
      let h = size.height
      let u = w / s.duration
      let a = u * s.start
      let b = u * s.end
      let tint = s.previous || !s.canCompare ? peach : mint
      c.fill(Path(CGRect(x: a, y: 0, width: b - a, height: h)), with: .color(tint.opacity(0.16)))
      for (i, peak) in s.peaks.enumerated() {
        let x = CGFloat(i) * w / CGFloat(s.peaks.count)
        let d = max(2, peak * h * 0.91)
        c.fill(
          Path(CGRect(x: x, y: (h - d) / 2, width: max(1, w / 480), height: d)),
          with: .color(x >= a && x <= b ? tint : Color(white: 0.5)))
      }
      for x in [a, b, s.current * u] {
        c.fill(
          Path(CGRect(x: x, y: 0, width: 1.5, height: h)),
          with: .color(x == s.current * u ? .white : tint))
      }
    }.background(Color.black.opacity(0.19), in: .rect(cornerRadius: 8))
      .overlay(
        GeometryReader { geo in
          Color.clear.contentShape(Rectangle()).gesture(
            DragGesture(minimumDistance: 0).onChanged { v in
              let width = s.end - s.start
              let pos = min(
                s.duration - width, max(0, v.location.x / geo.size.width * s.duration - width / 2))
              s.region(pos, pos + width)
            })
        }
      ).help("파형을 클릭하거나 드래그해 선택 구간 이동")
  }
}
