'use strict';
const $ = s => document.querySelector(s);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({
  '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'
})[c]);
const embedded=document.querySelector('meta[name=sky-page]')?.content;
const dialog = $('dialog');
let epoch=0, loading=false;
let tokens, renewal, user, memberships=[], churches=[], page, revision=0, rows=[], saving=false;
const current = () => memberships.find(m=>m.church.id===Number($('#church').value));
const can = p => current()?.effective_permissions.includes(p);
const root = () => '/churches/'+current().church.id;
const live='live-broadcasts',popup='popup-notices',schedule='worship-schedules',pending='memberships/pending';
const pages = {
  dashboard:['대시보드','live.manage','live.monitor'],
  [live]:['생방송','live.manage'],
  notices:['일반','notice.create','notice.update','notice.delete'],
  [popup]:['팝업','popup_notice.manage'],
  videos:['영상 관리','media.video.manage'],
  audio:['음원 관리','media.audio.manage'],
  [schedule]:['예배 일정','schedule.manage'],
  [pending]:['가입 승인 관리','member.view'],
  profile:['교회 정보','church.manage'],
  nas:['NAS 설정'],
  roles:['권한 관리','role.view'],
  administrators:['관리자 관리','permission.manage','member.view','role.view'],
  'admin-events':['이력','church.manage']
};
function allowed(m,p){
  if(p==='nas')return !!user?.is_platform_admin;
  const required=pages[p].slice(1),has=k=>m.effective_permissions.includes(k);
  return p==='administrators'?required.every(has):required.some(has);
}
const isNotice=p=>p==='notices'||p===popup;
const heading=p=>isNotice(p)?'공지사항':pages[p][0];
const message = s => $('#message').textContent=s;
const tabKey='church.admin.tab',viewKey='church.admin.view',idKey='church.admin.identifier';
function fillIdentifier(){
  const saved=localStorage.getItem(idKey)||'';
  $('[name=identifier]').value=saved;
  $('#remember').checked=!!saved;
}
function logout(){
  sessionStorage.removeItem(tabKey);
  sessionStorage.removeItem(viewKey);
  epoch++; revision++; loading=false; tokens=renewal=user=page=null; memberships=[]; churches=[]; rows=[];
  if(dialog.open) dialog.close();
  $('#console').hidden=true; $('#login').hidden=false; $('#login').reset();fillIdentifier();
  for(const sel of ['#rows','#metrics','#noticeTabs','#tools','#church','#user','#loginError','#fields']) $(sel).replaceChildren();
}
async function api(path,method='GET',data,retry=true){
  const session=tokens, generation=epoch;
  const checkSession=()=>{if(generation!==epoch)throw Error("로그인 세션이 변경되었습니다.")};
  const headers={};
  if(path.startsWith('/auth/admin/'))headers['X-Admin-Tab']=sessionStorage.getItem(tabKey)||'';
  if(session) headers.Authorization='Bearer '+session.access_token;
  const file=typeof Blob!=='undefined' && data instanceof Blob;
  const multipart=file||data instanceof FormData;
  if(data && !multipart) headers['Content-Type']='application/json';
  let url='/api/v1'+path,body=multipart?data:JSON.stringify(data);
  if(embedded){
    url='/admin/app_api?path='+encodeURIComponent(path);
    headers['X-CSRF-Token']=$('meta[name=sky-csrf]').content;
    headers['X-App-Method']=method;
    method='POST';
    if(data instanceof FormData){
      const request=new Request(location.href,{method,body:data});
      headers['X-App-Type']=request.headers.get('Content-Type');
      body=await request.blob();
    }
    headers['Content-Type']='application/octet-stream';
  }
  const r=await fetch(url,{method,headers,cache:'no-store',referrerPolicy:'same-origin',
    body,signal:AbortSignal.timeout(file?7200000:(path.includes('/synology/')||path.includes('/nas'))?120000:20000)});
  checkSession();
  if(embedded&&r.status===401&&retry)return api(path,headers['X-App-Method'],data,false);
  if(r.status===401 && session && retry && tokens){
    if(session===tokens){
      renewal ??= api('/auth/admin/refresh','POST',undefined,false)
        .then(t=>{if(tokens===session) tokens=t})
        .catch(e=>{if(tokens===session){logout();$('#loginError').textContent='다시 로그인해주세요.'}throw e})
        .finally(()=>{if(generation===epoch)renewal=null});
      await renewal;
      checkSession();
    }
    return api(path,method,data,false);
  }
  if(r.status===204) return null;
  if(file&&r.status===413)throw Error('업로드 크기 제한을 확인해주세요.');
  if(r.ok && r.headers.get('content-type')?.startsWith('image/')) return r.blob();
  const value=await r.json().catch(()=>null);
  checkSession();
  if(!r.ok) throw Error(r.status===401?'로그인 정보를 확인해주세요.':r.status===403?'해당 교회의 관리 권한이 없습니다.':
    typeof value?.detail==='string'?value.detail:r.status===422?'필수 항목과 입력 형식을 확인해주세요.':'요청에 실패했습니다. ('+r.status+')');
  return value;
}
const option=(id,name,selected)=>`<option value="${esc(id)}" ${selected?'selected':''}>${esc(name)}</option>`;
async function signOut(){
  const tab=sessionStorage.getItem(tabKey);
  logout();
  const generation=epoch;
  try{
    const response=await fetch('/api/v1/auth/admin/logout',{
      method:'POST',headers:{'X-Admin-Tab':tab},referrerPolicy:'same-origin',keepalive:true
    });
    if(!response.ok)throw Error();
  }catch{
    if(epoch===generation&&!tokens)$('#loginError').textContent='이 탭에서 로그아웃했지만 서버 세션 종료를 확인하지 못했습니다.';
  }
}
$('#logout').onclick=signOut;
$('#remember').onchange=()=>{
  if(!$('#remember').checked)localStorage.removeItem(idKey);
};
async function openConsole(){
  user=await api('/users/me');
  memberships=(await api('/users/me/memberships')).filter(m=>m.status==='approved' && Object.keys(pages).some(p=>allowed(m,p)));
  if(!memberships.length)throw Error('관리 권한이 있는 교회가 없습니다.');
  churches=user.is_platform_admin?await api('/churches'):memberships.map(m=>m.church);
  const view=JSON.parse(sessionStorage.getItem(viewKey)||'{}');
  $('#church').innerHTML=memberships.map(m=>option(m.church.id,m.church.name,m.church.id===view.church)).join('');
  page=embedded||view.page;
  $('#user').textContent=user.display_name||user.name;
  $('#login').reset(); $('#login').hidden=true; $('#console').hidden=false;
  return selectChurch();
}
$('#login').onsubmit=async e=>{
  e.preventDefault();
  const form=e.currentTarget, button=form.querySelector('button');
  const credentials=Object.fromEntries(new FormData(form)),remember=$('#remember').checked;
  button.disabled=true; $('#loginError').textContent='';
  try{
    sessionStorage.setItem(tabKey,Array.from(crypto.getRandomValues(new Uint8Array(16)),b=>b.toString(16).padStart(2,'0')).join(''));
    tokens=await api('/auth/admin/login','POST',credentials,false);
    if(remember)localStorage.setItem(idKey,credentials.identifier.trim());
    else localStorage.removeItem(idKey);
    await openConsole();
  }catch(err){
    if(tokens)await signOut();else logout();
    $('#loginError').textContent=err.message;
  }finally{button.disabled=false}
};
async function restoreLogin(){
  fillIdentifier();
  if(!sessionStorage.getItem(tabKey)){$('#login').hidden=false;return}
  $('#login').hidden=true;
  try{
    tokens=await api('/auth/admin/refresh','POST',undefined,false);
    await openConsole();
  }catch(err){
    logout();
    $('#loginError').textContent='로그인을 복원하지 못했습니다. 다시 로그인해주세요.';
  }
}
$('#church').onchange=selectChurch;
const visiblePages=()=>Object.keys(pages).filter(p=>allowed(current(),p));
function navigation(visible){
  const item=p=>visible.includes(p)?`<button data-page="${p}">${heading(p)}</button>`:'';
  function group(label,children){
    const links=children.map(item).join('');
    return links?`<details name="admin-menu"><summary>${label}</summary>${links}</details>`:'';
  }
  return [
    item('dashboard'),
    group('예배 관리',[live,schedule]),
    item(visible.find(isNotice)),
    group('미디어 관리',['videos','audio']),
    group('회원 관리',[pending,'administrators','roles']),
    group('교회 관리',['profile','nas','admin-events'])
  ].join('');
}
function selectChurch(){
  const visible=visiblePages();
  const firstNotice=visible.find(isNotice);
  $('nav').innerHTML=navigation(visible);
  const target=embedded==='notices' ? firstNotice : embedded;
  if(embedded&&!visible.includes(target)){
    $('#title').textContent=pages[embedded][0];
    revision++;page=null;rows=[];loading=false;
    $('#metrics').replaceChildren(); $('#tools').replaceChildren(); $('#rows').replaceChildren(); $('#noticeTabs').replaceChildren();
    message('이 교회에서 사용할 권한이 없습니다.');return;
  }
  if(embedded)page=target;
  return selectPage(visible.includes(page)?page:(isNotice(page)&&firstNotice)||visible[0]);
}
function choosePage(e){
  let p=e.target.dataset.page;
  if(e.currentTarget===$('nav')&&isNotice(p)&&isNotice(page))p=page;
  if(!saving&&p&&visiblePages().includes(p))selectPage(p);
}
$('nav').onclick=choosePage;
$('#noticeTabs').onclick=choosePage;
function selectPage(p){
  media=freshMedia();page=p; memberQuery=''; memberOffset=0; adminsOnly=p!=='roles'; memberRights=false;
  $('#context').textContent=current().church.name;
  sessionStorage.setItem(viewKey,JSON.stringify({church:current().church.id,page:p}));
  for(const b of document.querySelectorAll('nav button')){
    if(heading(b.dataset.page)===heading(p))b.setAttribute('aria-current','page');
    else b.removeAttribute('aria-current');
  }
  for(const group of document.querySelectorAll('nav details')){
    group.open=!!group.querySelector('[aria-current="page"]');
  }
  $('#title').textContent=heading(p);
  $('#noticeTabs').innerHTML=isNotice(p)?visiblePages().filter(isNotice).map(t=>
    `<button data-page="${t}" aria-pressed="${p===t}">${pages[t][0]}</button>`).join(''):'';
  $('#noticeTabs').ariaLabel=p==='roles'?'권한 관리 구분':'공지사항 종류';
  if(p==='roles')permissionTabs();
  $('#metrics').replaceChildren();
  $('#tools').replaceChildren(); $('#rows').replaceChildren(); rows=[];
  return load();
}
const button=(action,label,style='')=>`<button data-action="${action}" class="${style}">${label}</button>`;
let memberQuery='',memberOffset=0,adminsOnly=true;
let memberRights=false;
function permissionTabs(){
  $('#noticeTabs').innerHTML=allowed(current(),'administrators')
    ? ['역할별 권한','회원별 권한'].map((label,i)=>
      `<button data-action="policy${i}" aria-pressed="${memberRights===Boolean(i)}">${label}</button>`).join('')
    : '';
}
function tools(){
  if(page==='roles'&&!memberRights)return can('role.manage')?button('newRole','역할 등록','primary'):'';

  if(page==='videos'||page==='audio')return mediaTools();
  if(page==='administrators'||page==='roles')return '<input id="memberSearch" type="search" aria-label="승인 회원 검색" placeholder="이름, 이메일, 휴대전화" value="'+esc(memberQuery)+'">'+button('search','조회')+(page==='roles'?'':button('directory',adminsOnly?'전체 승인 회원 보기':'관리자만 보기')+button('addAdmin','관리자 등록','primary'));
  if(isNotice(page)){
    if(page==='notices'&&!can('notice.create'))return '';
    return button('new',pages[page][0]+' 등록','primary');
  }
  if(page===live)return button('new','생방송 등록','primary')+button('password','기본 비밀번호');
  return page===schedule?button('new','예배 일정 등록','primary'):'';
}
const types={day:'낮예배',night:'밤예배',prayer_11:'11시기도',special:'특별성회',custom:'직접 입력'};
const kst=v=>new Date(new Date(v).getTime()+32400000).toISOString().slice(0,16);
const stamp=v=>kst(v).replace('T',' ');
const clock=t=>`${+t.slice(0,2)<12?'AM':'PM'} ${String(+t.slice(0,2)%12||12).padStart(2,'0')}${t.slice(2,5)}`;
const target=r=>r.audience?.all_churches?'전체 교회':(r.audience?.church_ids||[r.church_id]).map(id=>churches.find(c=>c.id===id)?.name||'교회 '+id).join(', ');
async function load(note='',quiet=false){
  if(quiet&&loading)return;
  loading=true;
  const id=++revision;
  if(!quiet)message('불러오는 중…');
  try{
    const query=page===schedule?'?include_inactive=true':page==='notices'&&user.is_platform_admin?'?include_owned=true':'';
    const countsOnly=page===pending&&!can('member.manage');
    const [result,counts]=await Promise.all([
      page==='profile'?api(root()):page==='videos'||page==='audio'?mediaList(page,media):(page==='administrators'||(page==='roles'&&memberRights))?api(root()+'/memberships/approved?limit=21&admins_only='+adminsOnly+'&offset='+memberOffset+'&q='+encodeURIComponent(memberQuery)):countsOnly?[]:api(root()+'/'+page+query),
      page===pending?api(root()+'/dashboard'):null
    ]);
    if(id!==revision)return;
    const recovered=$('#message').dataset.failed;
    if(!quiet||recovered){
      $('#tools').innerHTML=tools();
      message(note);
      delete $('#message').dataset.failed;
    }
    if(page==='profile'){rows=[result];$('#rows').innerHTML=churchPanel(result);return;}
    if(page==='nas'){rows=[result];$('#rows').innerHTML=nasPanel(result);return;}
    if(page==='dashboard')return renderDashboard(result);
    if(counts){
      $('#metrics').innerHTML=[['승인 회원',counts.approved],['가입 대기',counts.pending]]
        .map(([label,n])=>'<div>'+label+'<strong>'+esc(n)+'명</strong></div>').join('');
      if(countsOnly)return;
    }
    if(page===live)result.sort((a,b)=>['live','scheduled','ended'].indexOf(a.status)-['live','scheduled','ended'].indexOf(b.status));
    if(!quiet||recovered||page===popup||page==="videos"||page==="audio"||JSON.stringify(rows)!==JSON.stringify(result)){
      rows=result;
      $('#rows').innerHTML=page==='videos'||page==='audio'?mediaTable(rows):page==='roles'&&!memberRights?roleTable(rows):['administrators','roles'].includes(page)?accountTable(rows):page==='admin-events'
        ?historyTable(rows)
        :rows.map(row).join('')||'<div class="empty">표시할 항목이 없습니다.</div>';
    }
  }catch(e){
    if(id===revision){
      $('#rows').replaceChildren(); $('#metrics').replaceChildren(); $('#tools').replaceChildren();
      if(page==='videos'||page==='audio')$('#tools').innerHTML=mediaTools();
      message(e.message); $('#message').dataset.failed='1';
    }
  }finally{if(id===revision)loading=false}
}
function renderDashboard(data){
  const video=data.live?.youtube_url;
  const id=video?videoId(video):'';
  if(!$('#stream')){
    $('#rows').innerHTML='<div class="monitor"><div id="stream"></div><aside id="people" hidden></aside></div>';
  }
  const stream=$('#stream');
  const key=JSON.stringify([id,data.live?.stream_revision,data.live?.display_title]);
  if(stream.dataset.key!==key){
    stream.dataset.key=key;
    $('#people').replaceChildren();
    stream.innerHTML=id?
      '<h2>'+esc(data.live.display_title)+'</h2><iframe title="방송 미리보기" referrerpolicy="strict-origin-when-cross-origin" allowfullscreen src="https://www.youtube-nocookie.com/embed/'+encodeURIComponent(id)+'"></iframe>':
      data.viewers?'<div class="empty">현재 방송 중인 예배가 없습니다.</div>':'';
  }
  const people=$('#people');
  people.hidden=!data.live;
  const viewers=data.viewers||[];
  const html=data.live?`<h2>실시간 접속자 <span class="count">${viewers.length}명</span></h2>
    <ul>`+
    (viewers.map(v=>'<li>'+esc(v.name)+'</li>').join('')||
      '<li>현재 접속자가 없습니다.</li>')+'</ul>':'';
  if(people.innerHTML!==html){
    const offset=$('#people ul')?.scrollTop||0;
    people.innerHTML=html;
    if($('#people ul'))$('#people ul').scrollTop=offset;
  }
}

