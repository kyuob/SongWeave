# SongWeave · 노랫결

Create a Korean song on an Apple Silicon Mac. Keep the written lyrics intact while adjusting what the singer should pronounce. Compare and export a new version of a selected passage. The interface is in Korean.

**1.0.1 · [MIT License](LICENSE) · © 2026 kyuob.** SongWeave, its local audio tools, LyricSplice and the bundled Astra skill are MIT-licensed. See [component notes](NOTICE.md) for external dependencies.

In 1.0.1, **새 노래** (New Song) clears the style prompt, lyrics and singing guide. **이전 초안** (Previous Draft) lets you return to your last unfinished song during the same session.

## 빠른 시작

설치용 [DMG와 ZIP](https://github.com/kyuob/SongWeave/releases/tag/v1.0.1)을 내려받거나 아래 명령으로 직접 빌드할 수 있습니다. 업데이트 전에는 작성 중인 가사를 따로 보관하고 앱을 종료하세요.

이 소스 폴더만으로 앱과 테스트를 빌드할 수 있습니다. Apple Silicon Mac과 Xcode 26 이상의 Swift 도구를 사용하세요. 앱의 최소 버전은 macOS 15이며 기기 내 받아쓰기는 macOS 26 이상과 설치된 한국어 음성 자산을 사용합니다.

```sh
bash scripts/test.sh
bash scripts/build.sh
```

음악을 생성할 Mac에 엔진이 없으면 CMake와 Git을 준비하고 다음 명령을 한 번 실행하세요. 약 4.38GB의 가중치와 별도 빌드 공간이 필요합니다. 설치 중 GitHub와 Hugging Face에 접속합니다. 모델과 외부 실행기는 배포 파일에 포함하지 않습니다.

```sh
bash setup/install.sh
scripts/kyuob-audio doctor
open "output/SongWeave.app"
```

1. **새 노래**를 누르면 곡의 분위기와 악기, 표시용 가사, 가창용 표기가 비워집니다. 직접 입력하거나 **예시 가사와 설정**을 선택한 뒤 **노래 만들기**를 누릅니다.
2. 파형에서 고칠 위치를 정하고 가창용 표기를 수정합니다. 예시 곡의 첫 4초에서 ‘밤 10시’를 ‘밤 열 시’로 바꿔 볼 수 있습니다.
3. **교정본 만들기**를 누릅니다. 표기 교정은 기존 오디오 코드와 시드를 사용합니다. 자유 재생성은 악기와 멜로디도 바꿀 수 있으며 원래의 가창 코드를 유지하지 않습니다. 두 방식 모두 구간 밖 샘플을 보존합니다.
4. 이전 버전과 교정본을 비교하고 **WAV 저장**으로 선택한 버전 전체를 내보냅니다. 완성된 프로젝트는 자동으로 보관됩니다.

작성하다가 다른 곡을 열었다면 **이전 초안**으로 돌아갈 수 있습니다. 앱을 닫기 전까지 직전 초안 한 개만 기억합니다. 보관함의 곡을 바탕으로 새 곡을 만들려면 **복제해 작곡**을 누르세요.

## Optional tools

The local engine, song creation and pronunciation revisions work without a model API key. The CLI accepts `help`, `doctor`, `make`, `fix` and excerpt analysis commands. Use `scripts/kyuob-audio help` for the arguments. To check the harness after installing the engine, run `python3 Packages/kyuob-audio/check.py`.

The optional [audio skill](skills/astra-korean-audio/SKILL.md) requires a compatible Astra session with audio input, local CLI access and an explicit request for each excerpt. Run it from this source root. The app only copies the request. Opening a project or clicking copy never starts an API call. Confirm the content, rights, hashes and time span before sending anything. If local ASR and the direct audio reading disagree, keep the result undecided.

[Privacy](PRIVACY.md) · [Engine and dependencies](NOTICE.md) · [Build and tests](CONTRIBUTING.md)
