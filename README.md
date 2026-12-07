# Claude 사용량 (macOS 메뉴 막대 앱 + 위젯)

Claude 구독의 사용 한도를 맥 메뉴 막대에서 바로 보는 작은 앱입니다.
메뉴 막대에는 5시간 한도 막대와 퍼센트가 뜨고, 누르면 주간 한도와 모델별 한도, 초기화까지 남은 시간이 나옵니다.

Anthropic이 만든 공식 앱이 아닙니다. 개인이 쓰려고 만든 도구입니다.

## 보이는 것

메뉴 막대:

```
[██████░░░░] 58%
```

눌렀을 때:

```
5시간  [████████████░░░░░░░░]  58%   12/7 20:30 / 4시간 33분
주간   [████████░░░░░░░░░░░░]  42%   12/10 23:00 / 3일 7시간
Fable  [█████████████████░░░]  84%   12/10 23:00 / 3일 7시간
12/7 15:58 기준
────────────────
Claude 설정에서 사용량 열기
지금 새로 고침
로그인할 때 자동 실행
종료
```

- **막대 색**: 메뉴 막대의 막대는 50% 미만 초록, 75% 미만 노랑, 그 이상 빨강입니다. 메뉴 안의 막대는 Claude 주황색입니다.
- **줄 읽는 법**: 이름, 막대, 사용률, 초기화 시각 / 초기화까지 남은 시간 순서입니다.
- **줄 이름**: `5시간`은 5시간 한도, `주간`은 전체 주간 한도, `Fable` 같은 모델 이름은 그 모델의 주간 한도입니다.
- **한도 줄을 누르면**: Claude 설정의 사용량 화면이 열립니다.
- **Claude 설정에서 사용량 열기**: Claude 데스크탑 앱의 설정 > 사용량 화면을 바로 엽니다. 데스크탑 앱이 없으면 브라우저로 claude.ai의 같은 화면을 엽니다.
- **갱신 주기**: 5분마다 새 값을 받아 옵니다. 남은 시간은 20초마다 다시 계산합니다.
- **바탕화면 위젯**: 같은 값을 보여 주는 WidgetKit 위젯(작은 크기·중간 크기)이 함께 들어 있습니다.

## 동작 방식

1. Claude Code가 맥 키체인에 저장해 둔 로그인 정보(`Claude Code-credentials`)에서 토큰을 읽습니다.
2. 그 토큰으로 `https://api.anthropic.com/api/oauth/usage`를 조회합니다.
3. 받은 값을 `~/.claude/usage-widget.json`에 쓰고, 메뉴 막대 항목과 위젯이 이 파일을 읽어 그립니다.

토큰은 조회 한 번 동안만 메모리에 있고, 파일이나 로그에 남기지 않습니다. Anthropic 서버 말고 다른 곳으로는 아무것도 보내지 않습니다.

## 알아 둘 점

- **비공식 주소를 씁니다.** 위 사용량 주소는 공개 문서에 없는 주소라, Anthropic이 바꾸거나 막으면 앱이 값을 못 받아 옵니다.
- **Claude Code 로그인이 필요합니다.** 이 맥에서 Claude Code에 구독 계정으로 로그인한 적이 있어야 합니다. API 키만 쓰는 경우에는 동작하지 않습니다.
- **키체인 허용 창이 뜹니다.** 처음 실행할 때 키체인 접근을 묻는 창이 한 번 뜹니다. "항상 허용"을 누르면 다시 묻지 않습니다.
- **로그인이 만료되면** 메뉴에 안내가 뜹니다. Claude Code를 한 번 쓰면 토큰이 갱신되어 다시 조회됩니다.

## 설치

필요한 것:

- macOS 14 이상
- Xcode
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Apple 개발자 계정의 팀 ID (무료 계정도 됩니다)

순서:

```bash
git clone https://github.com/heejung0413/claude-usage-widget.git
cd claude-usage-widget

# 자기 팀 ID를 넣습니다
cp Config/Local.xcconfig.example Config/Local.xcconfig
open -e Config/Local.xcconfig

./install.sh
```

`install.sh`는 Xcode 프로젝트를 만들고, 빌드해서 `/Applications/ClaudeUsage.app`으로 설치한 뒤 실행합니다. 빌드가 실패하면 `build.log`를 보세요.

바탕화면 위젯은 바탕화면 우클릭 → 위젯 편집 → "Claude 사용량"에서 추가합니다.

## 지우기

```bash
pkill -x ClaudeUsage
rm -rf /Applications/ClaudeUsage.app
rm -f ~/.claude/usage-widget.json
```

자동 실행을 켜 둔 경우, 지우기 전에 메뉴에서 "로그인할 때 자동 실행"을 끄세요.

## 폴더 구성

| 경로 | 내용 |
| --- | --- |
| `App/ClaudeUsageApp.swift` | 메뉴 막대 항목과 메뉴 |
| `App/UsageFetcher.swift` | 키체인에서 토큰을 읽어 사용량을 조회 |
| `Shared/UsageStore.swift` | 값 파일을 읽는 공용 코드 |
| `Widget/` | 바탕화면 위젯 |
| `Config/` | 서명 설정 (팀 ID는 `Local.xcconfig`에 두고 커밋하지 않음) |
| `project.yml` | XcodeGen 프로젝트 정의 |