function historyTable(events){
  const labels={churches:'교회',church_memberships:'회원',live_broadcasts:'방송',notices:'공지',
    popup_notices:'팝업공지',worship_schedules:'예배 일정',roles:'역할'};
  const body=events.map(r=>`<tr>
    <td>${stamp(r.created_at)}</td><td>${esc(r.actor)} (#${esc(r.actor_id)})</td>
    <td>${esc(labels[r.resource]||r.resource)} #${esc(r.target_id)}</td><td>${esc(r.action)}</td>
  </tr>`).join('');
  return `<div class="history" tabindex="0" role="region" aria-label="이력">
    <table><thead><tr><th scope="col">작업 일시 (한국 시간)</th><th scope="col">작업자</th>
    <th scope="col">대상</th><th scope="col">작업 내용</th></tr></thead>
    <tbody>${body||'<tr><td colspan="4">이력이 없습니다.</td></tr>'}</tbody></table></div>`;
}

function row(r,i){
  let title=r.title,meta='',badge='',tone='',actions=button('edit','수정');
  if(page===live){
    const on=r.status==='live';
    title=r.display_title;meta=r.broadcast_date+' · '+types[r.worship_type];
    badge={live:'방송 중',scheduled:'예정',ended:'종료'}[r.status];tone=on?'air':'';
    actions+=button('toggle',on?'방송 종료':r.status==='ended'?'같은 방송 재개':'방송 시작',on?'stop':'primary');
  }else if(page===schedule){
    actions+=button('delete','삭제','danger');
    badge=r.is_active?'표시':'숨김';tone=r.is_active?'on':'';
    meta=r.day_label+' · '+clock(r.time)+' · 순서 '+r.display_order;
  }else if(page===pending){
    title=r.user.display_name||r.user.name;badge='승인 대기';meta=[r.user.email,r.user.phone].filter(Boolean).join(' · ');
    actions=button('reject','거절','danger')+(can('role.view')?button('approve','승인','primary'):'');
  }else{
    const local=!r.audience||(!r.audience.all_churches&&r.audience.church_ids.length===1&&r.audience.church_ids[0]===r.church_id);
    const own=!r.from_web&&r.church_id===current().church.id&&(local||user.is_platform_admin);
    meta=target(r)+(r.from_web?' · 기존 웹 공지':'');
    actions=button('read','보기');
    if(page===popup){
      badge=!r.is_active?'비활성':Date.now()<Date.parse(r.starts_at)?'예약':Date.now()>=Date.parse(r.ends_at)?'기간 종료':'노출 중';
      tone=badge==='노출 중'?'on':'';
      meta+='\n'+stamp(r.starts_at)+' ~ '+stamp(r.ends_at);
      if(own)actions+=button('edit','수정')+button('image','이미지')+button('toggle',r.is_active?'비활성화':'활성화');
    }else{
      badge=r.is_pinned?'상단 고정':'일반';meta+=' · '+r.published_at.slice(0,10);
      if(own&&can('notice.update'))actions+=button('edit','수정');
    }
    if(own&&(page===popup||can('notice.delete')))actions+=button('delete','삭제','danger');
  }
  return `<article class="${page===schedule?'schedule':''}" data-index="${i}"><div><span class="badge ${tone}">${badge}</span><h3>${esc(title)}</h3><p>${esc(meta)}</p></div><div class="actions">${actions}</div></article>`;
}
function refreshVisible(){
  if(page&&(!document.hidden||page==='dashboard')&&!saving&&!dialog.open)return load('',true);
}
setInterval(()=>{if(page==='dashboard')return refreshVisible()},1000);
setInterval(()=>{if(page===live)refreshVisible()},3000);
setInterval(()=>{if(page===pending)refreshVisible()},15000);
document.onvisibilitychange=refreshVisible;


