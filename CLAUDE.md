# 작업 규칙 (토론 PDF 채점 판독기)

- 순수 HTML/CSS/JS(ES 모듈), 빌드 도구 없음. GitHub Pages로 배포(main 브랜치).
- API 키·비밀값은 이 공개 저장소에 절대 넣지 않는다. 학생 PDF는 브라우저 안에서만 처리한다.
- 앱 파일을 바꾸면 `index.html`과 `app.js`의 `?v=N` 버전 쿼리를 함께 올린다(캐시 갱신).

## 설정 파일 내보내기/불러오기 양식 (반드시 함께 수정)

설정 화면의 ‘설정 내보내기 / 설정 불러오기’는 `app.js`의 `toSettingsFile()` / `fromSettingsFile()`이 담당한다.
**설정 항목(학번 자릿수, 평가 영역의 이름·채점 기준·양면/단면·판독 참고 사항 등)을 추가·변경·삭제할 때마다:**

1. `SETTINGS_FILE_VERSION`을 1 올린다.
2. `toSettingsFile()`에 새 항목을 넣는다.
3. `fromSettingsFile()`에서 새 항목을 읽되, 예전 버전 파일에 그 항목이 없으면 기본값을 쓴다. 예전 파일은 계속 불러올 수 있어야 한다.
4. 아래 표와 README의 ‘설정 파일’ 절을 고친다.

| 버전 | 내용 |
|---|---|
| 1 | `format`, `version`, `exportedAt`, `idDigits`(4/5), `sections[]` = `{name, criteriaText, criteriaDraft?, layoutDefault(auto/duplex/simplex), notes}`. 영역 탭 이전 형식(`{idDigits, criteriaText, notes}`)도 ‘평가 1’로 불러옴. |
| 2 | v1 + `sections[].keywords`(파일 이름 키워드, 쉼표 구분 문자열 — 업로드 PDF를 영역에 자동 분류. 예: `1차시, 입론`). v1 파일은 빈 값. |
| 3 | v2 + `absences`(결과표 빈 번호 사유 `{"학년-반-번호": "전학"}`, 예: `"2-3-5"`). v1·v2 파일엔 없음 → 불러올 때 지금 사유를 그대로 둠. 브라우저에서는 `dpg.settings.v2`의 `absences`에 저장. |

자동 백업: `persist()`마다(1.5초 뒤) 연결한 채점 폴더에 `채점요청/설정백업.json`(= `toSettingsFile()` 그대로, 빈 설정이면 쓰지 않음). 설정이 비어 있을 때 폴더가 연결되면 `restoreFromFolder()`가 설정백업.json으로(없을 때만 request.json 중 최신 것 — request.json엔 그때 보낸 학급의 영역만 있어 영역이 빠질 수 있음, v23) 되살리고, 결과(result.json)와 PDF(요청 폴더 pdf/)도 다시 붙인다. `fromSettingsFile()`은 request.json도 받는다. 설정 양식을 바꾸면 백업도 같은 양식이므로 따로 고칠 것 없음.

