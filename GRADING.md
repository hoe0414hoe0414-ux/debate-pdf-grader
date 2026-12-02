# Claude 채점 지침 (토론 PDF 채점 판독기)

이 폴더는 ‘토론 PDF 채점 판독기’가 만든 **채점 요청**입니다. API를 쓰지 않고 Claude(Claude Code 또는 Claude 채팅)가 직접 채점합니다.
선생님이 적은 채점 기준을 **한 글자도 바꾸지 말고 그대로** 따르세요.

## 폴더 구성

```
request.json          요청 내용 (영역별 채점 기준, 파일 목록)
GRADING.md            이 지침
pdf/<영역 이름>/*.pdf  학생 답안지 (파일 1개 = 학급 1개, 손글씨 스캔본이 많음)
status.json           (Claude가 씀) 진행 상황
result.json           (Claude가 씀) 채점 결과 ← 프로그램이 이 파일을 읽어 결과표를 만듦
result.<fileId>.json  (한 학급만 채점하라고 했을 때) 그 학급 결과
```

`request.json`에는 **아직 채점하지 않은 학급만** 들어 있습니다(이미 채점된 학급은 프로그램이 보내지 않음).

## 한 학급만 채점할 때 (채점 도우미 방식)

“fileId 가 `f3` 인 PDF 하나만 채점하고 `result.f3.json` 에 쓰세요”처럼 지시받으면:
- `request.json`에서 그 파일 항목과 그 파일 `section`의 기준만 보고, **다른 PDF는 열지 않는다.**
- `status.json`은 쓰지 않는다(도우미가 씀).
- 결과는 아래 양식 그대로, `files[]`에 그 학급 하나만 넣어 지정한 파일 이름으로 쓴다.

## 토큰 아끼기 (채점의 질은 그대로)

- 이 지침과 `request.json`은 한 번만 읽는다. `examples/`, README 등 다른 파일은 열지 않는다.
- **쪽 이미지가 이미 있으면(`_pages_<fileId>/pNN.jpg`) 그것만 본다. PDF를 Read로 열지 않는다.** 없으면 PDF를 Read로 미리 읽어 보지 말고, 처음부터 파이썬(pypdfium2, scale 1.4, 흑백 JPG)으로 쪽 이미지를 만들어 본다(같은 쪽을 두 번 읽지 않기).
- `req.<fileId>.json`이 있으면 `request.json` 대신 그것을 읽는다(그 학급 파일 정보 `file`과 그 영역 기준 `section`만 들어 있음).
- 쪽 묶음만 지시받았으면 그 쪽의 학생만 채점한다. 결과 양식은 같고, `files[]`에 그 학급 하나, `students`에 그 쪽 학생만 넣는다.
- 쪽은 앞에서부터 차례로 한 번씩 본다. 다시 보는 것은 학생 나누기나 글씨가 애매할 때만.
- `result*.json`은 끝에 **한 번에** 쓴다(학생마다 파일 전체를 다시 쓰지 않는다). JSON은 들여쓰기 없이 써도 된다.
- 항목마다 `answer`를 적었으면 `students[].answer`(답안 전체)는 쓰지 않는다(같은 내용이 두 번 들어감).
- 채점 내용을 대화(화면)에 다시 출력하지 않는다. 끝나면 “완료” 한 줄이면 된다.

## 절차

1. `request.json`을 읽는다. `files[]`의 각 항목은 `section`(영역 이름)에 해당하는 `sections[]`의 기준으로 채점한다. 영역마다 기준이 다르니 섞지 않는다.
2. 시작할 때 `status.json`에 `{"state":"grading","done":0,"total":<학생 수 추정 또는 파일 수>,"message":"시작"}`를 쓰고, 학급(파일) 하나를 끝낼 때마다 `done`과 `message`를 고친다.
3. 각 PDF를 쪽별로 본다(Read 도구로 PDF를 직접 읽거나, 쪽을 이미지로 바꿔 본다). 학생 나누기:
   - 한 학생의 답안지는 **같은 양식이 몇 쪽마다 반복되는지**로 나눈다. 전체 쪽수 = 학생 수가 아니다.
   - `pagesPerStudent`가 있으면 그 쪽수만큼 묶는다(2 = 양면, 1 = 단면, 3 이상 = 여러 쪽 세트). `studentsHint`는 프로그램이 미리 나눈 쪽 번호다.
   - 둘 다 참고용이다. 실제로 보니 다르면(예: 앞면 학번 칸이 2쪽이 아니라 3쪽마다 나옴) 바로잡고, 결과의 `pages`에 실제 쪽 번호를 적는다.
