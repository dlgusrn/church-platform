const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync(__dirname+'/../backend/app/admin_web/admin.js','utf8');

function setup(fetch = async () => Response.json([]), beforeStart="") {
  const nodes = new Map();
  function querySelector(key) {
    if (!nodes.has(key)) nodes.set(key, {
      value:'1', dataset:{}, parentElement:{}, addEventListener(){}, showModal(){},
      reset(){}, replaceChildren(){this.innerHTML=''}
    });
    return nodes.get(key);
  }
  function storage(){
    const values=new Map();
    return {getItem:k=>values.get(k)??null,setItem:(k,v)=>values.set(k,v),removeItem:k=>values.delete(k)};
  }
  const context = vm.createContext({
    localStorage:storage(),sessionStorage:storage(),crypto:globalThis.crypto,
    document:{querySelector,querySelectorAll:()=>[]}, timers:{},
    URL, FormData, AbortSignal, fetch
  });
  context.setInterval=(fn,ms)=>{context.timers[ms]=fn};
  const run = code => vm.runInContext(code,context);
  querySelector('#login').hidden=querySelector('#console').hidden=true;
  run(beforeStart);
  context.started=run(source);
  run("memberships=[{church:{id:1,name:'A'},effective_permissions:['live.manage']}];user={};page=live");
  return run;
}

test('한국 시간과 자정, 정오, 저녁 표시',()=>{
  const run=setup();
  assert.equal(run("kst('2026-12-05T15:00Z')"),'2026-12-06T00:00');
  for(const [t,label] of [['00:00','AM 12:00'],['12:00','PM 12:00'],['19:00','PM 07:00']])
    assert.equal(run('clock("'+t+'")'),label);
});

test('일반 성도 관리 메뉴 숨김 및 공지 본문 이스케이프',()=>{
  const run=setup();
  assert.equal(run("Object.keys(pages).some(p=>allowed({effective_permissions:['notice.view']},p))"),false);
  assert.equal(run("esc('</textarea>')"),'&lt;/textarea&gt;');
});

test('생방송 신규 등록은 빈 링크로 시작하고 예정 상태로 저장',async()=>{
  const calls=[];
  const run=setup(async (url,o)=>{calls.push([url,o.method,JSON.parse(o.body)]);return Response.json({})});
  await run("form()");
  assert.doesNotMatch(run("$('#fields').innerHTML"),/youtu.be\/old/);
  run("const d=new FormData();d.set('title_override','');d.set('worship_type','day');d.set('youtube_url','https://youtube.com/watch?v=old')");

  await run("d.set('youtube_url','https://youtu.be/fresh');submit(d)");
  assert.equal(calls.length,1);
  assert.equal(calls[0][0],'/api/v1/churches/1/live-broadcasts');
  assert.equal(calls[0][1],'POST');
  assert.equal(calls[0][2].status,'scheduled');
  assert.equal(calls[0][2].youtube_url,'https://youtu.be/fresh');
});

test('일반 공지의 선택 교회와 팝업 전체 교회 및 한국 시간 전송',async()=>{
  let body;
  const run=setup(async (url,o)=>{
    if(o.body)body=JSON.parse(o.body);
    return Response.json([{id:1,name:'A'},{id:2,name:'B'}]);
  });
  await run("user.is_platform_admin=true;page='notices';form()");
  assert.match(run("$('#fields').innerHTML"),/value="2"/);
  await run("const d=new FormData();d.set('target','2');submit(d)");
  assert.deepEqual(body.audience,{all_churches:false,church_ids:[2]});
  assert.equal(body.starts_at,undefined);
  await run("page=popup;form()");
  await run("d.set('all','on');d.set('start','2026-12-05T12:00');d.set('end','2026-12-05T13:00');submit(d)");
  assert.deepEqual(body.audience,{all_churches:true,church_ids:[]});
  assert.equal(body.starts_at,'2026-12-05T12:00+09:00');
  assert.throws(()=>run("d.set('end',d.get('start'));submit(d)"),/종료 시각/);
});