결과 백업(v22): 결과가 바뀔 때마다(2초 뒤) `채점요청/결과백업.json` = `{format:'dpg-results-backup', version:1, savedAt, imported(=cc.imported), files[]=metaOf(f)+secName}`(PDF 원본은 빼고, 직접 고친 점수 `edits` 포함). 폴더를 연결하면 브라우저 저장본을 다 읽은 뒤(`filesLoadedP`) `restoreResultsFromFolder()`가 먼저 확인: 브라우저에 없는 학급의 결과만 이 백업에서 채움(브라우저에 있는 결과는 그대로, 일부만 남은 경우도 나머지 복구). 백업이 빈 목록이면(사용자가 모두 지움) 되살리지 않음. 백업도 없고 결과도 없으면 `cc.imported`를 무시하고 폴더의 result*.json을 모두 다시 불러옴. 확인 전에는 백업을 쓰지 않고, 원래 비어 있던 목록으로는 쓰지 않음(사용자가 지운 경우만 빈 백업). IndexedDB 저장은 결과(meta)와 PDF(blob)를 따로 해서 PDF 공간 부족이 결과 저장을 막지 않게 함. 폴더 연결이 끊기면 업로드·결과 화면에 ‘채점 폴더 연결/다시 허용’ 안내(`renderFolderNotice()`). 구글 드라이브 백업(사장님 요청): 도우미가 1분마다(+꺼질 때) PC용 Google Drive의 `내 드라이브`(`My Drive`, 아무 드라이브 문자)를 찾아 `토론 PDF 채점기 백업\`에 설정백업.json·결과백업.json·`날짜별\결과백업-YYYYMMDD.json`·`채점요청\<id>\{request,result*}.json`을 복사(PDF·이미지는 안 올림). helper.json의 `gdrive`로 앱에 켜짐/꺼짐 표시.

참고: 결과표 항목·채점 방식(배점식/감점식, 만점, 최저점, 백지 점수)은 `criteriaText`에서 매번 다시 해석하므로 설정 파일에 따로 저장하지 않는다. 올린 PDF·채점 결과·직접 고친 점수는 브라우저 IndexedDB `dpg-data`(meta/blob)에 자동 저장되며 설정 파일에 들어가지 않는다(GitHub에도 저장 안 함).

## Claude 채점 요청/결과 양식 (반드시 함께 수정)

API 키 없이 Claude(구독)가 채점한다. 앱이 요청(`request.json` + PDF)을 만들고 Claude가 `GRADING.md` 대로 `result.json`을 쓴다. 코드는 `bridge.js`(양식·zip·폴더)와 `app.js`의 `buildRequest()` / `importResult()`.
요청·결과 항목을 바꾸면 `REQUEST_VERSION` / `RESULT_VERSION`을 올리고, `normalizeResult()`가 예전 결과 파일도 읽게 하며, `GRADING.md`, `examples/result.example.json`, 아래 표를 함께 고친다.

| 양식 | 버전 | 내용 |
|---|---|---|
| 요청 | 1 | `format`, `version`, `requestId`, `createdAt`, `idDigits`, `idRule`, `sections[]`={id,name,criteriaText,notes,layoutDefault,rubric,items[],gradingPrompt}, `files[]`={fileId,name,path,section,sectionId,layout,pages,studentsHint} |
| 요청 | 2 | v1 + `items[].deductions[].keyword`(감점 규칙의 짧은 키워드 제안), `files[].pagesPerStudent`(프로그램이 찾은 한 학생의 쪽수), `files[].layout`에 `set`(3쪽 이상 세트) 가능 |
| 결과 | 1 | `format`, `version`, `requestId`, `gradedAt`, `grader`, `files[]`={fileId,name,section,sectionId,pages,layout,students[]={pages,studentId,name,status(ok/unreadable/blank),scores[]={name,score,comment},total,comment}} |
| 결과 | 2 | v1 + `scores[].deductions[]`={keyword,points}(감점 핵심 키워드), `scores[].answer`(그 항목에 학생이 쓴 답, 마크다운), `students[].answer`(답안 전체, 선택). v1 파일은 빈 값으로 읽음. |
| 결과 | 3 | v2 + `students[].studentIdWritten`(다른 자릿수로 써서 `studentId`를 설정 자릿수로 바꿨을 때 원래 적힌 값). v1·v2는 빈 값. 앱도 `normalizeId()`(grader.js)로 표시할 때 다시 보정함. |

채점 폴더 구조: `<연결 폴더>/채점요청/<requestId>/{request.json, GRADING.md, pdf/…, status.json, result.json 또는 학급별 result.<fileId>.json, .done/.failed/.skipped}`, 도우미 신호 `채점요청/helper.json`. 도우미: `helper/grading-helper.ps1`(+`install-launcher.ps1`, `start-helper.bat`=‘채점 도우미 켜기.bat’, `stop-helper.bat`=‘채점 도우미 끄기.bat’, 폴더 연결·앱 열 때 자동 복사)이 `claude -p`로 채점. 켜기 한 번이면 바탕화면 바로가기가 `helper/launch.vbs`(도우미 숨김 실행 + 웹 열기)로 바뀜 → 프로그램과 같이 켜짐. 앱이 20초마다 `채점요청/app.json`(창 닫을 때 `closed:true`)을 쓰고, 도우미는 closed 25초 지속 또는 3분 무소식이면 종료(시작 후 10분은 대기). 사장님 요청: PC 시작 자동 실행은 쓰지 않음. 중복 실행은 뮤텍스로 막음.

토큰 절약(v20): ‘Claude 채점 시작’은 Claude가 아직 채점하지 않은 학급만 보낸다(`filesToSend()`; 다시 하려면 ‘채점된 학급도 다시’, 직접 고친 점수가 바뀐다는 확인을 거침). 도우미는 학급마다 `claude -p`를 새로 띄워(대화에 앞 학급 이미지가 쌓이지 않음) `result.<fileId>.json`을 쓰고, 앱은 학급별로 바로 불러온다(`cc.pending[].left`로 남은 학급 추적). 도우미가 중간에 꺼졌다 켜지면 끝낸 학급은 건너뛰고 이어서 채점.

재발 방지(v24): 결과를 불러올 때 설정에 없는 영역이면 결과에 적힌 영역 이름으로 새 영역을 만들어 넣고(다른 영역에 섞지 않음), 같은 이름 학급이 다른 영역에 잘못 들어가 있으면 옮김(중복 방지). 폴더 연결 때 안쪽 `채점요청` 폴더를 고르면 막고 한 단계 위 폴더를 고르라고 안내(`isRequestsFolder()`). `install-launcher.ps1`은 launch.vbs를 다시 만들 때 기존 `--profile-directory`(사장님 크롬 프로필) 열기 명령을 유지.
