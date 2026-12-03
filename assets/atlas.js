'use strict';
const get = id => document.getElementById(id);
const two = n => String(n).padStart(2,'0');
const rows = atlas.chapters.flatMap((chapter, c) => chapter.lessons.map((lesson, l) => ({...lesson, c, l})));
const canvas = get('canvas');
const gl = canvas.getContext('webgl2',{alpha:false,antialias:false,depth:false,stencil:false,preserveDrawingBuffer:false});
const vertexSource = '#version 300 es\nvoid main(){vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(p*2.0-1.0,0.,1.);}';
const state={id:-1,time:0,param:1,yaw:0,playing:!matchMedia('(prefers-reduced-motion: reduce)').matches,speed:1,scale:1,dirty:true};
let lastFrame=0,slowFrames=0,fastFrames=0,currentProgram=null,vertex=null,drag=null;
let pendingShader=null;
const programs=new Map();
const anchor=id=>'#study-'+two(id+1);
function hashId(){const m=/^#study-(\d{1,2})$/.exec(location.hash);return m?Math.max(0,Math.min(rows.length-1,Number(m[1])-1)):0;}
function setText(id,value){get(id).textContent=value;}
function compile(type,source){
 const shader=gl.createShader(type);gl.shaderSource(shader,source);gl.compileShader(shader);
 if(!gl.getShaderParameter(shader,gl.COMPILE_STATUS)){
   const log=gl.getShaderInfoLog(shader);gl.deleteShader(shader);throw Error(log);
 }
 return shader;
}
function compileProgram(id,source){
 if(!vertex)vertex=compile(gl.VERTEX_SHADER,vertexSource);
 const fragment=compile(gl.FRAGMENT_SHADER,source);
 const handle=gl.createProgram();gl.attachShader(handle,vertex);gl.attachShader(handle,fragment);gl.linkProgram(handle);gl.deleteShader(fragment);
 if(!gl.getProgramParameter(handle,gl.LINK_STATUS)){const log=gl.getProgramInfoLog(handle);gl.deleteProgram(handle);throw Error(log);}
 const item={handle};
 for(const name of ['uResolution','uTime','uParam','uYaw'])item[name]=gl.getUniformLocation(handle,name);
 if(programs.size>=6){const oldest=programs.keys().next().value;gl.deleteProgram(programs.get(oldest).handle);programs.delete(oldest);}
 programs.set(id,item);return item;
}
function draw(frameWidth,frameHeight){
 if(!gl||!currentProgram||gl.isContextLost())return;
 const rect=canvas.getBoundingClientRect();
 const density=Math.min(1.55,window.devicePixelRatio||1)*state.scale;
 const width=frameWidth||Math.max(1,Math.round(rect.width*density));
 const height=frameHeight||Math.max(1,Math.round(rect.height*density));
 if(canvas.width!==width||canvas.height!==height){canvas.width=width;canvas.height=height;}
 gl.viewport(0,0,width,height);gl.useProgram(currentProgram.handle);
 gl.uniform2f(currentProgram.uResolution,width,height);gl.uniform1f(currentProgram.uTime,state.time);
 gl.uniform1f(currentProgram.uParam,state.param);gl.uniform1f(currentProgram.uYaw,state.yaw);
 gl.drawArrays(gl.TRIANGLES,0,3);state.dirty=false;
 const time=state.time.toFixed(2);
 const scrub=get('scrub');scrub.max=String(Math.max(Number(scrub.max)||16,Math.ceil(state.time/16)*16));scrub.value=time;if(get('elapsed').textContent!==time)setText('elapsed',time);
}
function loop(now){
 const dt=lastFrame?(now-lastFrame)/1000:0;lastFrame=now;
 if(!document.hidden && state.playing && !get('course-index').open && currentProgram){
   state.time+=Math.min(.4,dt)*state.speed;
   if(dt>.047){slowFrames++;fastFrames=0;}else if(dt>0&&dt<.023){fastFrames++;slowFrames=0;}else{slowFrames=0;fastFrames=0;}
   if(slowFrames>=10){state.scale=Math.max(.50,state.scale*.84);slowFrames=0;}
   if(fastFrames>=120){state.scale=Math.min(1,state.scale*1.08);fastFrames=0;}
   draw();
 }else if(state.dirty)draw();
 requestAnimationFrame(loop);
}
function numberText(n){return Number(n).toLocaleString('en-US',{maximumFractionDigits:5,useGrouping:false});}
function changeParameter(value){
 const r=rows[state.id];state.param=Number(value);setText('value',numberText(state.param));instrumentReadout(state.id,state.param);
 get('parameter').setAttribute('aria-valuetext',numberText(state.param)+' '+r.unit);state.dirty=true;
}
function updatePlay(){
 const b=get('play');b.firstElementChild.className=state.playing?'pause-symbol':'play-symbol';
 b.lastElementChild.textContent=state.playing?'Pause':'Play';b.setAttribute('aria-label',state.playing?'Pause experiment':'Play experiment');
}
function reveal(open){get('observation').hidden=!open;get('reveal').setAttribute('aria-expanded',String(open));get('reveal').firstChild.textContent=open?'Hide explanation ':'Explain the result ';get('reveal').lastElementChild.textContent=open?'−':'+';}
function makeLessonLink(id,indexView){
 const a=document.createElement('a');a.href=anchor(id);a.className=indexView?'index-lesson':'';
 if(state.id===id){a.classList.add('active');a.setAttribute('aria-current','step');}
 const num=document.createElement('span');num.textContent=two(id+1);a.append(num,document.createTextNode(rows[id].title));
 if(indexView)a.addEventListener('click',()=>get('course-index').close());return a;
}
async function loadLesson(id){
 pendingShader?.abort();
 const request=new AbortController();
 pendingShader=request;
 currentProgram=null;
 const row=rows[id],chapter=atlas.chapters[row.c];get('scrub').max='16';state.id=id;state.time=id===0?2.45:0;state.yaw=0;state.scale=1;state.dirty=true;slowFrames=fastFrames=0;
 get('shader-download').href=row.shader;
 get('shader-download').download=row.shader.split('/').pop();
 get('shader-view').href='https://github.com/gokayfem/kinetic-atlas/blob/main/'+row.shader;
 get('lesson-film').href=row.clip;
 const code=two(row.c+1);setText('chapter-line','Chapter '+code+'  /  '+chapter.title);setText('index-number',two(id+1));
 setText('lesson-title',row.title);document.title=row.title+' · Kinetic Atlas';setText('question',row.question);
 setText('chapter-code',code+'.'+two(row.l+1));setText('equation',row.equation);setText('explanation',row.explanation);setText('assumption','Model assumptions · '+row.assumption);
 setText('parameter-label',row.control);setText('unit',row.unit);setText('low',numberText(row.min));setText('high',numberText(row.max));
 const slider=get('parameter');Object.assign(slider,{min:row.min,max:row.max,step:row.step,value:row.initial});changeParameter(slider.value);
 setText('sequence-chapter','Chapter '+code+' of '+two(atlas.chapters.length));setText('sequence-title',chapter.title);
 const sequence=get('sequence');sequence.replaceChildren(...rows.map((r,i)=>r.c===row.c?makeLessonLink(i,false):null).filter(Boolean));
 get('prev').disabled=id===0;get('next').disabled=id===rows.length-1;reveal(false);
 get('camera-label').textContent=id===0?'TRACKING  /  DRAG TO ORBIT':'DRAG TO ORBIT';
 canvas.setAttribute('aria-label',row.title+'. '+row.question+' Drag horizontally to change the camera angle.');
 const message=get('gpu-message');
 message.hidden=false;
 if(!gl){message.textContent='Enable WebGL 2 to run this experiment, or watch the narrated explainer below.';return;}
 try{
   message.textContent='Loading experiment…';
   if(!programs.has(id)){
     const response=await fetch(row.shader,{signal:request.signal});
     if(!response.ok)throw Error('Shader request failed: '+response.status);
     const source=await response.text();
     if(request.signal.aborted||gl.isContextLost())return;
     compileProgram(id,source);
   }
   currentProgram=programs.get(id);message.hidden=true;draw();
 }catch(err){
   if(request.signal.aborted)return;
   message.textContent='The live experiment could not start. Watch the narrated explainer below.';
   console.error(err);
 }
}
function renderIndex(){
 const query=get('search').value.trim().toLowerCase(),groups=document.createElement('div');groups.className='index-groups';
 atlas.chapters.forEach((c,idx)=>{
   const entries=rows.map((r,i)=>({r,i})).filter(({r,i})=>r.c===idx&&[r.title,c.title,two(i+1),r.equation].join(' ').toLowerCase().includes(query));
   if(!entries.length)return;const section=document.createElement('section');section.className='index-group';
   const title=document.createElement('h3');title.textContent='CH. '+two(idx+1)+' / '+c.title;section.append(title,...entries.map(({i})=>makeLessonLink(i,true)));groups.append(section);
 });
 const list=get('index-list');list.replaceChildren(groups);
 if(!groups.childElementCount){const p=document.createElement('p');p.className='empty';p.textContent='No matching experiments.';list.replaceChildren(p);}
}
function step(n){const id=state.id+n;if(id>=0&&id<rows.length)location.hash=anchor(id);}
get('next').onclick=()=>step(1);get('prev').onclick=()=>step(-1);
get('open-index').onclick=()=>{get('search').value='';renderIndex();get('course-index').showModal();document.body.classList.add('modal-open');get('search').focus();};
get('close-index').onclick=()=>get('course-index').close();
get('course-index').onclose=()=>{document.body.classList.remove('modal-open');lastFrame=0;};get('search').oninput=renderIndex;
get('play').onclick=()=>{state.playing=!state.playing;lastFrame=0;if(!state.playing){state.scale=1;state.dirty=true;}updatePlay();};
get('rate').onclick=()=>{const rates=[1,.5,.25,2];state.speed=rates[(rates.indexOf(state.speed)+1)%rates.length];setText('rate',state.speed+'×');get('rate').setAttribute('aria-label','Playback speed, '+state.speed+' times');};
get('scrub').oninput=e=>{state.playing=false;state.scale=1;state.time=Number(e.target.value);state.dirty=true;lastFrame=0;updatePlay();};
get('reset').onclick=()=>{state.time=0;state.dirty=true;lastFrame=0;};
get('parameter').oninput=e=>changeParameter(e.target.value);
get('reveal').onclick=()=>reveal(get('observation').hidden);
async function expand(){
 const stage=get('stage');
 try{if(document.fullscreenElement){await document.exitFullscreen();}else if(stage.classList.contains('cinema')){stage.classList.remove('cinema');}else if(stage.requestFullscreen){await stage.requestFullscreen();}else{stage.classList.add('cinema');}}
 catch{stage.classList.toggle('cinema');}
 updateCinema();
}
function updateCinema(){const on=Boolean(document.fullscreenElement||get('stage').classList.contains('cinema'));get('expand').setAttribute('aria-label',on?'Exit cinema view':'Enter cinema view');get('expand').title=get('expand').getAttribute('aria-label');state.dirty=true;}
get('expand').onclick=expand;document.addEventListener('fullscreenchange',updateCinema);
canvas.onpointerdown=e=>{drag={id:e.pointerId,x:e.clientX,yaw:state.yaw};canvas.setPointerCapture(e.pointerId);};
canvas.onpointermove=e=>{if(drag&&e.pointerId===drag.id){state.yaw=drag.yaw+(e.clientX-drag.x)/Math.max(200,canvas.clientWidth)*2.8;state.dirty=true;}};
canvas.onlostpointercapture=()=>drag=null;
document.addEventListener('keydown',e=>{
 if(get('course-index').open||e.ctrlKey||e.altKey||e.metaKey||['INPUT','TEXTAREA','SELECT'].includes(e.target.tagName))return;
 if(e.code==='Space'&&!['BUTTON','A'].includes(e.target.tagName)){e.preventDefault();get('play').click();}
 if(e.key==='ArrowLeft')step(-1);if(e.key==='ArrowRight')step(1);
 if(e.key==='Escape'&&get('stage').classList.contains('cinema')){get('stage').classList.remove('cinema');updateCinema();}
});
canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();pendingShader?.abort();currentProgram=null;get('gpu-message').hidden=false;setText('gpu-message','Restoring the graphics context…');});
canvas.addEventListener('webglcontextrestored',()=>{vertex=null;programs.clear();loadLesson(state.id);});
new ResizeObserver(()=>state.dirty=true).observe(canvas);document.addEventListener('visibilitychange',()=>lastFrame=0);
addEventListener('hashchange',()=>loadLesson(hashId()));loadLesson(hashId());updatePlay();requestAnimationFrame(loop);
