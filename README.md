# 해봄로그 (@haebom.log) — GitHub Pages 통합 링크 허브

스레드·인스타그램 인앱 브라우저 유입을 대표 자산과 추천템으로 전환하기 위한 **유지비 0원 정적 링크 허브**입니다.  
빌드 도구와 백엔드 없이 순수 `HTML + CSS + JS + JSON`으로 구성되어, 파일 업로드만으로 바로 동작합니다.

---

## 파일 구조

```text
linkhub/
├── index.html          # 시맨틱 마크업, OG 메타 태그, W 차트 SVG 폴백
├── styles.css          # 모바일 퍼스트(360~430px), 데스크톱 중앙 520px 컨테이너
├── app.js              # items.json 로드, 스마트 번호 검색, 딥링크, UTM 처리
├── items.json          # 브랜드 설정 + 대표 자산 + 링크 아이템 데이터 (이 파일만 수정)
├── assets/
│   └── profile-w.png   # 프로필 이미지 (없으면 인라인 W 차트 SVG 자동 표시)
└── README.md
```

---

## 1. GitHub Pages 배포 3단계 (새 계정 기준)

1. **새 저장소(Repository) 생성**
   - [GitHub 가입](https://github.com/signup) 후 로그인 → 오른쪽 상단 `+` → `New repository`
   - 저장소 이름을 **`[본인아이디].github.io`**로 만들면 `https://[본인아이디].github.io`로 바로 열립니다.  
     *(또는 `links` 같은 이름으로 만들면 `https://[본인아이디].github.io/links/`로 열립니다.)*
   - 공개 범위는 **Public** 선택 후 생성.
2. **파일 업로드**
   - 생성된 저장소에서 `Add file` → `Upload files` 클릭
   - 이 폴더 안의 `index.html`, `styles.css`, `app.js`, `items.json`, `assets/` 폴더를 통째로 끌어다 놓고 `Commit changes` 클릭.
3. **GitHub Pages 활성화**
   - 저장소 상단 `Settings` → 왼쪽 메뉴 `Pages`
   - `Build and deployment` → `Source`: **Deploy from a branch** → Branch: `main` / `/ (root)` 선택 후 **Save**
   - 1~2분 뒤 상단에 표시되는 `https://...github.io` 주소로 접속 확인!

---

## 2. 새 항목 10초 추가 가이드 (`items.json`)

HTML이나 JS를 건드릴 필요 없이 **`items.json`** 파일만 수정하면 됩니다.

### 브랜드 정보 / 소셜 핸들 확정 시
`site` 항목에서 `@REPLACE_HANDLE`만 실제 계정 아이디로 바꾸세요.

### 새 링크 아이템 추가 시
`items` 배열 맨 위(또는 아래)에 아래 객체 1개만 추가하세요.

```json
{
  "id": "07",
  "title": "새로 소개할 툴 또는 추천템 제목",
  "summary": "한 줄 핵심 설명 (모바일에서 보기 좋게 40자 내외 추천)",
  "category": "pick",
  "platform": "coupang",
  "tags": ["추천템", "책상장비"],
  "badge": "직접 사용",
  "updatedAt": "2026-12-26",
  "isAffiliate": true,
  "pinned": false,
  "ctaLabel": "쿠팡에서 보기",
  "url": "https://link.coupang.com/a/실제_단축링크"
}
```

- **3사 제휴 플랫폼(`platform`) 지원**: `"coupang"`(쿠팡) / `"toss"`(토스쇼핑) / `"naver"`(네이버)를 지정하면 카드에 플랫폼 미니 배지가 자동 표시되고, 현재 목록에 실제로 들어 있는 플랫폼의 대가성 고지 문구만 상단 배너에 자동 조합됩니다. 3사 모두 임의 UTM 없이 원본 단축 링크를 그대로 유지합니다.
- **준비 중인 항목 숨기기**: 아직 링크가 없는 샘플이나 준비 중인 항목에 `"hidden": true`를 추가하면 화면에서 자동으로 숨겨집니다.
- **프로필 이미지 교체**: `assets/profile-w.png` 파일을 넣으면 자동으로 적용됩니다.

---

## 3. 딥링크 활용법 (스레드·인스타 스토리용)

- 특정 번호 바로 열기 (강조 테두리 표시): `https://내주소.github.io/?q=01`
- 특정 키워드 검색 상태로 열기: `https://내주소.github.io/?q=자동화`
- 특정 태그 필터 활성화 상태로 열기: `https://내주소.github.io/#tag=AI툴`

---

## 4. 추후 `/picks` (추천템 전용 페이지) 분리 방법

나중에 제휴 추천템 클릭 비중이 커져 허브를 분리하고 싶을 때는 새 저장소를 팔 필요 없이 같은 저장소 안에서 분리할 수 있습니다.

1. 저장소 안에 `picks/` 폴더를 만들고 `index.html`을 복사합니다.
2. `picks/index.html`에서 CSS/JS 경로를 `../styles.css`, `../app.js`로 연결하고 `DATA_URL`을 `../items.json`으로 읽되, `category === "pick"` 항목만 필터링하도록 1줄만 추가합니다.
3. 그러면 메인 허브(`https://아이디.github.io/`)와 추천템 전용 허브(`https://아이디.github.io/picks/`)가 하나의 `items.json`으로 동시에 운영됩니다.
