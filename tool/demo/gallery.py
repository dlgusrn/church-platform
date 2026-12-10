"""Build a self-contained walkthrough from the Flutter demo captures."""
import base64
import json
from pathlib import Path

out = Path(__file__).resolve().parents[2] / "build/demo"
slides = [
    ("admin", "관리자", "방송 시작과 종료", "같은 교회에서 한 번에 하나의 예배만 방송할 수 있습니다. 다음 예배를 시작하려면 현재 방송을 먼저 종료합니다."),
    ("live", "승인 회원", "홈에서 바로 시청", "방송이 시작되면 홈에 LIVE 카드가 나타납니다. 승인 회원은 별도 비밀번호 없이 입장합니다."),
    ("password", "승인 대기 회원", "교회 공용 비밀번호", "가입 승인 전에는 관리자가 설정한 교회 공용 비밀번호로 입장합니다."),
    ("ended", "회원", "방송 종료 후 홈", "앱은 3초마다 방송 상태를 확인합니다. 방송이 끝나면 홈에 예배 시간 안내가 남습니다."),
    ("list", "일반 성도", "교회 공지 목록", "전체 교회 공지와 소속 교회 공지를 함께 볼 수 있습니다. 고정 공지는 상단에 표시됩니다."),
    ("detail", "일반 성도", "공지 상세", "상세 화면을 열어 두면 30초마다 변경 사항을 확인합니다. 공지가 삭제되거나 공개 대상에서 제외되면 이전 화면으로 돌아갑니다."),
    ("popup", "일반 성도", "기간이 정해진 팝업", "오늘 하루 보지 않기를 선택할 수 있습니다. 관리자가 노출을 중단하면 열린 팝업도 10초 간격으로 확인해 닫습니다."),
]
data = []
for name, role, title, body in slides:
    image = base64.b64encode((out / f"{name}.png").read_bytes()).decode()
    data.append([role, title, body, "data:image/png;base64," + image])

template = """<!doctype html><html lang="ko"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>교회 앱 · 방송과 공지 시연</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f3f6f2;color:#15352d;font:16px/1.65 system-ui,sans-serif;word-break:keep-all}
main{max-width:1000px;margin:auto;min-height:100svh;display:grid;grid-template-columns:1fr 1fr;align-items:center;padding:32px;gap:6vw}
img{display:block;width:auto;max-width:100%;height:auto;max-height:86svh;margin:auto;border:8px solid #172723;border-radius:34px;box-shadow:0 16px 40px #15352d25;cursor:pointer}
small{color:#526963}strong{color:#146451}h1{line-height:1.3;font-size:clamp(24px,3vw,38px);margin:12px 0}p{min-height:5em}
button{cursor:pointer;border:1px solid #b4c6bc;background:white;border-radius:12px;font:inherit;color:inherit;padding:8px 15px}button:disabled{opacity:.4}button[aria-current=true],#next{background:#185b4e;color:white}
nav,footer{display:flex;gap:7px;flex-wrap:wrap;margin:22px 0}nav button{padding:4px 12px}
@media(max-width:660px){main{display:flex;flex-direction:column;padding:16px;gap:12px}img{max-height:53svh}section{width:100%}p{min-height:0;margin:4px 0}nav,footer{margin:9px 0}h1{margin:3px 0}nav button{padding:3px 10px}}
</style><main><img id="phone" alt=""><section>
<small>교회 앱　/　방송과 공지</small><nav aria-label="시연 순서"></nav>
<div aria-live="polite"><strong></strong><h1></h1><p></p></div>
<footer><button id="prev">이전</button><button id="next">다음</button><button id="play">자동 재생</button></footer>
<small>예시 데이터로 렌더링한 앱 화면입니다. 화면이나 방향키로 넘겨 보세요. 실제 송출과 저장은 실행되지 않습니다.</small>
</section></main><script>
const slides=DATA, q=s=>document.querySelector(s);let i=0,t;
slides.forEach((_,j)=>{let b=document.createElement('button');b.textContent=j+1;b.title=slides[j][1];b.onclick=()=>show(j);q('nav').append(b)});
function show(j){i=Math.max(0,Math.min(j,slides.length-1));let [role,title,body,url]=slides[i];
q('strong').textContent=role;q('h1').textContent=title;q('p').textContent=body;
q('img').src=url;q('img').alt=title;q('#prev').disabled=!i;
q('#next').textContent=i===slides.length-1?'처음으로':'다음';
document.querySelectorAll('nav button').forEach((b,j)=>b.setAttribute('aria-current',i===j))}
const next=()=>show((i+1)%slides.length);
q('#prev').onclick=()=>show(i-1);q('#next').onclick=q('img').onclick=next;
q('#play').onclick=()=>{if(t){clearInterval(t);t=null}else t=setInterval(next,6000);q('#play').textContent=t?'일시 정지':'자동 재생'};
document.onkeydown=e=>{if(e.key==='ArrowRight')next();if(e.key==='ArrowLeft')show(i-1)};show(0);
</script></html>"""
(out / "church-demo.html").write_text(template.replace("DATA", json.dumps(data, ensure_ascii=False)), encoding="utf-8")
