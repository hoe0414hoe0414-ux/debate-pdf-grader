# 쪽 나눠 채점 준비/합치기 (토큰 절약): 한 학급 PDF를 쪽 이미지로 한 번만 바꾸고, 10쪽 안팎 묶음으로 나눠 Claude를 따로 띄우게 한다.
#  prep  <요청폴더> <fileId>  → req.<id>.json(이 학급 기준만), _pages_<id>/pNN.jpg, 묶음 목록("시작-끝" 줄) 출력
#  merge <요청폴더> <fileId>  → result.<id>.part*.json 을 result.<id>.json 하나로 합치고 임시 파일 정리
import json, os, sys, glob, shutil

CHUNK = 10  # 한 번에 볼 쪽 수 (학생 단위로 맞춤)


def load(p):
    with open(p, encoding='utf-8') as f:
        return json.load(f)


def save(p, obj):
    with open(p, 'w', encoding='utf-8') as f:
        json.dump(obj, f, ensure_ascii=False, separators=(',', ':'))


def prep(d, fid):
    r = load(os.path.join(d, 'request.json'))
    f = next(x for x in r['files'] if x['fileId'] == fid)
    s = next(x for x in r['sections'] if x.get('id') == f.get('sectionId') or x.get('name') == f.get('section'))
    f = {k: v for k, v in f.items() if k != 'studentsHint'}  # 쪽 나누기는 아래 묶음으로 알려 줌
    save(os.path.join(d, f'req.{fid}.json'), {k: r[k] for k in ('format', 'version', 'requestId', 'idDigits', 'idRule') if k in r} | {'file': f, 'section': s})
    import pypdfium2 as p
    out = os.path.join(d, f'_pages_{fid}')
    os.makedirs(out, exist_ok=True)
    doc = p.PdfDocument(os.path.join(d, f['path']) if f.get('path') and os.path.exists(os.path.join(d, f['path'])) else glob.glob(os.path.join(d, 'pdf', '*', f['name']))[0])
    n = len(doc)
    for i in range(n):
        doc[i].render(scale=1.4).to_pil().convert('L').save(os.path.join(out, f'p{i + 1:02d}.jpg'), quality=70)
    pps = int(f.get('pagesPerStudent') or 2)
    size = max(pps, (CHUNK // pps) * pps)
    starts = list(range(1, n + 1, size))
    if len(starts) > 1 and n - starts[-1] + 1 < size // 2:  # 끝에 조금 남으면 앞 묶음에 붙인다
        starts.pop()
    for k, a in enumerate(starts):
        b = starts[k + 1] - 1 if k + 1 < len(starts) else n
        print(f'{a}-{b}')


def merge(d, fid):
    parts = sorted(glob.glob(os.path.join(d, f'result.{fid}.part*.json')), key=lambda p: int(p.rsplit('part', 1)[1].split('.')[0]))
    req = load(os.path.join(d, f'req.{fid}.json'))
    base = None
    students = []
    for p in parts:
        x = load(p)
        fx = x['files'][0]
        base = base or x
        students += fx.get('students', [])
    students.sort(key=lambda s: (s.get('pages') or [0])[0])
    f = req['file']
    base['files'] = [{'fileId': fid, 'name': f['name'], 'section': f['section'], 'sectionId': f['sectionId'],
                      'pages': len(os.listdir(os.path.join(d, f'_pages_{fid}'))), 'layout': f.get('layout'), 'students': students}]
    save(os.path.join(d, f'result.{fid}.json'), base)
    for p in parts:
        os.remove(p)
    os.remove(os.path.join(d, f'req.{fid}.json'))
    shutil.rmtree(os.path.join(d, f'_pages_{fid}'), ignore_errors=True)
    print(len(students), 'students')


if __name__ == '__main__':
    {'prep': prep, 'merge': merge}[sys.argv[1]](sys.argv[2], sys.argv[3])