const field=(label,name,value='',type='text',attrs='required')=>
  `<label>${label}<input name="${name}" type="${type}" value="${esc(value)}" ${attrs}></label>`;
const check=(label,name,on)=>`<label><input type="checkbox" name="${name}" ${on?'checked':''}> ${label}</label>`;
let submit,preview;
function edit(title,html,save,label='저장'){
  submit=save;
  $('#scope').textContent=current().church.name;
  $('#heading').textContent=title; $('#fields').innerHTML=html;
  $('#error').textContent=''; $('#save').hidden=!save; $('#save').textContent=label;
  $('#cancel').textContent=save?'취소':'닫기';
  dialog.showModal();
}
dialog.onclose=()=>{
  if(preview)URL.revokeObjectURL(preview);
  preview=null;submit=null;$('#fields').replaceChildren();
};
dialog.oncancel=e=>{if(saving)e.preventDefault()};
$('#cancel').onclick=()=>dialog.close();
function lock(value){
  saving=value;
  for(const s of ['#save','#cancel','#logout','#church'])$(s).disabled=value;
}
$('#editor').onsubmit=async e=>{
  e.preventDefault();
  if(saving||!submit)return;
  const data=new FormData(e.currentTarget);
  lock(true);$('#error').textContent='';
  try{
    const result=await submit(data);
    dialog.close();await load(typeof result==='string'?result:'처리했습니다.');
  }catch(err){$('#error').textContent=err.message}
  finally{lock(false)}
};
function audience(r){
  if(!user.is_platform_admin)return '';
  const ids=r.audience?.church_ids??[current().church.id];
  return '<fieldset><legend>게시 대상</legend>'+check('전체 교회 (추후 등록되는 교회 포함)','all',r.audience?.all_churches)+
    churches.map(c=>`<label><input name="target" type="checkbox" value="${c.id}" ${ids.includes(c.id)?'checked':''}> ${esc(c.name)}</label>`).join('')+'</fieldset>';
}
function videoId(link){
  const url=new URL(link);
  return url.pathname==='/watch'?url.searchParams.get('v'):url.pathname.split('/').filter(Boolean).pop();
}
async function form(r={}){
  const base=root()+'/'+page;
  const update=r.id;
  const write=body=>api(update?base+'/'+r.id:base,update?'PATCH':'POST',body);
  const title=pages[page][0]+(update?' 수정':' 등록');
  if(page===live){
    edit(title,field('예배 날짜','broadcast_date',update?r.broadcast_date:kst(Date.now()).slice(0,10),'date')+
      '<label>예배 종류<select name="worship_type">'+Object.entries(types).map(([k,v])=>option(k,v,k===r.worship_type)).join('')+'</select></label>'+
      field('예배 이름','custom_worship_name',r.custom_worship_name)+
      field('표시 제목 (선택)','title_override',r.title_override,'text','maxlength="200" placeholder="비우면 날짜와 예배 종류로 표시합니다"')+
      field('YouTube 링크','youtube_url',update?r.youtube_url:'','url','required placeholder="https://www.youtube.com/live/…"'),d=>{
        const url=d.get('youtube_url').trim();
        return write({...(update?{}:{status:'scheduled'}),broadcast_date:d.get('broadcast_date'),worship_type:d.get('worship_type'),
          custom_worship_name:d.get('worship_type')==='custom'?d.get('custom_worship_name'):null,
          title_override:d.get('title_override').trim()||null,youtube_url:url});
      });
    const type=$('[name=worship_type]'),name=$('[name=custom_worship_name]');
    type.onchange=()=>{
      const custom=type.value==='custom';
      name.parentElement.hidden=!custom;
      name.disabled=!custom;
      name.required=custom;
    };
    type.onchange();
  }else if(page===schedule){
    edit(title,field('예배명','title',r.title)+field('요일','day_label',r.day_label)+
      field('시간','time',r.time,'time')+field('표시 순서','display_order',r.display_order??0,'number','required min="0"')+
      check('홈에 표시','is_active',r.is_active??true),d=>write({
        title:d.get('title'),day_label:d.get('day_label'),time:d.get('time'),
        display_order:Number(d.get('display_order')),is_active:d.has('is_active')
      }));
  }else{
    if(user.is_platform_admin)churches=await api('/churches');
    const isPopup=page===popup;
    edit(title,field('제목','title',r.title,'text','required maxlength="200"')+
      `<label>내용<textarea name="content" required>${esc(r.content)}</textarea></label>`+
      audience(r)+(isPopup?
        field('시작 (한국 시간)','start',kst(r.starts_at??Date.now()),'datetime-local')+
        field('종료 (한국 시간)','end',kst(r.ends_at??Date.now()+86400000),'datetime-local')+
        check('팝업 활성화','active',r.is_active)+'<p>이미지는 저장 후 추가할 수 있습니다.</p>':
        check('목록 상단에 고정','pinned',r.is_pinned)),d=>{
          const body={title:d.get('title'),content:d.get('content')};
          if(user.is_platform_admin){
            const all=d.has('all'),ids=all?[]:d.getAll('target').map(Number);
            if(!all&&!ids.length)throw Error('게시할 교회를 선택해주세요.');
            body.audience={all_churches:all,church_ids:ids};
          }
          if(isPopup){
            if(d.get('start')>=d.get('end'))throw Error('종료 시각은 시작 시각보다 늦어야 합니다.');
            body.starts_at=d.get('start')+'+09:00';body.ends_at=d.get('end')+'+09:00';body.is_active=d.has('active');
          }else body.is_pinned=d.has('pinned');
          return write(body);
        });
    const all=$('[name=all]');
    if(all){
      all.onchange=()=>document.querySelectorAll('[name=target]').forEach(x=>x.disabled=all.checked);
      all.onchange();
    }
  }
}
async function act(action,r){
  const base=root()+'/'+page,path=base+'/'+r?.id;
  if(page==='videos'||page==='audio')return mediaAction(action,r,base);
  if(action==='churchEdit'||action==='churchAdd')return churchEditor(rows[0],action==='churchAdd');
  if(action==='nasEdit')return nasEditor(rows[0],base);
  if(page==='roles'){
    if(['policy0','policy1'].includes(action)&&allowed(current(),'administrators')){
      memberRights=action==='policy1';memberOffset=0;memberQuery='';rows=[];
      $('#rows').replaceChildren();$('#tools').replaceChildren();
      permissionTabs();
      return load();
    }
    if(action==='viewRole')return roleEditor(r,'view');
    if(action==='newRole'&&can('role.manage'))return roleEditor(null,'new');
    if(action==='copyRole'&&can('role.manage')&&r.permissions.every(can))return roleEditor(r,'copy');
    if(action==='editRole'&&editableRole(r))return roleEditor(r,'edit');
    if(action==='deleteRole'&&editableRole(r))return edit('역할 삭제',
      '<p>'+esc(r.name)+' 역할을 삭제하시겠습니까?</p>',()=>api(path,'DELETE'),'삭제');
  }
  if(action==='resetMember')return edit('회원 비밀번호 초기화',
    '<p>'+esc(r.user.name)+' · '+esc(r.user.email||r.user.phone)+'</p>'+
    field('웹 관리자 비밀번호','password','','password','required autocomplete="current-password"'),
    async d=>{
      const result=await api('/auth/password-reset/issue','POST',{
        name:r.user.name,identifier:r.user.email||r.user.phone,current_password:d.get('password')
      });
      window.alert('15분 이내에 사용할 초기화 코드입니다. 회원 본인에게만 전달해주세요.\n'+result.code);
    },'코드 발급');
  if(action==='addAdmin'||action==='rights')return accountEditor(r);
  if(action==='directory'){
    adminsOnly=!adminsOnly;memberOffset=0;memberQuery='';
    return load();
  }
  if(['search','prev','next'].includes(action)){
    if(action==='search')memberQuery=$('#memberSearch').value.trim();
    memberOffset=action==='search'?0:Math.max(0,memberOffset+(action==='next'?20:-20));
    return load();
  }
  if(['new','edit'].includes(action))return form(r);
  if(action==='password'){
    const info=await api(base+'/password');
    edit('기본 비밀번호','<p>승인 대기 회원만 입력합니다. 현재 '+(info.has_entry_password?'설정되어 있습니다.':'설정되어 있지 않습니다.')+'</p>'+
      field('새 비밀번호 (숫자 6자리)','code','','password','inputmode="numeric" pattern="[0-9]{6}" maxlength="6" autocomplete="new-password"')+
      (info.has_entry_password?check('비밀번호 해제 및 승인 대기 회원 입장 차단','remove',false):''),d=>{
        if(!d.has('remove')&&!d.get('code'))throw Error('숫자 6자리를 입력해주세요.');
        return api(base+'/password','PATCH',{password:d.has('remove')?null:d.get('code')});
      });
  }else if(action==='toggle'){
    if(page===live){
      const on=r.status==='live';
      if(!on&&rows.some(x=>x.status==='live'))throw Error('현재 방송을 먼저 종료해주세요.');
      if(r.status==='ended'){
        edit('같은 방송을 다시 시작할까요?', '<p>기존 YouTube 링크가 다시 공개됩니다. 새 예배라면 생방송 등록을 선택해주세요.</p>',
          ()=>api(path,'PATCH',{status:'live'}),'같은 방송 재개');
        return;
      }
      await api(path,'PATCH',{status:on?'ended':'live'});
    }else await api(path+'/active','PATCH',{is_active:!r.is_active});
    await load('상태를 변경했습니다.');
  }else if(action==='delete'){
    edit(page===schedule?'예배 일정을 삭제할까요?':'공지를 삭제할까요?',`<p>${esc(r.title)} · 삭제하면 복구할 수 없습니다.</p>`,()=>api(path,'DELETE'),'삭제');
  }else if(action==='read'||action==='image'){
    const image=(r.image||r.has_image)?await api(path+'/image'):null;
    if(image)preview=URL.createObjectURL(image);
    const picture=image?`<img src="${preview}" alt="공지 첨부 이미지">`:'';
    if(action==='read')edit(r.title,picture+`<p class="body">${esc(r.content)}</p>`);
    else edit('팝업 이미지',picture+field('새 이미지','image','','file','accept="image/jpeg,image/png,image/webp"')+
      (image?check('기존 이미지 삭제','remove',false):''),d=>{
        if(d.has('remove'))return api(path+'/image','DELETE');
        if(!d.get('image').size)throw Error('이미지를 선택해주세요.');
        return api(path+'/image','PUT',d);
      });
  }else if(action==='approve'||action==='reject'){
    const approve=action==='approve',label=approve?'승인':'거절';
    const url=root()+'/memberships/'+r.membership_id+'/'+action;
    const roles=approve?(await api(root()+'/roles')).filter(x=>can('permission.manage')?x.permissions.every(can):x.is_system&&x.code==='member'):[];
    edit('가입 '+label,`<p>${esc(r.user.display_name||r.user.name)} 님의 가입을 ${label}하시겠습니까?</p>`+
      (approve?'<label>역할<select required name="role"><option value="">역할 선택</option>'+
        roles.map(x=>option(x.id,x.name,x.code==='member'&&x.is_system)).join('')+'</select></label>':''),
      d=>api(url,'POST',approve?{role_id:Number(d.get('role'))}:undefined),label);
  }
}
$('main').addEventListener('click',async e=>{
  const b=e.target.closest('[data-action]');
  if(!b||saving)return;
  lock(true);
  try{await act(b.dataset.action,rows[b.closest('[data-index]')?.dataset.index])}
  catch(err){message(err.message)}
  finally{lock(false)}
});