test('동시 인증 만료 시 한 번만 갱신',async()=>{
  let count=0;
  const run=setup(async (url,o)=>{
    if(url.endsWith('/refresh')){count++;return Response.json({access_token:'new'})}
    return new Response(null,{status:o.headers.Authorization==='Bearer new'?204:401});
  });
  await run("tokens={access_token:'old',refresh_token:'r'};Promise.all([api('/a'),api('/b')])");
  assert.equal(count,1);
});

test('로그아웃 전 요청이 새 세션으로 재시도되지 않음',async()=>{
  let count=0;
  const run=setup(async ()=>{count++;return new Response(null,{status:401})});
  await assert.rejects(run("tokens={};const p=api('/a');logout();tokens={};p"),/세션/);
  assert.equal(count,1);
});

test('dashboard and history menus respect separate permissions',()=>{
  const run=setup();
  assert.equal(run("allowed(current(),'dashboard')"),true);
  assert.equal(run("allowed(current(),'admin-events')"),false);
  assert.equal(run("allowed({effective_permissions:['church.manage']},'admin-events')"),true);
});

test('broadcast controls send only the intended status',async()=>{
  const calls=[];
  const run=setup(async (url,o)=>{
    if(o.method==='PATCH')calls.push([url,JSON.parse(o.body).status]);
    return Response.json([]);
  });
  await run("act('toggle',{id:3,status:'scheduled'})");
  await run("act('toggle',{id:3,status:'live'})");
  await run("act('toggle',{id:3,status:'ended'})");
  const path='/api/v1/churches/1/live-broadcasts/3';
  assert.deepEqual(calls,[[path,'live'],[path,'ended']]);
  await run('submit()');
  assert.equal(calls[2][1],'live');
});

test('pending and history show escaped account labels',()=>{
  const run=setup();
  assert.match(run("page=pending;row({user:{name:'Kim',display_name:'KimB'}},0)"),/KimB/);
  assert.match(run("historyTable([{actor:'<Kim>',created_at:0}])"),/&lt;Kim&gt;/);
});

test('방송 목록은 수정과 상태 변경만 표시',()=>{
  const run=setup();
  for(const status of ['scheduled','live','ended']){
    const html=run(`row({status:'${status}'},0)`);
    assert.match(html,/data-action="edit"/);
    assert.match(html,/data-action="toggle"/);
    assert.doesNotMatch(html,/YouTube 확인|다음 예배 등록|data-action="copy"/);
  }
});

