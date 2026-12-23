/*{"id":"club","name":"Your Club's Matches","summary":"Upcoming matches and the live score in your club's shirt colors. Tap the shirt to switch between this season's kits","symbol":"tshirt","category":"رياضة","sizes":["small","medium","large","extraLarge","live"],"hosts":["site.api.espn.com","a.espncdn.com","www.ceeuropa.cat"],"refresh":30,"step":15,"options":[],"config":"club"}*/
const CONFIG = {"id":86,"name":"Real Madrid","league":"esp.1","names":{},"crests":{},"kits":[{"bg":["#FDFBF8","#F3EDEB","#E8E1DE"],"ink":"#092F30","sub":"#435B59","accent":"#A32551","trim":"#0B4242","piping":"#E35985","corner":"#E35985","cornerLines":3,"collar":"round","pattern":"waves","shirt":{"body":"#F9F3EE","detail":"#0B4242","dot":"#D65180"}},{"bg":["#164A45","#0B3734","#062A2B"],"ink":"#FFFBEE","sub":"#D2E5DB","accent":"#FAE8BD","trim":"#EEE9D6","piping":"#0B3734","corner":"#F2EBDD","cornerLines":3,"collar":"round","pattern":"diamonds","shirt":{"body":"#10413E","detail":"#F4EAD4","dot":"#F4EAD4"}},{"bg":["#9F3457","#851F43","#64102D"],"ink":"#FFFAED","sub":"#F9E4E7","accent":"#FFEDC8","trim":"#F4EBD4","piping":"#851F43","corner":"#F1E8D3","cornerLines":3,"collar":"v","pattern":"checks","patternColor":"#35001D","shirt":{"body":"#98254C","detail":"#F4EAD4","dot":"#F4EAD4"}}]};
const CDN='https://a.espncdn.com/i/', RM=CDN+'teamlogos/soccer/500/'+CONFIG.id+'.png', H=3600000;
const LEAGUES={'esp.1':'La Liga','esp.copa_del_rey':'Copa del Rey','esp.super_cup':'Spanish Super Cup','uefa.champions':'Champions League','uefa.super_cup':'UEFA Super Cup','fifa.cwc':'Club World Cup','club.friendly':'Friendly','fifa.intercontinental_cup':'Intercontinental Cup','uefa.europa':'Europa League','uefa.europa.conf':'Conference League','eng.1':'Premier League','eng.fa':'FA Cup','eng.league_cup':'League Cup','eng.charity':'Community Shield','ger.1':'Bundesliga','ger.dfb_pokal':'DFB-Pokal','ita.1':'Serie A','ita.coppa_italia':'Coppa Italia','fra.1':'Ligue 1','fra.coupe_de_france':'Coupe de France','ksa.1':'Saudi Pro League','ksa.kings.cup':'Copa del Rey','afc.champions':'AFC Champions League Elite','afc.cup':'AFC Champions League Two','egy.1':'Egyptian Premier League','caf.champions':'CAF Champions League','ned.1':'Eredivisie','por.1':'Primeira Liga','tur.1':'Süper Lig','usa.1':'MLS','bra.1':'Brasileirão','arg.1':'Argentine Primera'};
const NAMES={'getafe':'Getafe','ce europa':'Europa','europa':'Europa','levante':'Levante','malaga':'Málaga','lask linz':'LASK Linz','lask':'LASK','deportivo':'Deportivo','barcelona':'Barcelona','atletico madrid':'Atlético Madrid','atletico':'Atlético Madrid','athletic club':'Athletic Club','athletic':'Athletic Club','real sociedad':'Real Sociedad','real betis':'Real Betis','betis':'Real Betis','alaves':'Alavés','almeria':'Almería','deportivo alaves':'Alavés','racing santander':'Racing','racing':'Racing','osasuna':'Osasuna','real oviedo':'Oviedo','sevilla':'Sevilla','girona':'Girona','mallorca':'Mallorca','celta vigo':'Celta Vigo','celta':'Celta Vigo','villarreal':'Villarreal','rayo vallecano':'Rayo Vallecano','valencia':'Valencia','espanyol':'Espanyol','elche':'Elche','real valladolid':'Valladolid','las palmas':'Las Palmas','leganes':'Leganés','sporting cp':'Sporting','bayern munich':'Bayern Munich','liverpool':'Liverpool','manchester city':'Manchester City','chelsea':'Chelsea','arsenal':'Arsenal','paris saint-germain':'Paris Saint-Germain','borussia dortmund':'Dortmund','juventus':'Juventus','internazionale':'Inter Milan','ac milan':'Milan','benfica':'Benfica','ajax amsterdam':'Ajax','napoli':'Napoli','tottenham hotspur':'Tottenham','bayer leverkusen':'Leverkusen','manchester united':'Manchester United','as monaco':'Monaco','galatasaray':'Galatasaray','atalanta':'Atalanta','porto':'Porto','newcastle united':'Newcastle','psg':'Paris Saint-Germain','inter milan':'Inter Milan','real madrid':'Real Madrid','al hilal':'Al Hilal','al nassr':'Al Nassr','al ittihad':'Al Ittihad','al ahli':'Al Ahli','al shabab':'Al Shabab','al ettifaq':'Al Ettifaq','al taawoun':'Al Taawoun','al fateh':'Al Fateh','al fayha':'Al Fayha','al khaleej':'Al Khaleej','al qadsiah':'Al Qadsiah','al riyadh':'Riyadh','al hazem':'Al Hazem','al okhdood':'Al Okhdood','damac':'Damac','neom':'Neom','abha':'Abha','al diriyah':'Diriyah','aston villa':'Aston Villa','everton':'Everton','west ham united':'West Ham','brighton & hove albion':'Brighton','crystal palace':'Crystal Palace','fulham':'Fulham','brentford':'Brentford','wolverhampton wanderers':'Wolves','nottingham forest':'Nottingham Forest','afc bournemouth':'Bournemouth','leeds united':'Leeds','sunderland':'Sunderland','burnley':'Burnley','as roma':'Roma','roma':'Roma','lazio':'Lazio','fiorentina':'Fiorentina','bologna':'Bologna','rb leipzig':'Leipzig','marseille':'Marseille','lyon':'Lyon','lille':'Lille'};
for(const k in CONFIG.names||{})NAMES[k.toLowerCase()]=CONFIG.names[k];
const score=t=>t.score==null?'–':String(typeof t.score==='object'?(t.score.displayValue??t.score.value??'–'):t.score);
const clockOf=(st,code)=>/HALFTIME|HALF_TIME/.test(code)?'Half-time':/SUSPEND|DELAY/.test(code)?'Stopped':/SHOOTOUT/.test(code)?'Penalties':(st.displayClock||'').replace(/'/g,'')+(st.displayClock?'′':'');
// بداية افتراضية للعداد: الدقيقة من المصدر، والثواني يكملها الآيفون. نثبتها إذا الفرق بسيط عشان ما ينط الوقت
const baseOf=(clock,now,old)=>{const p=/′/.test(clock)?clock.match(/\d+/g):null;if(!p)return null;const est=now-(+p[0]+(+p[1]||0)-.5)*6e4;return old&&Math.abs(old-est)<9e4?old:est};
const QUARTER=9e5,FRESH=6e5;
// المباراة اللي يخصها النشاط الحي الآن: من ربع ساعة قبلها إلى بعد ما تنتهي بشوي
function current(ctx){const D=ctx.data;if(!D)return null;if(ctx.sample&&D.demo)return D.demo;const g=D.games||[];return g.find(m=>m.state==='in')||g.find(m=>m.valid&&m.at-QUARTER<=ctx.now&&ctx.now<m.at+3*H)||(D.last&&ctx.now>=D.last.at&&ctx.now-D.last.at<3*H?D.last:null)}
// وقت اللعب نطلب هذي المباراة لحالها: النتيجة والوقت والاستحواذ والتسديدات
function follow(ctx){
 const m=current(ctx);if(!m||m.state==='post'||!m.id||!m.slug)return null;
 const root='https://site.api.espn.com/apis/site/v2/sports/soccer/'+m.slug+'/',d=x=>new Date(x).toISOString().slice(0,10).replace(/-/g,'');
 let c=null,st=null,box=null;
 try{const e=(http.getJSON(root+'scoreboard?limit=200&dates='+d(m.at-24*H)+'-'+d(m.at+24*H)).events||[]).find(x=>String(x.id)===String(m.id));if(e){c=e.competitions[0];st=c.status||e.status}}catch(err){console.log(String(err))}
 const more=()=>{const s=http.getJSON(root+'summary?event='+m.id);box=(s.boxscore||{}).teams||[];return s.header.competitions[0]};
 if(!c){c=more();st=c.status}
 const mine=x=>+((x.team||{}).id||x.id)===CONFIG.id,us=c.competitors.find(mine),op=c.competitors.find(x=>!mine(x)),typ=st.type||{};if(!us||!op)return null;
 const state=typ.completed?'post':typ.state||m.state,read=(x,k)=>{const v=((x||{}).statistics||[]).find(y=>y.name===k);return v?parseFloat(v.displayValue??v.value):NaN};
 let a=us,b=op;if(state!=='pre'&&isNaN(read(a,'possessionPct'))){try{if(!box)more();a=box.find(mine);b=box.find(x=>!mine(x))}catch(err){console.log(String(err))}}
 const pair=k=>{const v=[read(a,k),read(b,k)];return v.some(isNaN)?null:v},stats={ball:pair('possessionPct'),shots:pair('totalShots'),target:pair('shotsOnTarget')},clock=clockOf(st,typ.name||'');
 const next={...m,state,clock,base:state==='in'?baseOf(clock,ctx.now,m.base):null,seen:ctx.now,us:state==='pre'?m.us:score(us),them:state==='pre'?m.them:score(op),stats:stats.ball||stats.shots?stats:m.stats};
 const D=ctx.data;return state==='post'?{...D,games:D.games.filter(x=>x.id!==m.id),last:next}:{...D,games:D.games.map(x=>x.id===m.id?next:x)};
}
function load(ctx){
 if(ctx.live&&ctx.data){const now=follow(ctx);if(now)return now}
 const base='https://site.api.espn.com/apis/site/v2/sports/soccer/all/',url=base+'teams/'+CONFIG.id+'/schedule';
 const fix=http.getJSON(url+'?fixture=true'),done=http.getJSON(url);
 if(!Array.isArray(fix.events)||!Array.isArray(done.events))throw Error('schedule');
 const map={}, norm=s=>(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
 const add=e=>{
 const c=(e.competitions||[])[0];if(!c||!c.competitors)return;
 const us=c.competitors.find(x=>+x.team.id===CONFIG.id),op=c.competitors.find(x=>+x.team.id!==CONFIG.id);if(!us||!op)return;
 const t=op.team, st=c.status||e.status||{}, typ=st.type||{}, code=typ.name||'', old=map[e.id]||{}, league=e.league||{}, slug=league.slug||Object.keys(LEAGUES).find(x=>({'esp.1':/laliga|la-liga/,'esp.copa_del_rey':/copa-del-rey/,'esp.super_cup':/spanish-super/,'uefa.champions':/uefa-champions/,'uefa.super_cup':/uefa-super/,'fifa.cwc':/club-world-cup/,'club.friendly':/friendly/}[x]||/^none$/).test(e.season?.slug||''))||'', at=Date.parse(e.date||c.date);
 if(!isFinite(at)||/CANCELED|CANCELLED|POSTPONED|ABANDONED/.test(code))return;
 const state=typ.completed?'post':typ.state||'pre'; if(old.state==='post'&&state!=='post'||old.state==='in'&&state==='pre')return;
 const crest=(CONFIG.crests||{})[t.id]?CONFIG.crests[t.id]:+t.id===21290?'https://www.ceeuropa.cat/wp-content/uploads/2026/01/CEEuropa_2000x2000px.png':t.logos?.[0]?.href||t.logo||old.logo||null;
 const name=NAMES[norm(t.displayName)]||NAMES[norm(t.shortDisplayName)]||old.name||t.shortDisplayName||t.displayName||'TBD';
 const clock=clockOf(st,code),was=[...((ctx.data||{}).games||[]),(ctx.data||{}).last].find(x=>x&&x.id===e.id)||{};
 map[e.id]={id:e.id,slug:slug||old.slug||league.slug||'',stats:state==='pre'?null:was.stats||null,base:state==='in'?baseOf(clock,ctx.now,was.base):null,seen:ctx.now,at,state,clock,name,logo:crest,us:score(us),them:score(op),home:c.neutralSite?0:us.homeAway==='home'?1:-1,valid:e.timeValid!==false&&c.timeValid!==false&&!/TBD/.test(code),league:LEAGUES[slug]||old.league||league.shortName||league.name||'Match',cup:league.alternateId||old.cup||{'esp.1':'15','esp.copa_del_rey':'80','esp.super_cup':'431','uefa.champions':'2','uefa.europa':'2310','eng.1':'23','ger.1':'10','ita.1':'12','fra.1':'9'}[slug]||({'740':'15','3951':'80','776':'2'}[(e.uid||'').split('~l:').pop().split('~')[0]])||null};
 };
 fix.events.concat(done.events).forEach(add);
 let partial=false;
 try{const board=http.getJSON(base+'scoreboard?limit=500');(board.events||[]).filter(e=>(e.status||{}).type?.state!=='pre').forEach(add)}catch(err){partial=Object.values(map).some(x=>x.state!=='post'&&Math.abs(ctx.now-x.at)<3*H)}
 const games=Object.values(map).sort((a,b)=>a.at-b.at),last=games.filter(x=>x.state==='post'&&x.at<=ctx.now).pop();
 return {games:games.filter(x=>x.state!=='post'&&x.at>=ctx.now-(x.valid?4:24)*H).slice(0,6),last:last||null,partial};
}
const tzShift=t=>{const p={};new Intl.DateTimeFormat('en-US',{timeZone:globalThis.__tz||'Asia/Riyadh',hourCycle:'h23',year:'numeric',month:'numeric',day:'numeric',hour:'numeric',minute:'numeric'}).formatToParts(new Date(t)).forEach(x=>p[x.type]=+x.value);return Math.round((Date.UTC(p.year,p.month-1,p.day,p.hour,p.minute)-t)/9e5)*9e5};
// مثال للمعاينة قبل الإضافة
function sample(ctx){const d=24*H,t=Math.floor(ctx.now/d)*d+15.25*H,g=(n,id,name,league,cup,home,at)=>({at,state:'pre',clock:'',name,logo:CDN+'teamlogos/soccer/500/'+id+'.png',us:'–',them:'–',home,valid:true,league,cup});
 return {games:[g(0,2922,'Getafe','La Liga','15',1,t+4*d),g(1,1538,'Levante','La Liga','15',-1,t+9*d),g(2,83,'Barcelona','Copa del Rey','80',1,t+13*d),g(3,94,'Valencia','La Liga','15',-1,t+17*d),g(4,132,'Bayern Munich','Champions League','2',1,t+21*d),g(5,89,'Real Sociedad','La Liga','15',1,t+25*d)],last:{...g(6,244,'Real Betis','La Liga','15',-1,t-3*d),state:'post',us:'3',them:'1'},demo:{...g(7,83,'Barcelona','La Liga','15',1,ctx.now-62.6*6e4),state:'in',clock:'63′',base:ctx.now-62.6*6e4,seen:ctx.now,us:'2',them:'1',stats:{ball:[58,42],shots:[11,7],target:[5,3]}},partial:false}}
// أحداث النشاط الحي: الجارية الآن، ثم أقرب ثلاث مباريات خلال أسبوع
function live(ctx){
 const D=ctx.data;if(!D)return [];
 const now=current(ctx),K=CONFIG.kits[(ctx.state.kit||0)%CONFIG.kits.length],hot=[K.accent,K.corner,K.trim].find(x=>x&&lum(x)>.24)||'#FFFFFF',W='#FFFFFF';
 const soon=(D.games||[]).filter(m=>m!==now&&m.state==='pre'&&m.valid&&m.at-QUARTER>ctx.now&&m.at<ctx.now+168*H).slice(0,3);
 return [now,...soon].filter(Boolean).map(m=>{
 const pre=m.state==='pre',on=m.state==='in',began=pre&&ctx.now>=m.at,img=(src,n)=>({type:'image',url:src||RM,mode:'fit',width:n,height:n,fallback:'shield.fill'}),t=(v,n,c,o)=>ui.text(String(v),n,{color:c||W,weight:'bold',align:'center',monospacedDigit:true,...o});
 const clock=n=>on?(m.base?ui.live(m.base,'timer',n,{hours:false,color:hot,weight:'bold',align:'center',width:n*4}):t(m.clock||'Live',n,hot)):pre?(began?t('Started',n,hot):ui.live(m.at,'timer',n,{color:hot,weight:'bold',align:'center',width:n*4})):t('Full time',n,hot);
 const pts=n=>ui.h([t(m.us,n),t('-',Math.max(11,n*.8),'white/0.6'),t(m.them,n)],{spacing:n*.18,align:'center'});
 const side=(src,name)=>ui.v([img(src,44),t(name,12,W,{maxWidth:84})],{align:'center',spacing:4,width:88,anchor:'center'});
 return {key:'g'+(m.id||m.at),start:m.at-QUARTER,end:pre?m.at:on?(m.seen||ctx.now)+FRESH:m.at+3*H,finished:m.state==='post',after:pre||on,poll:on?20:60,tint:hot,mark:pre?null:m.us+'-'+m.them,
 title:CONFIG.name+' vs '+m.name,line:pre?(began?'Kick-off':'Starting soon'):CONFIG.name+' '+m.us+', '+m.name+' '+m.them+(on?'  '+m.clock:'  Full time'),
 compactLeading:ui.h([img(RM,23),pre?null:t(m.us,16)],{spacing:5}),compactTrailing:pre?clock(13):ui.h([t(m.them,16),img(m.logo,23)],{spacing:5}),minimal:pre?img(RM,22):pts(13),
 expanded:{leading:side(RM,CONFIG.name),trailing:side(m.logo,m.name),center:ui.v([pre?t('VS',22,'white/0.6'):pts(34),clock(15)],{align:'center',width:120,anchor:'center'}),bottom:m.stats?numbers(m.stats,322,W,'white/0.65',hot):t(m.league,12,'white/0.65',{width:'fill',anchor:'center',padding:{v:6}})}};
 });
}
// مراحل تجريبية بنفس خصمك الجاي: قبل، وأثناء اللعب، والنهاية
function scenes(ctx){
 const g=((ctx.data||{}).games||[]).find(m=>m.state==='pre')||sample(ctx).games[0];
 const at=(name,ago,state,us,them,clock,stats)=>{const m={...g,id:'demo',slug:'',valid:true,state,at:ctx.now-ago*6e4,us:String(us),them:String(them),clock,base:/′/.test(clock)?ctx.now-(parseInt(clock)-.5)*6e4:null,seen:ctx.now,stats:stats?{ball:stats[0],shots:stats[1],target:stats[2]}:null};return {name,data:state==='post'?{games:[],last:m,partial:false}:{games:[m],last:null,partial:false}}};
 return [at('Before kick-off',-9,'pre','–','–',''),at('First half',31,'in',1,0,'31′',[[61,39],[6,2],[3,1]]),at('Half-time',50,'in',1,1,'Half-time',[[57,43],[8,5],[4,3]]),at('Second half',96,'in',2,1,'78′',[[58,42],[13,9],[6,4]]),at('Full time',116,'post',2,1,'',[[56,44],[15,11],[7,5]])];
}
// ثلاث مقارنات: رقمنا يمين ورقمهم يسار، والشريط بينهم بنسبة كل فريق
function numbers(S,w,ink,sub,hot){
 const cw=(w-28)/3,one=(p,name,pct)=>{if(!p)return null;const sum=p[0]+p[1]||1,bw=cw-(pct?58:40),mine=Math.max(4,Math.min(bw-6,(bw-2)*(sum===1&&!p[0]?.5:p[0]/sum))),bar=(n,c,o)=>({type:'shape',kind:'capsule',fill:c,width:n,height:5,opacity:o}),n=(v,c)=>ui.text(Math.round(v)+(pct?'%':''),12,{color:c,weight:'bold',monospacedDigit:true,width:pct?27:18,align:'center',anchor:'center'});
 return ui.v([ui.text(name,11,{color:sub,weight:'medium',align:'center'}),ui.h([n(p[0],hot),bar(mine,hot,1),bar(bw-2-mine,ink,.35),n(p[1],ink)],{align:'center',spacing:2})],{align:'center',spacing:3,width:cw,anchor:'center'})};
 return ui.h([one(S.ball,'Possession',true),one(S.shots,'Shots'),one(S.target,'On target')],{spacing:14,width:w,anchor:'center',align:'center'});
}
function onAction(ctx){return {...ctx.state,kit:ctx.action.name==='kit'?((ctx.state.kit||0)+1)%CONFIG.kits.length:ctx.state.kit}}
const lum=c=>{const n=parseInt(c.slice(1),16),f=v=>{v/=255;return v<=.03928?v/12.92:((v+.055)/1.055)**2.4};return .2126*f(n>>16)+.7152*f(n>>8&255)+.0722*f(n&255)};
// نقشة القماش. الثلاث الأولى ناعمة، والباقي أشكال كبيرة بلون القميص الثاني
function fabric(kit,w,h){
 const p=kit.pattern,c=kit.patternColor||kit.ink,big=o=>({fill:c,opacity:kit.patternOpacity??o}),out=[];
 if(['waves','diamonds','checks'].includes(p)){
 const D=p==='diamonds',C=p==='checks',step=D?32:C?12:10;let weave='',grain='';
 for(let y=-20,r=0;y<h+20;y+=step,r++)for(let x=(r%2?(D?-16:C?-12:-5):0);x<w+16;x+=step){
 if(D){weave+=`M${x} ${y}l14 -14 14 14 -14 14z m5 0l9 -9 9 9 -9 9z m5 0l4 -4 4 4 -4 4z M${x+14} ${y+11}v6 M${x+11} ${y+14}h6`;grain+=`M${x+14} ${y-2}l2 2 -2 2 -2 -2z M${x+28} ${y-1}l1 1 -1 1 -1 -1z`}
 else if(C){weave+=`M${x} ${y}l3 -3 3 3 -3 3z m6 6l3 -3 3 3 -3 3z`;if((Math.floor(x/12)+r)%5===0)grain+=`M${x} ${y}l6 -6 6 6 -6 6z`}
 else weave+=`M${x} ${y}l2 -2 3 3 3 -3 2 2 M${x} ${y+3}l2 -2 3 3 3 -3 2 2`;
 }
 out.push(C?{d:weave,fill:c,opacity:kit.patternOpacity??.096}:{d:weave,stroke:c,lineWidth:D?.9:.62,opacity:kit.patternOpacity??(D?.102:.041),...(D?{dash:[.95,1.5]}:{})});if(grain)out.push({d:grain,fill:kit.ink,opacity:.038});
 return out;
 }
 const n=kit.patternCount||7;let d='';
 if(p==='stripes'){const s=w/n;for(let i=1;i<n;i+=2)d+=draw.rect(i*s,0,s,h);out.push({d,...big(1)})}
 else if(p==='hoops'){const s=h/n;for(let i=1;i<n;i+=2)d+=draw.rect(0,i*s,w,s);out.push({d,...big(1)})}
 else if(p==='pinstripes'){for(let x=w/(n*4);x<w;x+=w/(n*2))d+=draw.line(x,0,x,h);out.push({d,stroke:c,lineWidth:1,opacity:kit.patternOpacity??.35})}
 else if(p==='halves')out.push({d:draw.rect(0,0,w/2,h),...big(1)});
 else if(p==='sash')out.push({d:draw.poly([[w,0],[w,h*.34],[w*.34,h],[0,h],[0,h*.94],[w*.72,0]]),...big(1)});
 else if(p==='chevrons'){for(let y=-20;y<h+40;y+=26)d+=`M0 ${y}L${w/2} ${y+22}L${w} ${y}`;out.push({d,stroke:c,lineWidth:7,opacity:kit.patternOpacity??.12})}
 else if(p==='zigzag'){for(let y=8;y<h+10;y+=22){d+=`M-6 ${y}`;for(let x=-6,u=1;x<w+8;x+=12,u=-u)d+=`l12 ${9*u}`}out.push({d,stroke:c,lineWidth:2.4,opacity:kit.patternOpacity??.14})}
 return out;
}
function render(ctx){
 const w=ctx.width,h=ctx.height,s=ctx.family==='small',A=ctx.family==='live',l=ctx.family==='large',xl=ctx.family==='extraLarge',kits=CONFIG.kits,k=(ctx.state.kit||0)%kits.length,K=kits[k],NK=kits[(k+1)%kits.length].shirt,D=ctx.data,now=ctx.now,stale=!!ctx.error||!!D?.partial;
 const [top,mid,end]=K.bg,{ink,sub,accent,trim}=K,darkBg=lum(mid)<.18,items=fabric(K,w,h);
 const corner=s?29:42;
 for(let i=0;i<(K.cornerLines??0);i++){const b=corner-i*(s?6.5:8);items.push({d:draw.line(w-b-4,-4,w+4,b+4),stroke:K.corner||trim,lineWidth:s?3.2:4,opacity:.9})}
 const c=w*.5, wide=s?30:48, collar=K.collar==='v'?`M${c-wide} -7 L${c} 7 L${c+wide} -7`:`M${c-wide} -7 Q${c} 14 ${c+wide} -7`;
 items.push({d:collar,stroke:trim,lineWidth:7},{d:collar,stroke:K.piping||mid,lineWidth:1.5,y:-2});
 const bg={dir:'rtl',align:'center',padding:0,background:{gradient:'linear',from:'topLeading',to:'bottomTrailing',colors:[top,mid,end]},backdrop:ui.canvas(w,h,items)};
 const text=(v,n=13,col=ink,weight='semibold',props={})=>ui.text(String(v),n,{color:col,weight,align:'center',...props}),sym=(a,n,col=sub)=>ui.sym(a,n,{color:col}),gap=()=>ui.gap(),center={align:'center',anchor:'center'},row=(kids,spacing=4,props={})=>ui.h(kids,{...center,spacing,...props}),col=(kids,spacing=0,props={})=>ui.v(kids,{...center,spacing,...props});
 const img=(src,n,alt='shield.fill')=>src?{type:'image',url:src,mode:'fit',width:n,height:n,fallback:alt}:sym(alt,n*.77);
 const cup=(m,n)=>img(m.cup?CDN+'leaguelogos/soccer/500'+(darkBg&&['80','2'].includes(String(m.cup))?'-dark':'')+'/'+m.cup+'.png':null,n,'trophy');
 const kit=ui.tap('kit',ui.canvas(36,36,[{d:'M14 9 Q18 14 22 9 L28 12 L26 17 L23.5 16 L23.5 26 L12.5 26 L12.5 16 L10 17 L8 12 Z',fill:NK.body,stroke:ink,lineWidth:1.1},{d:'M14 9 Q18 15 22 9 M9 12 L11 13 M27 12 L25 13',stroke:NK.detail,lineWidth:1.1},NK.stripe?{d:'M15.2 12 V25.4 M18 14.4 V25.4 M20.8 12 V25.4',stroke:NK.stripe,lineWidth:1.6}:null,{d:draw.circle(21,16,1.2),fill:NK.dot}],{width:36,height:36}));
 const warn=stale&&D?sym('wifi.slash',12,accent):null;
 const overlay=body=>({...bg,content:ui.z([body,ui.h([kit],{width:36,height:36,x:w/2-(s?23:27),y:-h/2+(s?23:26),anchor:'center'})],{width:'fill',height:'fill',...center})});
 const games=D?.games||[],live=games.find(m=>m.state==='in'),recent=D?.last&&now>=D.last.at&&(now-D.last.at<8*H||stale&&!games.length)?D.last:null;
 const next=games.filter(m=>m.state==='pre'&&(stale||m.at>=now-(m.valid?4:24)*H));
 const list=[A?current(ctx):live||recent,...next].filter(Boolean).slice(0,xl?6:3),m=list[0];
 if(!m){const empty=!D?'Couldn\'t load the matches':'No matches scheduled';return overlay(col([img(RM,s?52:xl?130:l?95:54),text(CONFIG.name,s?16:20),row([!D||stale?sym('wifi.slash',12,accent):null,text(empty,s?12:14,sub)],5),!D?ui.tap('refresh',row([sym('arrow.clockwise',13,accent),text('Try again',12,accent)],4,{height:36})):null],s||!l&&!xl?4:8))}
 const shift=tzShift(now),date=a=>new Date(a+shift),days=['Sunday','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'],months=['January','February','March','April','May','June','July','August','September','October','November','December'];
 const day=(a,full=true)=>{const d=date(a),diff=Math.floor((a+shift)/(24*H))-Math.floor((now+shift)/(24*H));return (full?(diff===0?'Today':diff===1?'Tomorrow':days[d.getUTCDay()])+', ':'')+d.getUTCDate()+' '+(full?months[d.getUTCMonth()]:months[d.getUTCMonth()].slice(0,3))};
 const time=a=>{const d=date(a),hr=d.getUTCHours();return (hr%12||12)+':'+String(d.getUTCMinutes()).padStart(2,'0')+(hr>=12?' PM':' AM')};
 const left=(a,short=false)=>{const min=Math.ceil((a-now)/60000),hr=Math.floor(min/60),dy=Math.floor(hr/24);if(min<=0)return 'Waiting for an update';if(dy>0){const t=dy===1?'day':dy===2?'2 days':dy+' days';return (short?'':'In ')+t+(hr%24?' and '+hr%24+' h':'')}return (short?'':'In ')+(hr?hr+' h ':'')+(min%60?min%60+' min':'')};
 const stat=(g,n=12,short=false)=>{const playing=g.state==='in';if(playing||g.state==='post')return row([playing?sym('circle.fill',6,accent):null,text(playing?((stale?'Last update':'Live')+'  '+g.clock):'Full time',n,accent,'bold')]);if(!g.valid)return text('Time not set',n,sub);if(g.at>now&&g.at-now<24*H&&g.at-now>0)return row([text('Left',n,accent),ui.live(g.at,'timer',n,{weight:'bold',width:n*4.6,align:'center',color:accent,monospacedDigit:true})],2);return text(left(g.at,short),n,accent,'bold')};
 const main=(g,n)=>g.state==='pre'?text(g.valid?time(g.at):day(g.at,false),g.valid?n:n*.61,ink,'bold',{monospacedDigit:true}):row([text(g.us,n,ink,'bold'),text('–',n*.64,sub),text(g.them,n,ink,'bold')],n*.2);
 const comp=(g,n=12)=>row([cup(g,n+7),text(g.league,n,ink,'semibold',{maxWidth:s?(stale?54:75):l?165:115})],5);
 const venue=g=>g.home===1?'Home':g.home===-1?'Away':'Neutral ground';
 const sep=(vertical=false)=>({type:'shape',kind:'rect',fill:ink,opacity:.16,width:vertical?1:'fill',height:vertical?h-40:1});

 if(A){
 const on=m.state==='in',pre=m.state==='pre',began=pre&&now>=m.at,old=on&&now>(m.seen||now)+FRESH-1000,side=(src,name)=>col([img(src,50),text(name,13,ink,'bold',{maxWidth:100})],5,{width:104});
 const under=on&&!old?row([sym('circle.fill',7,accent),m.base?ui.live(m.base,'timer',16,{hours:false,weight:'bold',width:62,align:'center',color:accent,monospacedDigit:true}):text(m.clock||'Live',15,accent,'bold')],3):old?text('Last update '+time(m.seen),11.5,accent,'bold'):began?text('Tap the arrow for the score',11.5,accent,'bold'):pre&&m.at-now<24*H?ui.live(m.at,'timer',16,{weight:'bold',width:84,align:'center',color:accent}):pre?stat(m,13):text('Full time',14,accent,'bold');
 const mid=col([comp(m,11),pre?text(began?'Started':time(m.at),began?26:29,ink,'bold',{monospacedDigit:true}):row([text(m.us,42,ink,'heavy',{monospacedDigit:true}),text('–',24,sub),text(m.them,42,ink,'heavy',{monospacedDigit:true})],9),under],1,{width:132});
 const again=ui.tap('refresh',ui.sym('arrow.clockwise',13,{color:old||began?accent:sub,weight:'bold',width:36,height:36,anchor:'center'}));
 return {...bg,content:ui.z([col([row([side(RM,CONFIG.name),mid,side(m.logo,m.name)],2),gap(),m.stats&&!pre?numbers(m.stats,w-36,ink,sub,accent):row([sym('sportscourt',12),text(venue(m)+'  ·  '+day(m.at),12,sub)],5)],0,{width:w-32,height:h-24}),ui.h([again],{x:w/2-21,y:-h/2+21,width:36,height:36,anchor:'center'})],{width:'fill',height:'fill',...center})};
 }
 const hero=(sz,wide)=>col([row([comp(m,wide?12:11),s?warn:null],4,{height:25}),gap(),row([img(RM,sz),m.state==='pre'?text('VS',11,sub,'bold',{design:'rounded'}):main(m,21),img(m.logo,sz-3)],m.state==='pre'?(wide?12:9):4),gap(),text(day(m.at),12,sub),m.state==='pre'?main(m,wide?28:26):stat(m,16),m.state==='pre'?stat(m,12):text('vs '+m.name,12,sub,'medium',{maxWidth:145})],0,{width:wide?w*.47:w-16,height:h-(wide?22:20)});
 if(s){const soon=m.valid&&m.at>now&&m.at-now<24*H,pre=m.state==='pre';
 return overlay(col([row([cup(m,20),text(m.league,11,ink,'semibold',{maxWidth:stale?54:75}),warn],5,{height:25,padding:{trailing:16}}),gap(),row([img(RM,52),pre?null:main(m,22),img(m.logo,50)],pre?16:5),gap(),pre?main(m,27):null,pre&&!soon?text(day(m.at),12.5,sub):stat(m,pre?13:15)],1,{width:w-16,height:h-20}))}
 if(!l&&!xl){const line=g=>row([img(g.logo,33),ui.v([row([text(g.name,14,ink,'bold',{maxWidth:89,lines:2,align:'leading'}),cup(g,16)],5),text(day(g.at,false)+(g.valid?'  ·  '+time(g.at):'  ·  TBD'),11.5,sub,'medium',{maxWidth:105})],{align:'leading',spacing:3})],8,{width:'fill',anchor:'leading'});
 const others=list.slice(1);return overlay(row([hero(m.state==='pre'?56:49,true),sep(true),ui.v([row([text('Next matches',12,sub),warn],6,{height:24}),gap(),others[0]?line(others[0]):text('No other matches scheduled',12,sub,'medium',{lines:2}),gap(),others[1]?sep():null,others[1]?gap():null,others[1]?line(others[1]):null],{width:w*.505-42,height:h-35,align:'leading'})],14))}
 const team=(src,name,size)=>col([img(src,size),text(name,15,ink,'bold',{lines:2})],6,{width:98});
 const lower=g=>row([img(g.logo,44),ui.v([text(g.name,16,ink,'bold',{maxWidth:155,lines:2}),row([cup(g,17),text(g.league,12,sub),text('·',11,sub),text(venue(g),11,sub)],4)],{align:'leading',spacing:5}),gap(),col([text(day(g.at),12,sub),g.valid?text(time(g.at),18,ink,'bold'):null,stat(g,11,true)],1,{width:105})],10,{width:'fill'});
 if(xl){
 const side=(src,name)=>col([img(src,92),text(name,16,ink,'bold',{lines:2})],8,{width:98}),last=D?.last&&D.last!==m?D.last:null,rows=list.slice(1,last?5:6);
 const next=g=>row([img(g.logo,34),ui.v([text(g.name,15,ink,'bold',{align:'leading',maxWidth:150}),row([cup(g,14),text(g.league+'  ·  '+venue(g),11,sub)],4)],{align:'leading',spacing:2}),gap(),ui.v([text(day(g.at,false),12,sub),g.valid?text(time(g.at),15,ink,'bold'):text('TBD',12,sub)],{align:'trailing',spacing:1})],10,{width:'fill',height:44});
 return overlay(col([row([comp(m,15),warn],8,{height:30}),gap(),row([side(RM,CONFIG.name),col([text(day(m.at),13,sub),main(m,33),stat(m,13)],6,{width:132}),side(m.logo,m.name)],4),{type:'spacer',min:4},row([sym('sportscourt',13),text(venue(m),12,sub)]),gap(),row([text('Upcoming matches',14,ink,'bold'),gap()],0,{width:'fill',height:24}),sep(),...(rows.length?rows.flatMap((g,i)=>i?[sep(),next(g)]:[next(g)]):[text('No other matches scheduled',14,sub,'medium',{padding:{v:14}})]),last?sep():null,gap(),last?row([text('Last result',12,sub),gap(),img(RM,28),row([text(last.us,19,ink,'bold'),text('–',14,sub),text(last.them,19,ink,'bold')],5),img(last.logo,28),gap(),text(last.name,13,ink)],7,{width:'fill',height:36}):null],0,{width:w-40,height:h-38}))}
 return overlay(col([row([comp(m,14),stale?row([warn,text('Saved data',11,sub)]):null],10,{height:29}),gap(),row([team(RM,CONFIG.name,76),col([text(day(m.at),13,sub),main(m,33),stat(m,13)],4,{width:132}),team(m.logo,m.name,72)],3),gap(),row([sym('sportscourt',13),text(venue(m),12,sub)]),gap(),sep(),gap(),list[1]?lower(list[1]):text('No other matches scheduled',14,sub),gap(),list[2]?sep():null,list[2]?gap():null,list[2]?lower(list[2]):null],0,{width:w-36,height:h-36}));
}