const permissionLabels={
 'live.monitor':'방송 및 접속자 보기','live.manage':'방송 관리 (보기 포함)','live.access':'방송 시청','schedule.manage':'예배 일정 관리','schedule.view':'일정 조회',
 'notice.view':'공지 조회','notice.create':'공지 등록','notice.update':'공지 수정','notice.delete':'공지 삭제',
 'popup_notice.manage':'팝업 관리','member.view':'회원 조회','member.manage':'가입 승인 및 소속 관리',
 'role.view':'역할 조회','role.manage':'역할 관리','permission.manage':'계정 권한 관리','church.manage':'교회 관리 및 이력',
 'vod.view':'이전 공개 목록 (사용 종료)','media.video.view':'영상 조회','media.video.download':'영상 다운로드','media.video.manage':'영상 관리',
 'media.audio.view':'음성 조회','media.audio.download':'음원 다운로드','media.audio.manage':'음원 관리',
 'expense.view':'지출 조회','expense.create':'지출 작성','expense.update':'지출 수정','expense.approve':'지출 승인',
 'approval.view':'결재 조회','approval.create':'결재 작성','approval.approve':'결재 승인',
 'attendance.view':'출석 조회','attendance.manage':'출석 관리','document.view':'문서 조회',
 'document.create':'문서 작성','document.manage':'문서 관리'
};
function editableRole(role){
  return can('role.manage')&&!role.is_system&&role.permissions.every(can)&&
    (user.is_platform_admin||role.id!==current().role?.id);
}
function roleTable(items){
  const body=items.map((r,i)=>{
    const copy=can('role.manage')&&r.permissions.every(can);
    const actions=button('viewRole','보기')+(copy?button('copyRole','복사'):'')+
      (editableRole(r)?button('editRole','수정')+button('deleteRole','삭제','danger'):'');
    return `<tr data-index="${i}"><td>${esc(r.name)}</td><td>${r.is_system?'공통 기본':'교회 전용'}</td>
      <td>${r.permissions.length}개</td><td><div class="actions">${actions}</div></td></tr>`;
  }).join('');
  return '<div class="history"><table><thead><tr><th>역할</th><th>구분</th><th>권한 수</th><th>관리</th></tr></thead><tbody>'+
    (body||'<tr><td colspan="4">등록된 역할이 없습니다.</td></tr>')+'</tbody></table></div>';
}
function permissionFields(keys,values){
  const groups=[
    ['예배',['live','schedule']],['영상·음성',['vod','media']],['공지사항',['notice','popup_notice']],
    ['회원·교회',['member','role','permission','church']],['업무',['expense','approval','attendance','document']]
  ];
  const known=new Set(groups.flatMap(([,prefixes])=>prefixes));
  return [...groups,['기타',[]]].map(([title,prefixes])=>{
    const codes=keys.filter(k=>prefixes.length?prefixes.includes(k.split('.')[0]):!known.has(k.split('.')[0]));
    return codes.length?'<fieldset><legend>'+title+'</legend><div class="rights">'+
      codes.map(k=>check(esc(permissionLabels[k]||k),esc(k),values.includes(k))).join('')+'</div></fieldset>':'';
  }).join('');
}
function roleEditor(role,mode){
  const values=role?.permissions||[];
  if(mode==='view'){
    const labels=values.map(k=>'<li>'+esc(permissionLabels[k]||k)+'</li>').join('');
    return edit('역할별 권한','<strong>'+esc(role.name)+'</strong>'+
      (labels?'<ul>'+labels+'</ul>':'<p>지정된 권한이 없습니다.</p>'));
  }
  const update=mode==='edit',keys=current().effective_permissions;
  const name=update?role.name:mode==='copy'?role.name+' 복사본':'';
  const path=root()+'/roles'+(update?'/'+role.id:'');
  edit(update?'역할 수정':'역할 등록',field('역할 이름','roleName',name,'text','required maxlength="100"')+
    (update?'<p>이 역할을 사용하는 회원에게 적용됩니다. 개인별 예외는 유지됩니다.</p>':'')+
    permissionFields(keys,values),d=>api(path,update?'PUT':'POST',{
      name:d.get('roleName').trim(),permissions:keys.filter(k=>d.has(k))
    }));
}
function accountTable(items){
  const body=items.slice(0,20).map((m,i)=>`<tr data-index="${i}"><td>${esc(m.user.name)}</td>
    <td>${esc(m.user.email||m.user.phone)}</td><td>${esc(m.role?.name)}</td>
    <td>${m.approved_at?stamp(m.approved_at):'—'}</td><td>${m.user.id===user.id?'본인':button('rights','권한 설정')+(embedded&&user.is_platform_admin?button('resetMember','비밀번호 초기화'):'')}</td></tr>`).join('');
  return (adminsOnly?'':'<h3>전체 승인 회원</h3>')+'<div class="history"><table><thead><tr><th>이름</th><th>아이디</th><th>등급</th><th>승인 일시</th><th>관리</th></tr></thead><tbody>'+
    (body||'<tr><td colspan="5">해당 회원이 없습니다.</td></tr>')+'</tbody></table></div><footer>'+
    (memberOffset?button('prev','이전'):'')+(items.length>20?button('next','다음'):'')+'</footer>';
}
$('#tools').addEventListener('keydown',e=>{
  if(e.target.id==='memberSearch'&&e.key==='Enter'&&!e.isComposing)$('#tools [data-action=search]').click();
});
function permissionChanges(role,selected,previous){
  const granted=new Set(selected.filter(k=>!role.permissions.includes(k)));
  const denied=new Set(role.permissions.filter(k=>!selected.includes(k)));
  // Keep explicit exceptions even when they currently match the role defaults.
  for(const k of previous?.granted_permissions||[])if(selected.includes(k))granted.add(k);
  for(const k of previous?.denied_permissions||[])if(!selected.includes(k))denied.add(k);
  if(previous?.effective_permissions.includes('live.monitor')&&
     !previous.granted_permissions.includes('live.monitor')&&!role.permissions.includes('live.monitor'))
    granted.delete('live.monitor');
  return {role_id:role.id,granted_permissions:[...granted],denied_permissions:[...denied]};
}
async function accountEditor(member){
  const base=root();
  const roles=await api(base+'/roles');
  const existing=member?await api('/memberships/'+member.membership_id+'/permissions'):null;
  if(member?.role?.code==='platform_admin')throw Error('최상위 관리자 권한은 변경할 수 없습니다.');
  if(existing?.effective_permissions.some(k=>!can(k)))throw Error('상위 관리자만 변경할 수 있습니다.');
  const initial=member?.role?.id??roles.find(x=>x.code===(member?'member':'console_4')&&x.is_system)?.id;
  const fields=member?'<strong>'+esc(member.user.name)+'</strong>':
    field('이름','name')+field('이메일','email','','email')+
    field('비밀번호 (8자 이상)','password','','password','required minlength="8" maxlength="128" autocomplete="new-password"')+
    field('비밀번호 확인','confirm','','password','required autocomplete="new-password"');
  edit(member?'권한 설정':'관리자 등록',fields+'<label>등급<select id="grade" name="grade" required>'+
    roles.map(x=>option(x.id,x.name,x.id===initial)).join('')+'</select></label><div id="rights"></div>',d=>{
    const role=roles.find(x=>x.id===Number(d.get('grade')));
    const payload=permissionChanges(role,keys.filter(k=>d.has(k)),role.id===initial?existing:null);
    if(member)return api(base+'/memberships/'+member.membership_id+'/permissions','PATCH',payload);
    if(d.get('password')!==d.get('confirm'))throw Error('비밀번호가 일치하지 않습니다.');
    payload.account={name:d.get('name').trim(),email:d.get('email').trim(),password:d.get('password')};
    return api(base+'/administrators','POST',payload);
  });
  const keys=current().effective_permissions;
  const render=values=>$('#rights').innerHTML=permissionFields(keys,values);
  const defaults=()=>{
    const id=Number($('#grade').value);
    render(existing&&id===initial?existing.effective_permissions:roles.find(x=>x.id===id)?.permissions||[]);
  };
  $('#grade').onchange=defaults;
  if(existing)render(existing.effective_permissions);else defaults();
}
const freshMedia=()=>({folder:'',q:'',offset:0,previous:[],next:null});
let media=freshMedia();
const mediaBase=p=>root()+'/nas/'+(p==='audio'?'audio':'video');
async function mediaList(p,s){
  const id=revision;
  const path=s.q?'search?q='+encodeURIComponent(s.q):'folders?folder='+encodeURIComponent(s.folder);
  const result=await api(mediaBase(p)+'/'+path+'&manage=true&offset='+s.offset);
  if(id!==revision||s!==media)return [];
  Object.assign(s,{next:result.next_offset,version:result.version,hidden:result.hidden,pending:result.pending,total:result.total});
  if(result.pending)setTimeout(()=>{if(id===revision&&media===s)load()},3000);
  return result.items;
}
function mediaTools(){
  return (media.q?button('backFolder','폴더로 돌아가기'):media.folder?button('upFolder','상위 폴더'):'')+
    button('findFile','전체 검색')+button('visibilityReport','공개 현황')+
    (!media.q&&media.version?button('uploadFile','파일 올리기','primary'):'')+
    (user.is_platform_admin?button('folderSettings','NAS 설정'):'');
}
function mediaTable(items){
  const title=media.q?'검색 결과 · '+media.q+' ('+(media.total??0)+'건)':media.folder||'기본 폴더';
  if(media.pending)return '<p>NAS 검색 목록을 준비하고 있습니다…</p>';
  const body=items.map((r,i)=>'<tr data-index="'+i+'"><td style="overflow-wrap:anywhere">'+
    (r.folder?button('openFolder','▸ '+esc(r.name)):esc(r.name))+
    (media.q||r.title?'<br><small>'+esc(r.path)+'</small>':'')+'</td><td>'+esc(r.recorded_date?.replaceAll('-','')||'—')+
    '</td><td>'+(r.inherited?'상위 폴더 비공개':r.visible?'공개':'비공개')+'</td><td>'+button('fileSettings','설정')+'</td></tr>').join('');
  return '<h3>'+esc(title)+(media.hidden?' · 비공개':'')+'</h3><div class="history"><table><thead><tr><th>폴더 / 파일</th><th>일자</th><th>공개 상태</th><th>관리</th></tr></thead><tbody>'+
    (body||'<tr><td colspan="4">표시할 항목이 없습니다.</td></tr>')+'</tbody></table></div><footer>'+
    (media.previous.length?button('prevFiles','이전'):'')+(media.next!=null?button('nextFiles','다음'):'')+'</footer>';
}
function visibilityReport(base,folder){
  edit('공개 현황','<p>NAS 목록을 확인하고 있습니다…</p>',null);
  const target=$('#fields p');
  async function read(){
    try{
      const result=await api(base+'/folder-counts?manage=true&folder='+encodeURIComponent(folder));
      if(!target.isConnected||!dialog.open)return;
      if(result.pending){setTimeout(read,3000);return}
      const row=([name,v])=>'<tr><td>'+esc(name)+'</td><td>'+v.total+'</td><td>'+v.visible+'</td><td>'+v.hidden+'</td></tr>';
      $('#fields').innerHTML='<p>'+esc(result.path)+'</p><div class="history"><table><thead><tr><th>폴더</th><th>NAS 파일</th><th>앱 공개</th><th>비공개</th></tr></thead><tbody>'+
        row(['전체 (하위 포함)',result.summary])+result.groups.map(row).join('')+'</tbody></table></div>'+
        '<p>지원 형식만 집계합니다. NAS 변경 후 검색 목록이 갱신되기까지 시간이 걸릴 수 있습니다.</p>';
      const files=result.candidates||[];
      if(!files.length)return;
      $('#fields').insertAdjacentHTML('beforeend',
        '<strong>기존 목록에서도 미공개인 파일 '+files.length+'개</strong>'+
        '<p>의도적으로 숨긴 파일도 포함될 수 있습니다. 공개할 파일을 확인해주세요. 비공개 폴더 아래 파일은 제외됩니다.</p>'+
        check('아래 파일 전체 선택','allFiles',false)+
        '<div class="reviewFiles">'+files.map(([id,path])=>'<label><input type="checkbox" name="selected" value="'+esc(id)+'"> '+esc(path)+'</label>').join('')+'</div>');
      const all=$('[name=allFiles]'),boxes=[...document.querySelectorAll('.reviewFiles input')];
      function update(){
        const n=boxes.filter(b=>b.checked).length;
        all.checked=n===boxes.length;all.indeterminate=n>0&&!all.checked;
        $('#save').hidden=!n;$('#save').textContent=n+'개 공개';
      }
      all.onchange=()=>{for(const b of boxes)b.checked=all.checked;update()};
      $('.reviewFiles').onchange=update;
      submit=async d=>{
        const selected=d.getAll('selected');
        if(!selected.length)throw Error('공개할 파일을 선택해주세요.');
        if(!confirm(result.path+' 아래 '+selected.length+'개 파일을 열람 권한이 있는 회원에게 공개하시겠습니까?'))throw Error('공개를 취소했습니다.');
        const saved=await api(base+'/publish-reviewed','POST',{folder,version:result.version,selected});
        return saved.published+'개 파일을 공개했습니다.';
      };
    }catch(e){if(dialog.open)$('#error').textContent=e.message}
  }
  return read();
}
function mediaAction(action,r){
  const base=mediaBase(page),{version,folder}=media;
  const go=(folder,q='')=>{media={...freshMedia(),folder,q};return load()};
  switch(action){
    case 'visibilityReport':return visibilityReport(base,folder);
    case 'folderSettings':return selectPage('nas');
    case 'openFolder':return go(r.path);
    case 'backFolder':return go(folder);
    case 'upFolder':return go(folder.split('/').slice(0,-1).join('/'));
    case 'nextFiles':media.previous.push(media.offset);media.offset=media.next;return load();
    case 'prevFiles':media.offset=media.previous.pop();return load();
    case 'findFile':return edit('전체 파일 검색',field('파일명, 경로, 제목 또는 날짜','q',media.q,'search','required maxlength="150"'),d=>{
      media={...freshMedia(),folder,q:d.get('q').trim()};return '검색 결과입니다.';
    },'검색');
    case 'fileSettings':
      edit(r.folder?'폴더 설정':'파일 설정','<p>'+esc(r.path)+'</p>'+
        field('표시 이름','title',r.title||'','text','maxlength="255" placeholder="비우면 원래 이름 사용"')+
        (r.folder?'':check('날짜 자동 인식','automatic',r.automatic)+field('일자 (비우면 날짜 미상)','day',r.recorded_date||'','date',''))+
        check(r.folder?'하위 항목 공개 허용':'앱에 공개','visible',r.visible)+
        (r.inherited?'<p>상위 폴더가 비공개여서 앱에 표시되지 않습니다.</p>':''),
        d=>api(base+'/settings','PUT',{version,path:r.path,title:d.get('title'),visible:d.has('visible'),automatic:r.folder||d.has('automatic'),day:d.get('day')||null}));
      if(!r.folder){
        const auto=$('#fields input[name=automatic]'),day=$('#fields input[name=day]');
        auto.onchange=()=>{day.disabled=auto.checked};auto.onchange();
      }
      return;
    case 'uploadFile':
      return edit('NAS에 파일 올리기','<p>'+esc(folder||'기본 폴더')+' · '+(media.hidden?'비공개 폴더':'새 파일은 기본 공개됩니다.')+'</p><input type="file" name="files" multiple required accept="'+(page==='audio'?'audio':'video')+'/*">',async d=>{
        const files=d.getAll('files');
        for(const [i,file] of files.entries()){
          $('#save').textContent=(i+1)+' / '+files.length;
          const path=[folder,file.name].filter(Boolean).join('/');
          try{await api(base+'/upload?version='+encodeURIComponent(version)+'&path='+encodeURIComponent(path),'POST',file)}
          catch(e){throw Error(i+'개 완료 · '+file.name+' · '+e.message+' (남은 파일만 다시 선택해주세요.)')}
        }
        return files.length+'개를 올렸습니다.';
      },'올리기');
  }
}