test('관리 기록은 빈 목록과 한국 시각, 대상, 작업 내용을 표로 표시',()=>{
  const run=setup();
  assert.match(run('historyTable([])'),/colspan="4"/);
  const html=run("historyTable([{created_at:0,resource:'live_broadcasts',target_id:3,action:'<시작>'}])");
  assert.match(html,/<table>/);
  assert.match(html,/1970-01-01 09:00/);
  assert.match(html,/방송 #3/);
  assert.match(html,/&lt;시작&gt;/);
});

test('방송 중 접속자 변경은 플레이어를 유지하고 종료하면 명단을 비움',()=>{
  const run=setup();
  run(`const data={live:{youtube_url:'https://youtu.be/test',display_title:'예배'},viewers:[]};
    renderDashboard(data)`);
  assert.match(run("$('#stream').innerHTML"),/embed\/test/);
  assert.match(run("$('#people').innerHTML"),/현재 접속자가 없습니다/);
  run("$('#stream').innerHTML='playing';data.viewers.push({name:'<Kim>',entered_at:0});renderDashboard(data)");
  assert.equal(run("$('#stream').innerHTML"),'playing');
  assert.match(run("$('#people').innerHTML"),/1명[\s\S]*&lt;Kim&gt;/);
  run('renderDashboard({live:null,viewers:[]})');
  assert.equal(run("$('#people').hidden"),true);
  assert.equal(run("$('#people').innerHTML"),'');
});

test('공지사항 메뉴 하나에서 일반과 팝업을 각각 등록',async()=>{
  const run=setup();
  await run("current().effective_permissions=['notice.create','popup_notice.manage'];selectChurch()");
  assert.equal(run("$('nav').innerHTML"),'<button data-page="notices">공지사항</button>');
  assert.match(run("$('#noticeTabs').innerHTML"),/일반.*팝업/);
  assert.match(run("$('#tools').innerHTML"),/일반 등록/);
  await run('selectPage(popup)');
  assert.equal(run("$('#title').textContent"),'공지사항');
  assert.match(run("$('#tools').innerHTML"),/팝업 등록/);
  assert.match(run("$('#noticeTabs').innerHTML"),/aria-pressed="true">팝업/);
});

test('팝업 전용 권한과 일반 수정 전용 권한 분리',async()=>{
  const run=setup();
  await run("current().effective_permissions=['popup_notice.manage'];selectChurch()");
  assert.equal(run('page'),'popup-notices');
  assert.doesNotMatch(run("$('#noticeTabs').innerHTML"),/일반/);
  await run("current().effective_permissions=['notice.update'];selectChurch()");
  assert.equal(run('page'),'notices');
  assert.doesNotMatch(run("$('#noticeTabs').innerHTML"),/팝업/);
  assert.equal(run("$('#tools').innerHTML"),'');
});

test('대시보드는 접속자 이름과 인원만 표시',async()=>{
  const run=setup(async()=>Response.json({approved:10,pending:2,live:{youtube_url:'https://youtu.be/test'},
    viewers:[{name:'이름A',status:'approved',entered_at:0}]}));
  await run("selectPage('dashboard')");
  assert.equal(run("$('#metrics').innerHTML"),'');
  assert.equal(run("$('#tools').innerHTML"),'');
  assert.equal(run("$('#message').textContent"),'');
  assert.match(run("$('#people').innerHTML"),/1명[\s\S]*<li>이름A<\/li>/);
  assert.doesNotMatch(run("$('#people').innerHTML"),/승인|입장|15초|한국 시간|badge/);
});

test('가입 처리 후 집계 갱신 및 다른 메뉴 전환 시 제거',async()=>{
  let counts={approved:3,pending:1};
  const run=setup(async url=>Response.json(url.endsWith('/dashboard')?counts:[]));
  await run("current().effective_permissions=['member.view','member.manage','church.manage'];selectPage(pending)");
  assert.equal(run('page'),'memberships/pending');
  assert.match(run("$('#metrics').innerHTML"),/승인 회원.*3명.*가입 대기.*1명/);
  counts={approved:4,pending:0};
  await run('load()');
  assert.match(run("$('#metrics').innerHTML"),/4명.*0명/);
  await run("selectPage('admin-events')");
  assert.equal(run("$('#metrics').innerHTML"),'');
});

test('회원 조회 전용 권한은 집계만 열람',async()=>{
  const calls=[];
  const run=setup(async url=>{calls.push(url);return Response.json({approved:2,pending:1})});
  await run("current().effective_permissions=['member.view'];selectChurch()");
  assert.deepEqual(calls,['/api/v1/churches/1/dashboard']);
  assert.match(run("$('#metrics').innerHTML"),/2명.*1명/);
  assert.equal(run("$('#rows').innerHTML"),'');
});

test('모든 메뉴에서 새로고침 버튼 제거',()=>{
  const run=setup();
  assert.doesNotMatch(run("Object.keys(pages).map(p=>{page=p;return tools()}).join('')"),/새로고침|reload/);
});

test('직접 입력일 때만 예배 이름 표시 및 필수 처리',async()=>{
  const run=setup();
  await run('form()');
  for(const type of ['night','custom','day']){
    run(`$('[name=worship_type]').value='${type}';$('[name=worship_type]').onchange()`);
    assert.equal(run("$('[name=custom_worship_name]').parentElement.hidden"),type!=='custom');
    assert.equal(run("$('[name=custom_worship_name]').required"),type==='custom');
  }
});

test('같은 탭 새로고침 후 인증과 교회, 메뉴 복원',async()=>{
  const run=setup(async url=>Response.json(url.endsWith('/refresh')?{access_token:'fresh'}:
    url.endsWith('/me')?{name:'관리자'}:url.endsWith('/memberships')?
    [{church:{id:1,name:'하늘문교회'},status:'approved',effective_permissions:['live.manage']}]:[]));
  await run("sessionStorage.setItem(tabKey,'abc');sessionStorage.setItem(viewKey,JSON.stringify({church:1,page:live}));restoreLogin()");
  assert.equal(run('tokens.access_token'),'fresh');
  assert.equal(run('page'),'live-broadcasts');
  assert.equal(run("$('#context').textContent"),'하늘문교회');
  assert.match(run('tools()'),/기본 비밀번호/);
  run('logout()');
  assert.equal(run('sessionStorage.getItem(tabKey)'),null);
  assert.equal(run('sessionStorage.getItem(viewKey)'),null);
});

test('아이디 저장 해제 즉시 삭제',()=>{
  const run=setup();
  run("localStorage.setItem(idKey,'test@example.org');fillIdentifier()");
  assert.equal(run("$('[name=identifier]').value"),'test@example.org');
  run("$('#remember').checked=false;$('#remember').onchange();logout()");
  assert.equal(run("$('[name=identifier]').value"),'');
});

test('예배 일정은 작은 카드로 표시',()=>{
  const run=setup();
  assert.match(run("page=schedule;row({time:'19:00',title:'예배'},0)"),/class="schedule".*PM 07:00/);
});

test('대시보드 1초 조회로 입장과 퇴장 반영 및 재생 유지',async()=>{
  const viewers=[];
  const run=setup(async()=>Response.json({live:{youtube_url:'https://youtu.be/test'},viewers}));
  await run("selectPage('dashboard')");
  run("$('#stream').innerHTML='playing'");
  viewers.push({name:'테스트'});
  await run('timers[1000]()');
  assert.match(run("$('#people').innerHTML"),/테스트/);
  viewers.pop();
  await run('timers[1000]()');
  assert.doesNotMatch(run("$('#people').innerHTML"),/테스트/);
  assert.equal(run("$('#stream').innerHTML"),'playing');
});

test('방송 보기 등급은 대시보드만 노출',()=>{
  const run=setup();
  assert.equal(run("current().effective_permissions=['live.monitor'];visiblePages().join()"),'dashboard');
});
test('가입 승인 관리, 관리자 관리, 이력 순서 및 복합 권한',()=>{
  const run=setup();
  assert.equal(run("current().effective_permissions=['member.view','permission.manage','church.manage'];visiblePages().map(heading).join()"),'가입 승인 관리,교회 정보,이력');
  assert.equal(run("current().effective_permissions.push('role.view');visiblePages().map(heading).join()"),'가입 승인 관리,교회 정보,권한 관리,관리자 관리,이력');
});
test('등급과 다른 개별 허용 및 제외만 전송',()=>{
  assert.equal(setup()("JSON.stringify(permissionChanges({id:4,permissions:['a','b']},['b','c']))"),
    '{"role_id":4,"granted_permissions":["c"],"denied_permissions":["a"]}');
});
test('일정 삭제는 확인 후 해당 교회와 일정으로 요청',async()=>{
  const calls=[];
  const run=setup(async(url,opts)=>{calls.push([url,opts.method]);return new Response(null,{status:204})});
  await run("page=schedule;act('delete',{id:8,title:'예배'})");
  assert.equal(calls.length,0);
  await run('submit()');
  assert.deepEqual(calls,[['/api/v1/churches/1/worship-schedules/8','DELETE']]);
});

test('영상과 음원 메뉴 권한 분리',()=>{
  const run=setup();
  assert.equal(run("current().effective_permissions=['media.video.manage'];visiblePages().join()"),'videos');
  assert.equal(run("current().effective_permissions=['media.audio.manage'];visiblePages().join()"),'audio');
  assert.doesNotMatch(run("page='audio';tools()"),/NAS 설정/);
  assert.match(run('user.is_platform_admin=true;tools()'),/NAS 설정/);
});
test('NAS 설정은 최상위 관리자만 열고 공개 경로를 안전하게 표시한다',async()=>{
  const run=setup(async()=>Response.json({base_url:'https://nas.example',username:'<admin>',video:'/교회/<영상>',audio:''}));
  assert.equal(run("visiblePages().includes('nas')"),false);
  assert.equal(run("user.is_platform_admin=true;visiblePages().includes('nas')"),true);
  await run("page='nas';load()");
  const html=run("$('#rows').innerHTML");
  assert.match(html,/&lt;영상&gt;/);
  assert.match(html,/공개 안 함/);
  assert.doesNotMatch(html,/<admin>/);
  await run("act('nasEdit')");
  assert.match(run("$('#fields').innerHTML"),/autocomplete="new-password"/);
});

test('NAS 설정 저장은 선택한 교회와 설정 버전을 사용한다',async()=>{
  const calls=[];
  const run=setup(async(url,o)=>{calls.push([url,o.method,JSON.parse(o.body)]);return Response.json({ok:true})});
  await run("page='nas';rows=[{version:'v1'}];act('nasEdit')");
  await run("const d=new FormData();d.set('video','/video/A');submit(d)");
  assert.deepEqual(calls,[['/api/v1/churches/1/nas','PUT',{video:'/video/A',allow_http:false,version:'v1'}]]);
});

test('교회 정보 수정과 새 교회 등록 권한을 분리한다',async()=>{
  const run=setup(async()=>Response.json({name:'<교회>',can_edit:true,can_create:false}));
  await run("selectPage('profile')");
  const html=run("$('#rows').innerHTML");
  assert.match(html,/&lt;교회&gt;/);
  assert.match(html,/교회 정보 수정/);
  assert.doesNotMatch(html,/새 교회 등록/);
  assert.match(run('churchPanel({can_create:true})'),/새 교회 등록/);
  await run("act('churchEdit')");
  assert.match(run("$('#fields').innerHTML"),/담임목사/);
});
test('교회 수정과 신규 등록은 각각 현재 교회의 API를 사용한다',async()=>{
  const calls=[];
  const run=setup(async(url,o)=>{
    calls.push([url,o.method,JSON.parse(o.body)]);
    return Response.json({id:o.method==='POST'?2:1});
  });
  run("openConsole=async()=>{};page='profile';rows=[{name:'A'}];const data=new FormData();data.set('name','B')");
  await run("act('churchEdit')");
  await run('submit(data)');
  await run("act('churchAdd')");
  await run('submit(data)');
  assert.deepEqual(calls,[['/api/v1/churches/1','PUT',{name:'B'}],['/api/v1/churches/1/registrations','POST',{name:'B'}]]);
  assert.equal(run('JSON.parse(sessionStorage.getItem(viewKey)).church'),2);
});

test('전체 메뉴는 각 화면을 한 번만 표시하고 일반과 팝업은 같은 메뉴 사용',()=>{
  const run=setup();
  const html=run('navigation(Object.keys(pages))');
  const links=Array.from(html.matchAll(/data-page="([^"]+)"/g),m=>m[1]);
  assert.deepEqual(links.sort(),Array.from(run('Object.keys(pages).filter(p=>p!==popup)')).sort());
  assert.deepEqual(Array.from(html.matchAll(/<summary>(.*?)<\/summary>/g),m=>m[1]),
    ['예배 관리','미디어 관리','회원 관리','교회 관리']);
  assert.equal(html.match(/name="admin-menu"/g).length,4);
});

test('교회 권한에 따라 빈 그룹과 NAS를 숨기고 팝업 전용 계정도 공지사항 이용',()=>{
  const run=setup();
  const html=run("current().effective_permissions=['popup_notice.manage','media.audio.manage'];navigation(visiblePages())");
  assert.match(html,/data-page="popup-notices">공지사항/);
  assert.match(html,/미디어 관리<\/summary><button data-page="audio"/);
  assert.doesNotMatch(html,/예배 관리|회원 관리|교회 관리|영상 관리|NAS 설정/);
  assert.match(run('user.is_platform_admin=true;navigation(visiblePages())'),/교회 관리<\/summary><button data-page="nas"/);
});

test('저장한 하위 메뉴를 열고 대시보드로 이동하면 그룹을 접음',async()=>{
  const run=setup();
  await run(`
    const buttons=['dashboard',live].map(page=>({dataset:{page},
      setAttribute(k,v){this[k]=v},removeAttribute(k){delete this[k]}}));
    const group={querySelector:()=>buttons[1]['aria-current']};
    document.querySelectorAll=q=>q==='nav button'?buttons:q==='nav details'?[group]:[];
    selectChurch()
  `);
  assert.equal(run('group.open'),true);
  assert.equal(run("buttons[1]['aria-current']"),'page');
  await run("selectPage('dashboard')");
  assert.equal(run('group.open'),false);
  assert.equal(run("buttons[0]['aria-current']"),'page');
  assert.equal(run("buttons[1]['aria-current']"),undefined);
});

for(const [page,kind] of [['videos','video'],['audio','audio']]){
  test(kind+' 관리에서 연결 폴더와 공개 설정을 바로 표시',async()=>{
    const calls=[];
    const run=setup(async url=>{
      calls.push(url);
      return Response.json({version:'v',items:[{folder:true,name:'<설교>',path:'설교',inherited:true}],next_offset:null});
    });
    await run("selectPage('"+page+"')");
    assert.match(calls[0],new RegExp('/nas/'+kind+'/folders.*manage=true'));
    assert.match(run("$('#rows').innerHTML"),/&lt;설교&gt;.*상위 폴더 비공개/);
    assert.doesNotMatch(run("$('#tools').innerHTML"),/등록 목록/);
    await run("mediaAction('openFolder',rows[0])");
    assert.ok(calls[1].includes(encodeURIComponent('설교')));
  });
}
test('권한 관리는 조회 권한으로 열고 관리 권한에 따라 편집 기능을 표시한다',()=>{
  const run=setup();
  run("page='roles';current().effective_permissions=['role.view'];permissionTabs()");
  assert.match(run('navigation(visiblePages())'),/회원 관리.*권한 관리/);
  assert.equal(run('tools()'),'');
  assert.equal(run("$('#noticeTabs').innerHTML"),'');
  run("const r={id:9,name:'<성도>',permissions:[],is_system:true}");
  assert.doesNotMatch(run('roleTable([r])'),/editRole|copyRole|deleteRole|<성도>/);
  run("current().effective_permissions.push('role.manage')");
  assert.match(run('tools()'),/역할 등록/);
  assert.match(run('roleTable([r])'),/copyRole/);
  assert.doesNotMatch(run('roleTable([r])'),/editRole|deleteRole/);
  assert.match(run('roleTable([{...r,is_system:false}])'),/editRole.*deleteRole/);
  assert.equal(run("current().role={id:9};editableRole({...r,is_system:false})"),false);
  assert.equal(run("editableRole({...r,id:10,is_system:false,permissions:['church.manage']})"),false);
});

test('회원별 권한에서 전체 승인 회원을 조회하고 관리자 등록 버튼을 숨긴다',async()=>{
  const urls=[];
  const run=setup(async url=>{urls.push(url);return Response.json([])});
  await run("current().effective_permissions=['role.view','member.view','permission.manage'];selectPage('roles')");
  assert.match(run("$('#noticeTabs').innerHTML"),/역할별 권한.*회원별 권한/);
  await run("act('policy1')");
  assert.match(urls.at(-1),/memberships\/approved.*admins_only=false/);
  assert.match(run('tools()'),/memberSearch/);
  assert.doesNotMatch(run('tools()'),/addAdmin/);
  await run("act('policy0')");
  assert.equal(urls.at(-1),'/api/v1/churches/1/roles');
});

test('역할 복사, 수정, 삭제는 선택 교회 API와 올바른 메서드를 사용한다',async()=>{
  const calls=[];
  const run=setup(async (url,o)=>{calls.push([url,o.method,o.body]);return Response.json({})});
  run("page='roles';current().effective_permissions=['role.view','role.manage','media.audio.view'];const r={id:7,name:'방송',permissions:['media.audio.view'],is_system:false};const d=new FormData();d.set('roleName','음성');d.set('media.audio.view','on')");
  await run("act('copyRole',r)");
  assert.match(run("$('#fields').innerHTML"),/media.audio.view.*checked.*음성 조회/);
  await run('submit(d)');
  await run("act('editRole',r)");
  await run('submit(d)');
  await run("act('deleteRole',r)");
  assert.equal(calls.length,2);
  await run('submit(d)');
  assert.deepEqual(calls.map(c=>c.slice(0,2)),[['/api/v1/churches/1/roles','POST'],['/api/v1/churches/1/roles/7','PUT'],['/api/v1/churches/1/roles/7','DELETE']]);
  assert.deepEqual(JSON.parse(calls[0][2]),{name:'음성',permissions:['media.audio.view']});
});

test('기존 개인 예외와 방송 관리에 따라 파생된 권한을 구분한다',()=>{
  const run=setup();
  const payload=run(`permissionChanges({id:2,permissions:['live.manage','a']},['live.manage','live.monitor','a'],
    {effective_permissions:['live.manage','live.monitor','a'],granted_permissions:['a'],denied_permissions:['b']})`);
  assert.deepEqual(JSON.parse(JSON.stringify(payload)),{role_id:2,granted_permissions:['a'],denied_permissions:['b']});
});

test('스크립트 실행만으로 새 탭 로그인 화면이 열린다',async()=>{
  const run=setup();
  await run('started');
  assert.equal(run("$('#login').hidden"),false);
  assert.doesNotMatch(require('node:fs').readFileSync(__dirname+'/../backend/app/admin_web/index.html','utf8'),/관리자 화면을 여는 중|id="startup"/);
});
test('스크립트 시작 시 기존 탭 세션을 자동으로 복원한다',async()=>{
  const run=setup(async url=>Response.json(url.endsWith('/refresh')?{access_token:'fresh'}:
    url.endsWith('/me')?{name:'관리자'}:url.endsWith('/memberships')?
    [{church:{id:1,name:'교회'},status:'approved',effective_permissions:['live.manage']}]:[]),
    "sessionStorage.setItem('church.admin.tab','abc');sessionStorage.setItem('church.admin.view',JSON.stringify({church:1,page:'live-broadcasts'}))");
  await run('started');
  assert.equal(run("$('#console').hidden"),false);
  assert.equal(run("$('#login').hidden"),true);
  assert.equal(run('tokens.access_token'),'fresh');
});

test('공개 현황은 검토 후 확인한 파일만 현재 폴더에 공개한다',async()=>{
  const writes=[];
  const run=setup(async(url,options)=>{
    if(options.method==='POST'){
      writes.push([url,JSON.parse(options.body)]);
      return Response.json({published:1});
    }
    return Response.json({path:'/video/A',version:'v1',summary:{total:5,visible:4,hidden:1},
      groups:[],candidates:[['id','A/<영상>.mp4']]});
  });
  run(`dialog.showModal=()=>dialog.open=true;
    $('#fields p').isConnected=true;
    $('#fields').insertAdjacentHTML=(_,html)=>$('#fields').innerHTML+=html;
    globalThis.confirm=()=>false;`);
  await run("visibilityReport('/nas/video','A')");
  assert.match(run("$('#fields').innerHTML"),/A\/&lt;영상&gt;/);
  await assert.rejects(run("submit({getAll:()=>['id']})"),/취소/);
  assert.equal(writes.length,0);
  await run("confirm=()=>true;submit({getAll:()=>['id']})");
  assert.deepEqual(writes,[['/api/v1/nas/video/publish-reviewed',{folder:'A',version:'v1',selected:['id']}]]);
});

test('영상과 음원 목록은 각 파일에 YYYYMMDD를 표시한다',()=>{
  const run=setup();
  for(const page of ['videos','audio']){
    const html=run("page='"+page+"';mediaTable([{name:'낮예배',recorded_date:'2026-12-08'},{name:'밤예배',recorded_date:'2026-12-08'}])");
    assert.equal(html.split('20261208').length,3);
  }
});
