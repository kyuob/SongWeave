# SongWeave · 노랫결

Create a Korean song on an Apple Silicon Mac. Keep the written lyrics intact while adjusting what the singer should pronounce. Compare and export a new version of a selected passage. The interface is in Korean.

**1.2.1 · [MIT License](LICENSE) · © 2026 kyuob.** SongWeave, its local audio tools, LyricSplice and the bundled Astra skill are MIT-licensed. See [component notes](NOTICE.md) for external dependencies.

Choose a song length from 10 seconds to 10 minutes. Use the trash button beside a version in **내 보관함** (My Library) to move just that project to the Mac Trash.

## 처음 사용하는 분께

응용 프로그램 폴더에서 노랫결을 여세요. 처음 설치할 때는 **ACE-Step 초기 설정**을 따라가세요. **⌘,**로 언제든 설정을 다시 열 수 있습니다. 앱에 설치 스크립트가 들어 있어 설치 디스크를 꺼내도 됩니다.

1. **음악 엔진**에서 개발 도구와 CMake, 모델 파일 수와 남은 공간을 확인하세요. Git과 CMake는 일반적인 설치 경로를 기준으로 표시합니다.
2. **설치 명령어 복사**를 누르고 터미널에서 명령을 확인한 뒤 실행하세요. 설치는 사용자가 직접 시작합니다. 모델 약 4.38GB와 빌드 공간이 필요합니다.
3. **설치 다시 확인**을 누르세요. **모델 파일 검사**로 다운로드한 파일의 무결성을 확인할 수 있습니다. 노래를 만들 때도 자동으로 검사합니다.
4. **첫 곡과 발음 대조**에서 한국어 음성 데이터를 확인하세요. 지원되는 Mac에서는 필요한 데이터를 Apple에서 받을 수 있습니다. 음악을 만들 때는 받아쓰기나 Astra가 필요 없습니다.

## 빠른 시작

설치용 [DMG와 ZIP](https://github.com/kyuob/SongWeave/releases/tag/v1.2.1)을 내려받거나 아래 명령으로 직접 빌드할 수 있습니다. 업데이트 전에는 작성 중인 가사를 따로 보관하고 앱을 종료하세요.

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

**길이**에서 10초부터 10분까지 설정할 수 있습니다. 초 단위를 클릭해 원하는 길이를 고르고 화살표로 5초씩 조절하세요. 긴 곡은 생성에 시간과 메모리가 더 필요하고 실제 길이는 설정과 조금 다를 수 있습니다.

작성하다가 다른 곡을 열었다면 **이전 초안**으로 돌아갈 수 있습니다. 앱을 닫기 전까지 직전 초안 한 개만 기억합니다. 보관함의 곡을 바탕으로 새 곡을 만들려면 **복제해 작곡**을 누르세요.

왼쪽 **내 보관함**에서 곡 오른쪽의 휴지통 버튼을 누르고 버전과 저장 시각을 확인하세요. **휴지통으로 이동**을 누르면 해당 프로젝트 폴더만 이동합니다. 되돌리려면 Finder의 휴지통에서 **되돌려 놓기**를 선택한 뒤 보관함을 새로 고치세요.

## Optional tools

The local engine, song creation and pronunciation revisions work without a model API key. The CLI accepts `help`, `doctor`, `make`, `fix` and excerpt analysis commands. Use `scripts/kyuob-audio help` for the arguments. To check the harness after installing the engine, run `python3 Packages/kyuob-audio/check.py`.

The optional [audio skill](skills/astra-korean-audio/SKILL.md) requires a compatible Astra session with audio input, local CLI access and an explicit request for each excerpt. Run it from this source root. The app only copies the request. Opening a project or clicking copy never starts an API call. Confirm the content, rights, hashes and time span before sending anything. If local ASR and the direct audio reading disagree, keep the result undecided.

[Privacy](PRIVACY.md) · [Engine and dependencies](NOTICE.md) · [Build and tests](CONTRIBUTING.md)

## 업데이트

노랫결은 실행할 때 GitHub에서 새 버전을 확인합니다. 변경 내역을 읽고 **이 버전 건너뛰기**, **나중에 알리기**, **업데이트 설치** 중 하나를 선택하세요. 건너뛰기는 해당 버전에만 적용됩니다. 나중에 알리기를 누르면 다음 실행 때 다시 묻습니다. 메뉴의 **업데이트 확인…**에서는 건너뛴 버전도 직접 설치할 수 있습니다.

자동 설치는 기본으로 꺼져 있습니다. 켜면 다음 실행부터 새 버전의 ZIP과 앱 서명, 공증을 검증하고 앱을 교체한 뒤 다시 엽니다. 생성·재생 중이거나 곡이나 초안이 열려 있으면 자동 재시작을 미룹니다. 작성 중인 가사는 설치 전에 따로 보관하세요.

SongWeave checks GitHub at launch. Review the notes, skip just this version, ask again at the next launch or install and reopen now. **Check for Updates…** also shows skipped versions. Enable automatic installation to verify and install updates at launch. Work in progress postpones automatic restarts. Keep a copy of unfinished lyrics.

### Packaging an automatic update

Publish a stable `vMAJOR.MINOR.PATCH` release on GitHub with `SongWeave-MAJOR.MINOR.PATCH-arm64.zip` and the matching DMG. The ZIP must contain only regular files under `SongWeave.app/Contents/`, stored without compression, symlinks, directory entries, extra fields or data descriptors. Preserve the stapled ticket. Use the same Developer ID and bundle identifier as the running app. Test the ZIP with the update reader before publishing.