function nasPanel(s){
  const line=(key,value)=>'<tr><th scope="row">'+key+'</th><td>'+esc(value||'미설정')+'</td></tr>';
  return '<h3>공통 서버</h3><div class="history"><table><tbody>'+
    line('DSM 주소',s.base_url)+line('계정',s.username)+line('영상 기본 폴더',s.video_root)+line('음원 기본 폴더',s.audio_root)+
    '</tbody></table></div><h3>이 교회의 앱 공개 폴더</h3><div class="history"><table><tbody>'+
    line('영상',s.video||'공개 안 함')+line('음성',s.audio||'공개 안 함')+
    '</tbody></table></div><footer>'+button('nasEdit','NAS 설정 변경','primary')+'</footer>';
}
function nasEditor(s,base){
  const payload=d=>({...Object.fromEntries(d),allow_http:d.has('allow_http'),version:s.version});
  const share=(kind,label)=>field(label,kind,s[kind]||'','text','placeholder="비우면 공개 안 함"')+
    '<button type="button" id="all-'+kind+'">기본 폴더 전체 사용</button><button type="button" id="pick-'+kind+'">저장된 서버에서 폴더 선택</button><div id="tree-'+kind+'"></div>';
  edit('NAS 설정','<strong>공통 서버 · 모든 교회에 적용</strong>'+
    field('DSM 주소','base_url',s.base_url,'url')+
    check('HTTP 허용 (통신이 암호화되지 않습니다)','allow_http',s.allow_http)+
    field('계정','username',s.username,'text','required autocomplete="off"')+
    field('비밀번호','password','','password','autocomplete="new-password" placeholder="'+(s.has_password?'변경할 때만 입력':'NAS 비밀번호')+'"')+
    field('영상 기본 폴더','video_root',s.video_root)+field('음원 기본 폴더','audio_root',s.audio_root)+
    '<strong>이 교회의 앱 공개 폴더</strong><p>새 파일은 기본 공개됩니다. 영상·음원 관리에서 폴더나 파일을 숨길 수 있습니다. 경로 변경 시 공개 상태를 다시 확인하세요.</p>'+
    share('video','영상 공개 경로')+share('audio','음성 공개 경로')+
    '<button type="button" id="testNas">연결 테스트</button><output id="nasResult"></output>',
    async d=>{await api(base,'PUT',payload(d));return 'NAS 설정을 저장했습니다.';});
  const form=$('#editor'),status=$('#nasResult');
  $('#testNas').onclick=async()=>{
    status.textContent='확인 중…';
    try{await api(base+'?test=true','PUT',payload(new FormData(form)));status.textContent='로그인 및 폴더 조회 성공';}
    catch(e){status.textContent=e.message}
  };
  for(const kind of ['video','audio']){
    const tree=$('#tree-'+kind);
    async function open(folder='',offset=0){
      const rootPath=s[kind+'_root'].replace(/\/+$/,'');
      const path=rootPath+(folder?'/'+folder:'');
      tree.textContent='불러오는 중…';
      try{
        const data=await api(base+'/'+kind+'/directories?folder='+encodeURIComponent(folder)+'&offset='+offset);
        tree.textContent=path;
        const add=(label,fn)=>{
          const b=document.createElement('button');b.type='button';b.textContent=label;b.onclick=fn;tree.append(b);
        };
        add('이 폴더 선택',()=>{form.elements.namedItem(kind).value=path;tree.replaceChildren()});
        if(folder)add('상위 폴더',()=>open(folder.split('/').slice(0,-1).join('/')));
        for(const item of data.items){
          if(item.folder)add('▸ '+item.name,()=>open(item.path));
          else{
            const file=document.createElement('span');
            file.textContent=item.name;
            tree.append(file);
          }
        }
        if(offset)add('이전',()=>open(folder,Math.max(0,offset-100)));
        if(data.next_offset!=null)add('다음',()=>open(folder,data.next_offset));
      }catch(e){tree.textContent=e.message}
    }
    $('#all-'+kind).onclick=()=>{
      form.elements.namedItem(kind).value=form.elements.namedItem(kind+'_root').value;
      tree.replaceChildren();
    };
    $('#pick-'+kind).onclick=()=>{
      if(['base_url',kind+'_root'].some(k=>form.elements.namedItem(k).value!==s[k])){
        tree.textContent='변경한 서버와 기본 폴더를 먼저 저장해주세요.';
        return;
      }
      open();
    };
  }
}

