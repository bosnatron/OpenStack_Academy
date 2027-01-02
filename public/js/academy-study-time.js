(() => {
  'use strict';
  const lesson=document.currentScript?.dataset.lessonId;
  if (!lesson || !window.crypto?.getRandomValues) return;
  const links=document.querySelectorAll('.study-assessment-link');
  const csrf=document.querySelector('meta[name="csrf-token"]')?.content;
  if (!csrf) return;
  let active=null, idleTimer=null, lastInteraction=performance.now();
  const idleMs=300000;
  // A long scheduling gap or a wall/monotonic clock disagreement may mean
  // the device slept. Do not infer study time across an unobserved interval.
  let lastTickPerf=performance.now(), lastTickWall=Date.now();
  function interrupted() {
    const perf=performance.now(), wall=Date.now();
    const perfGap=perf-lastTickPerf, wallGap=wall-lastTickWall;
    const previous=lastTickPerf;
    lastTickPerf=perf;lastTickWall=wall;
    return wallGap>20000 || perfGap>20000 || wallGap<0 || Math.abs(wallGap-perfGap)>2000 ? previous : null;
  }
  const token=()=>Array.from(crypto.getRandomValues(new Uint8Array(16)),n=>n.toString(16).padStart(2,'0')).join('');
  function request(session,sequence,action,when) {
    const eventAt=action==='open' || (action==='close' && !Number.isFinite(session.anchorServer))
      ? 0 : Math.floor(session.anchorServer+Math.max(0,when-session.anchorPerf)/1000);
    const body=new URLSearchParams({lesson_id:lesson,tab_token:session.token,sequence:String(sequence),action,event_at:String(eventAt)});
    return fetch('/academy/api/study/time/activity',{method:'POST',credentials:'same-origin',keepalive:true,
      headers:{'X-CSRF-Token':csrf},body}).then(response=>{if(!response.ok) throw new Error('study unavailable');return response.json();}).then(result=>{
        if (action==='open') {if (!Number.isFinite(Number(result.observed_at))) throw new Error('study unavailable');session.anchorServer=Number(result.observed_at);session.anchorPerf=performance.now();}
        return result;
      });
  }
  function queue(session,action) {
    const sequence=++session.sequence,when=performance.now();
    const result=session.pending.then(()=>request(session,sequence,action,when));
    session.pending=result.catch(()=>{});
    return result;
  }
  function stop(at) {
    if (idleTimer) clearTimeout(idleTimer);idleTimer=null;
    if (!active) return;
    const session=active;active=null;const sequence=++session.sequence,when=typeof at==='number'?at:performance.now();
    // Start a keepalive request immediately while the page is still alive.
    // A late older heartbeat is ignored by the server's sequence check.
    request(session,sequence,'close',when).catch(()=>{});
  }
  function idleSchedule() {
    if (idleTimer) clearTimeout(idleTimer);
    idleTimer=setTimeout(()=>{if(performance.now()-lastInteraction>=idleMs) stop();else idleSchedule();},Math.max(0,idleMs-(performance.now()-lastInteraction)));
  }
  function begin() {
    if (active || document.hidden || !document.hasFocus()) return;
    const session={token:token(),sequence:0,pending:Promise.resolve(),interaction:false};active=session;
    lastInteraction=performance.now();lastTickPerf=lastInteraction;lastTickWall=Date.now();idleSchedule();
    queue(session,'open').then(()=>{links.forEach(link=>{link.hidden=false;});}).catch(()=>{if(active===session) stop();});
  }
  function interaction() {
    if (document.hidden || !document.hasFocus()) return;
    const gap=interrupted();if (active && gap!==null) stop(gap);
    lastInteraction=performance.now();
    if (!active) begin();
    else {active.interaction=true;idleSchedule();}
  }
  for (const name of ['scroll','wheel','pointerdown','touchstart','keydown'])
    document.addEventListener(name,interaction,{passive:true});
  document.addEventListener('visibilitychange',()=>{if(document.hidden) stop();});
  window.addEventListener('blur',()=>stop());
  document.addEventListener('freeze',()=>stop());
  window.addEventListener('pagehide',stop);
  window.addEventListener('pageshow',event=>{if(event.persisted) stop();});
  setInterval(()=>{
    if (!active) return;
    const gap=interrupted();
    if (gap!==null) {stop(gap);return;}
    if (document.hidden || !document.hasFocus() || performance.now()-lastInteraction>=idleMs) {stop();return;}
    const session=active,action=session.interaction?'interaction':'heartbeat';session.interaction=false;
    queue(session,action).catch(()=>{if(active===session) stop();});
  },10000);
  begin();
})();