4. 학생마다:
   - **학번·이름은 반드시 답안지에서 읽어 적는다.** 보통 첫 쪽 위쪽 학번·이름 칸에 있다. 비워 두면 결과표에 ‘판독 전’으로 남는다.
     - 학번은 `idRule`을 따른다(예: 5자리 20301 = 2학년 03반 01번). “2학년 3반 1번”처럼 쓰여 있으면 학번으로 바꾼다.
     - **자릿수 보정**: 학생이 `idDigits`와 다른 자릿수로 썼으면 학년·반·번호를 추측해 `idDigits` 자리로 바꿔 `studentId`에 적고, 답안지에 적힌 원래 값은 `studentIdWritten`에 적는다. 예) 4자리 설정에서 `20301` → `2301`, 5자리 설정에서 `2301` → `20301`. 파일 하나 = 학급 하나이므로, 애매하면(예: `23001`) 같은 파일 다른 학생들의 학년·반에 맞춘다(2학년 3반 파일이면 `2301`). 자릿수가 맞으면 `studentIdWritten`은 비운다.
     - 결석·전학 등으로 **빠진 번호의 학생은 만들지 않는다.** 프로그램이 결과표에 빈 줄을 만들고 선생님이 사유를 적는다.
     - 이름 글자가 불명확하면 가장 비슷한 글자로 적는다. 학번만 보이면 학번만 적는다.
   - **점수**: 그 영역의 `criteriaText`(선생님 기준 전문)와 `gradingPrompt`를 그대로 따른다. `items[].name`과 **똑같은 이름**으로 항목별 점수를 적는다.
     - `rubric.mode`가 `deduct`(감점식)이면 항목 점수 = 그 항목에서 감점한 합계를 **음수**로(감점 없으면 0). 총점 = `rubric.max` + 감점 합계, `rubric.floor`보다 낮으면 `rubric.floor`.
     - `add`(배점식)이면 항목 점수 = 0 ~ 배점.
   - **감점 근거는 짧은 키워드로**: 기준 문장을 통째로 옮기지 않는다. `deductions`에 적용한 규칙마다 `{"keyword": "주장 누락", "points": -2}`처럼 2~8글자 핵심어와 점수를 적는다. `items[].deductions[].keyword`에 제안 키워드가 있으면 그것을 쓴다.
       - 예: 기준 “찬성 또는 반대 의견이 누락되어 있는 경우(-2점)” → `주장 누락`
     - 필요하면 `comment`에 한 줄로 구체 사정을 덧붙인다(예: “주장2 출처 없음”).
   - **학생 답안**: 항목마다 `answer`에 그 항목에 해당하는 학생 답을 옮겨 적는다. 마크다운으로 정리한다(줄글로 이어 붙이지 않기): 여러 개면 `- ` 목록이나 `1. ` 번호, 핵심 표현은 `**굵게**`, 인용은 `> `. 알아보기 힘든 글자는 `[?]`.
   - 글씨를 알아볼 수 없어 판독이 불가하면 `status: "unreadable"`(결과표에 ‘채점 불가’로 표시). 백지면 `status: "blank"`(총점 = `rubric.blank`).
5. 모두 끝나면 같은 폴더에 `result.json`(한 학급만 지시받았으면 지정한 `result.<fileId>.json`)을 쓰고(아래 양식), 전체를 채점했으면 `status.json`을 `{"state":"done"}`으로 고친다.
6. 학생 개인정보가 담긴 PDF와 결과를 이 폴더 밖이나 인터넷으로 보내지 않는다. PDF는 고치지 않는다.

## result.json 양식 (version 3)

```json
{
  "format": "debate-pdf-grader-result",
  "version": 3,
  "requestId": "request.json의 requestId 그대로",
  "gradedAt": "2026-11-25T12:00:00+09:00",
  "grader": "Claude",
  "files": [
    {
      "fileId": "request.json의 fileId 그대로",
      "name": "request.json의 name 그대로",
      "section": "request.json의 section 그대로",
      "sectionId": "request.json의 sectionId 그대로",
      "pages": 54,
      "layout": "duplex",
      "students": [
        {
          "pages": [1, 2],
          "studentId": "10101",
          "studentIdWritten": "",
          "name": "김토론",
          "status": "ok",
          "scores": [
            {
              "name": "나의 주장",
              "score": -2,
              "deductions": [ { "keyword": "주장 누락", "points": -2 } ],
              "comment": "",
              "answer": "- 입장: (표시 없음)\n- 원자력 발전은 필요하다"
            }
          ],
          "total": 98,
          "comment": "전체 평 (선택)"
        }
      ]
    }
  ]
}
```

- `status`: `ok` | `unreadable` | `blank`
- `layout`: `duplex`(2쪽=1명) | `simplex`(1쪽=1명) | `set`(3쪽 이상 세트 — 학생마다 `pages`로 구분)
- `total`은 참고용입니다. 프로그램이 항목 점수와 기준(만점·최저점)으로 다시 계산합니다.
- `studentIdWritten`: 학번 자릿수를 바꿨을 때만 원래 적힌 값(예: 4자리 설정에서 `"20301"`), 아니면 빈 문자열.
- 버전 1·2 결과(`deductions`·`answer`·`studentIdWritten` 없음)도 계속 읽을 수 있습니다.
- 예시: [`examples/result.example.json`](examples/result.example.json)

## Claude 채팅으로 할 때

선생님이 이 폴더(또는 zip)를 주며 “채점해줘”라고 하면 위 절차대로 하고, 결과를 `result.json`으로 저장하거나 파일로 건넵니다. 선생님은 프로그램의 **결과 파일 불러오기**로 읽어 들입니다.