const churchFields=[['name','교회명',150],['pastor','담임목사',100],['phone','전화번호',32],['address','주소',255],['introduction','교회 소개',2000]];
function churchPanel(c){
  return '<div class="history"><table><tbody>'+churchFields.map(([key,label])=>
    '<tr><th scope="row">'+label+'</th><td class="body">'+esc(c[key]||'—')+'</td></tr>'
  ).join('')+'</tbody></table></div><footer>'+
    (c.can_create?button('churchAdd','새 교회 등록'):'')+
    (c.can_edit?button('churchEdit','교회 정보 수정','primary'):'')+'</footer>';
}
function churchEditor(church,create){
  const base=root(),values=create?{}:church;
  edit(create?'새 교회 등록':'교회 정보 수정',churchFields.map(([key,label,max])=>
    key==='introduction'?'<label>'+label+'<textarea name="introduction" maxlength="2000">'+esc(values[key])+'</textarea></label>':
    field(label,key,values[key]||'','text','maxlength="'+max+'"'+(key==='name'?' required':''))
  ).join(''),async d=>{
    const saved=await api(base+(create?'/registrations':''),create?'POST':'PUT',Object.fromEntries(d));
    sessionStorage.setItem(viewKey,JSON.stringify({church:saved.id,page:'profile'}));
    await openConsole();
    return create?'교회를 등록했습니다.':'교회 정보를 저장했습니다.';
  });
}

// Start after all menu state has been initialized.
if(embedded){
  openConsole().catch(error=>{
    $('#console').hidden=false;message(error.message);
  });
}else restoreLogin().catch(()=>{
  $('#console').hidden=true;
  $('#login').hidden=false;
  $('#loginError').textContent='관리자 화면을 열지 못했습니다. 브라우저의 사이트 데이터 허용 여부를 확인해주세요.';
});
