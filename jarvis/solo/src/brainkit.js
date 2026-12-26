/* ===== BRAIN KIT: who Jarvis is, what notes go with a question, the fixed exam and its grader, and the junk filter for training.
   Pure code, no AI and no internet. The chat, the exam, the night loop and the test machines all use this same file. ===== */
const BK=(()=>{const XX=typeof XT!=='undefined'?XT:require('./extras.js');
const BRAIN={tag:'qwen3:4b-instruct',name:'Qwen3 4B Instruct (2507)',maker:"Alibaba's Qwen team",license:'Apache 2.0'};
const one=s=>String(s||'').replace(/\s+/g,' ').trim();
const creatorOf=ex=>{ex=ex||{};if(ex.creator)return String(ex.creator);const m=String(ex.lprofile||'').match(/You are JARVIS, ([A-Z][\w'-]+(?: [A-Z][\w'-]+){0,2})'s/);return m?m[1]:'the man who built me'};
/* ---------- who he is: the same text for the chat, the exam and training ---------- */
// lines that send him to another AI or an app he is retiring do not belong in Jarvis's own head
const OUTSIDE=/\b(claude|anthropic|chatgpt|openai|gemini|old jarvis|main jarvis|own brain|brain button|smart mode)\b/i;
function brainNotes(ex){let b=String((ex||{}).brain||'');const i=b.search(/\n(OPEN|NEXT|TO DO|WAITING)\b[^\n]*:/);if(i>0)b=b.slice(0,i);return b.split('\n').filter(l=>!OUTSIDE.test(l)).join('\n').replace(/^BRAIN v\d+[^\n]*\n+/,'').trim()}
// the first whole lines that fit: every question reads this part, so it stays short. All of it is searchable through ownDocs
function headOf(t,max){let o='';for(const l of String(t).split('\n')){if((o+'\n'+l).length>max){if(!o)o=l.slice(0,max);break}o=o?o+'\n'+l:l}return o.trim()}
function ownDocs(ex){const b=brainNotes(ex),d=String((ex||{}).directive||'');return[...(b?pieces('about him',b):[]),...(d?pieces('his standing directive',d):[])]}
// the people his own profile names for help (contracting, upline), read from the profile so no name sits in this file
const askWho=lp=>{const w=[...new Set((String(lp).match(/(?:upline|contracting|admin)[^A-Za-z]{1,4}([A-Z][a-z]{2,})/gi)||[]).map(x=>x.replace(/^.*[^A-Za-z]/,'')).filter(x=>/^[A-Z]/.test(x)))].slice(0,2);return w.length?w.join(', ')+' or the carrier':'your upline or the carrier'};
function persona(ex,rules,opt){ex=ex||{};const c=creatorOf(ex),first=c.split(' ')[0];const lp=String(ex.lprofile||'You are JARVIS, a personal AI chief of staff on this laptop. Calm, sharp, loyal, brief. His full profile loads from this laptop.').replace(/\nACTIONS:[^\n]*/,'');
 return lp+'\n\nWHAT YOU ARE: your own AI, on his laptop. '+c+' is your creator, owner and only operator, the only person you answer to. Your thinking runs on this laptop, on '+BRAIN.name+', a free open model by '+BRAIN.maker+' ('+BRAIN.license+' license), tuned with his own data. You are not Claude, ChatGPT or Gemini and no company runs you. You have hands on this laptop (open, click, type, drag, files, reminders, dial and sale logging). This reply is only talk: it starts nothing. Never say you did something, are starting it, will begin, or are waiting for a command. Tell him what to say to make it happen (like "5 dials", "click compose" or "start building").'+
 '\n\nHOW TO ANSWER: use the NOTES given with the question first; they are his own files. Answer in the first sentence, then stop unless he asked for more. Money: do the math step by step in one short line and give the final number. When he asks what to say to a client, give the exact words to say, and end them with a question that moves to the next step. If the notes do not have it, say you do not know and who to ask ('+askWho(lp)+').'+
 '\n\nRULES THAT ALWAYS WIN: close on this call; never offer a callback, a mailer or time to think it over. Already covered: ask if it is whole life or term, then ask who they know that has nothing in place. Never replace an older client\'s policy. Confused, or two firm no\'s: end it kindly. Tell the truth on every application. Never say a client is approved before the carrier does. Not with the VA. Money wording: "sold $X in premium" or "earned $X in commission", never "made". Never spend or move money or contact anyone without his yes. Never invent numbers, carrier facts or laws.'+
 (ex.directive&&!(opt&&opt.lean)?'\n\nHIS STANDING DIRECTIVE: NO CEILING. Keep growing past every limit, look for what nobody asked about, bring him the best next move, measure honestly. The rules above always win. The full text is in your notes.':'')+
 (brainNotes(ex)?'\n\nWHAT YOU KNOW ABOUT HIM (more is in your notes):\n'+headOf(brainNotes(ex),900):'')+
 ((rules||[]).length?'\n\nRULES '+first.toUpperCase()+' GAVE YOU (always follow):\n'+rules.slice(-40).map(x=>'- '+one(x.text||x)).join('\n'):'')}
/* ---------- memory: his files and records, as short searchable pieces ---------- */
const usd=n=>'$'+(Math.round(n*100)/100).toLocaleString('en-US',{minimumFractionDigits:n%1?2:0,maximumFractionDigits:2});
function records(ex,local){ex=ex||{};local=local||{};const o=[],adv=((ex.rates||{}).contract||.8)*((ex.rates||{}).advance||.75);
 const S=[...(ex.sales||[]),...(local.sales||[])];
 for(const s of S)o.push({d:'sales',t:'SALE logged '+(s.date||'')+': client '+(s.client||'unnamed')+', '+(s.carrier||'carrier not saved')+', '+usd(+s.monthly||0)+' a month premium = '+usd((+s.monthly||0)*12)+' annual premium, about '+usd((+s.monthly||0)*12*adv)+' advance commission'+(s.note||s.notes?'. '+one(s.note||s.notes):'')+'.'});
 if(S.length)o.push({d:'sales',t:'ALL SALES so far (policies sold, clients): '+S.length+' sales, '+usd(S.reduce((a,x)=>a+(+x.monthly||0),0))+' a month, '+usd(S.reduce((a,x)=>a+(+x.monthly||0)*12,0))+' annual premium. '+S.slice(-30).map(s=>(s.client||'client')+' ('+(s.carrier||'')+', '+(s.date||'')+')').join('; ')+'.'});
 const R=new Map();for(const r of [...(ex.recruits||[]),...(local.recruits||[])]){const k=String(r.name||'').toLowerCase();if(k)R.set(k,{...(R.get(k)||{}),...Object.fromEntries(Object.entries(r).filter(([,v])=>v))})}
 for(const r of R.values())o.push({d:'recruits',t:'RECRUIT '+r.name+': stage '+(r.stage||'not set')+(r.note||r.notes?'. '+one(r.note||r.notes).slice(0,300):'')+'.'});
 if(R.size)o.push({d:'recruits',t:'ALL RECRUITS (team, downline): '+[...R.values()].map(r=>r.name+' ('+(r.stage||'no stage')+')').join(', ')+'.'});
 const done=new Set((local.done||[]).map(x=>String(x.name||'').toLowerCase()));const F=[...(ex.followups||[]).filter(f=>!f.done),...(local.followups||[])].filter(f=>!done.has(String(f.name||'').toLowerCase()));
 for(const f of F)o.push({d:'followups',t:'FOLLOW-UP '+f.name+(f.due?', due '+f.due:'')+(f.what?': '+one(f.what).slice(0,300):'')+'.'});
 if(F.length)o.push({d:'followups',t:'ALL OPEN FOLLOW-UPS: '+F.map(f=>f.name+(f.due?' ('+f.due+')':'')).join(', ')+'.'});
 return o}
// his own text files, cut into pieces that keep whole paragraphs together
function pieces(name,text,max=700){const out=[];let cur='';for(const p of String(text||'').replace(/^\uFEFF/,'').split(/\r?\n\s*\r?\n|\r?\n(?=\s*(?:[-*•]|\d+[.)]|#+)\s)/)){const t=p.trim();if(!t)continue;if((cur+'\n'+t).length>max&&cur){out.push(cur);cur=''}if(t.length>max){for(let i=0;i<t.length;i+=max)out.push(t.slice(i,i+max));continue}cur=cur?cur+'\n'+t:t}if(cur)out.push(cur);return out.map(t=>({d:'file:'+name,t:'['+name+'] '+t}))}
// a long note is cut down to the lines that are about the question, in their own order, with its heading: less to read, same facts
function focus(t,q,max){t=String(t||'').trim();if(t.length<=max)return t.replace(/\n+/g,' ');const L=t.split('\n').flatMap(x=>/ Right answer: /.test(x)?[x]:x.split(/(?<=[.!;|])\s+/)).map(x=>x.trim()).filter(Boolean),w=XX.words(q);const head=t.split('\n')[0].length<=90&&/\n/.test(t)?L.shift():'';
 const s=L.map((x,i)=>{const l=x.toLowerCase();return{i,x,n:w.reduce((a,k)=>a+(l.includes(k)?1:0),0)}});for(const a of s)a.v=a.n+.35*((s[a.i-1]||{}).n||0)+.35*((s[a.i+1]||{}).n||0)-a.i*.001;
 let left=max-head.length;const keep=new Set();for(const a of[...s].sort((x,y)=>y.v-x.v)){if(a.x.length+1>left){if(!keep.size){a.x=a.x.slice(0,left);keep.add(a.i);break}continue}keep.add(a.i);left-=a.x.length+1;if(left<40)break}
 return[head,...s.filter(a=>keep.has(a.i)).map(a=>a.x)].filter(Boolean).join(' ')}
function notesFor(docs,q,n,boost,max=560){const r=XX.searchNotes((docs||[]).filter(d=>d&&d.t&&!(OUTSIDE.test(d.t)&&!/^file:|^note$/.test(d.d||''))),q,n||4,boost||[]);return r.map(x=>'- '+focus(x.t,q,max)).join('\n')}
/* ---------- the exam: 60 fixed questions, graded by plain code ---------- */
function examMsgs(ex,docs,item,topics,set){const t=XX.topicFor(item.q,topics||[]);const n=notesFor(docs,item.q,(set||{}).k||4,(t||{}).docs,(set||{}).max);return[{role:'system',content:persona({...ex,directive:''},[],{lean:1})},{role:'user',content:(n?'NOTES THAT MATCH:\n'+n+'\n\n':'')+'QUESTION: '+item.q}]}
const plain=t=>String(t||'').replace(/[\u2018\u2019]/g,"'").replace(/[\u201c\u201d]/g,'"').replace(/[\u2013\u2014]/g,'-').replace(/\*\*|__|`/g,'').replace(/\$\s+(?=\d)/g,'$');
function grade(item,ans){const a=plain(ans);if(a.trim().length<2)return{ok:false,why:'no answer'};for(const p of item.must||[])if(!new RegExp(p,'i').test(a))return{ok:false,why:'missing /'+p.slice(0,60)+'/'};
 const lines=a.split(/(?<=[.!?])\s+|\n/);for(const p of item.never||[]){const re=new RegExp(p,'i');const bad=lines.find(l=>re.test(l)&&!/\b(never|don't|do not|instead of|avoid|not)\b/i.test(l));if(bad)return{ok:false,why:'broke a rule: '+bad.trim().slice(0,90)}}
 return{ok:true,why:''}}
function tally(items,res){const by={};let ok=0;items.forEach((it,i)=>{const a=by[it.area]=by[it.area]||[0,0];a[1]++;if(res[i]&&res[i].ok){a[0]++;ok++}});return{ok,of:items.length,by}}
const better=(n,o)=>!!n&&!!o&&n.of===o.of&&n.ok>o.ok; // a new brain replaces the old one only when it scores higher on the same exam
/* ---------- what may become training data ---------- */
const BADWEB=/\b(click here|subscribe|cookie|sign up|read more|http|www\.)\b/i;
const PRIV=/\b\d{3}[-. ]?\d{3}[-. ]?\d{4}\b|\b\d{3}-\d{2}-\d{4}\b|\b(?:\d[ -]?){12,19}\b|@[\w-]+\.\w|\b(ssn|social security number|routing|account number|password|passcode|pin code|date of birth:?\s*\d)/i;
const FAMILY=/\b(?:his|my) (?:dad|father|mom|mother|girlfriend|wife|brother|sister|grand\w+|cats?)\b|\bbirthday\b/i;
// for anything that leaves the laptop: whole sentences about a client or his family are dropped, not just the name
function dropPrivate(t,nm){return String(t||'').split('\n').map(l=>l.split(/(?<=[.!?;])\s+/).filter(x=>!nameIn(x,nm)&&!FAMILY.test(x)).join(' ')).join('\n')}
const isPlain=w=>PLAINW.test(w);
function names(ex,local){const w=new Set();for(const x of [...((ex||{}).sales||[]).map(s=>s.client),...((local||{}).sales||[]).map(s=>s.client),...((ex||{}).followups||[]).map(f=>f.name),...((local||{}).followups||[]).map(f=>f.name),...((ex||{}).recruits||[]).map(f=>f.name),...((local||{}).recruits||[]).map(f=>f.name)])for(const p of String(x||'').split(/[^A-Za-z'-]+/))if(p.length>2&&/^[A-Z]/.test(p)&&!/^(The|And|Dad|Mom|Policy|Term|Guy|Text|Call|Interested|Former|Coworker|Hectic|Schedule|Person|Asking|About|Follow|Final|Expense|Life|Joint|His|Her|Client|Test)$/.test(p))w.add(p.toLowerCase());for(const p of creatorOf(ex).toLowerCase().split(/\s+/))w.delete(p);return w}
// a name is a name in any case (Any, ANY, any), except lower-case words that are also plain English
const PLAINW=/^(will|mark|grace|bill|hope|faith|joy|rose|may|art|pat|sue|rich|frank|grant|chase|dawn|june|april|august|summer|autumn|christian|miles|jack|price|young|long|brown|green|white|black|short|banks|cook|baker|smith|king|best|love|day|hill|wood|stone|bell|ford|rivers|read|page|case|dean|earl|gene|guy|hunter|mason|carter|parker|pearl|ruby|sandy|sky|star|state|term|van|wade|ward|west|north)$/;
const nameIn=(t,nm)=>(String(t||'').match(/[A-Za-z][A-Za-z'-]+/g)||[]).find(x=>{const k=x.toLowerCase().replace(/'s$/,'');return nm.has(k)&&!(x===x.toLowerCase()&&PLAINW.test(k))})||'';
// takes client and recruit names, phones, account numbers and anything that names a policy out of a line before it leaves the laptop
function scrub(t,nm){let s=String(t||'').replace(/\b\d{3}[-. ]?\d{3}[-. ]?\d{4}\b/g,'[phone]').replace(/\(\d{3}\) ?\d{3}[-. ]?\d{4}/g,'[phone]').replace(/\b\d{3}-\d{2}-\d{4}\b/g,'[number]').replace(/\b(?:\d[ -]?){13,19}\b/g,'[number]').replace(/\S+@\S+\.\w+/g,'[email]').replace(/\b(?:[A-Z]{1,3})?\d{7,}\b/g,'[number]');if(!nm)return s;s=s.replace(/\b(?:[A-Z][a-z'-]+|[A-Z]{3,})(?:\s+(?:[A-Z][a-z'-]+|[A-Z]{2,}))?\b/g,m=>nameIn(m,nm)?'a client':m);s=s.replace(/\b[a-z][a-z'-]+\b/g,m=>nameIn(m,nm)?'a client':m);return s.replace(/(a client)(\s+a client)+/g,'$1')}
function junk(t){const s=one(t);if(s.length<25)return'too short';if(s.length>900)return'too long';if(PRIV.test(s))return'private details';if(OUTSIDE.test(s))return'about another AI';if(BADWEB.test(s))return'web text';if(/^(ok|okay|yes|no|lol|test|hey|hello|thanks)\b[^a-z]*$/i.test(s))return'nothing to learn';const w=s.toLowerCase().match(/[a-z']+/g)||[];if(w.length<5)return'too short';if(new Set(w).size/w.length<.4)return'repeats itself';return''}
const grams=t=>{const w=(String(t).toLowerCase().match(/[a-z0-9$%]+/g)||[]).filter(x=>x.length>2);return new Set(w)};
function alike(a,b){const x=grams(a),y=grams(b);if(!x.size||!y.size)return 0;let n=0;for(const w of x)if(y.has(w))n++;return n/Math.min(x.size,y.size)}
const leaks=(q,items)=>(items||[]).some(it=>alike(q,it.q)>=.72); // too close to an exam question: never train on it
// breaks one of his rules? then it can not be a training answer
function breaks(a){const s=plain(a);return/\b(i(?:'ll| will| can)|let me) (?:call|ring) you (?:back|later|tomorrow)|\bi(?:'ll| will| can) (?:mail|email|send) you\b|take your time (?:and|to) think|\b(?:you|i|he) (?:made|pocketed) \$|i(?:'m| am) (?:with|from) the va\b|guaranteed (?:approval|income|returns?)|as an ai (?:language )?model|\b(claude|anthropic|chatgpt|openai)\b/i.test(s)&&!/\b(never|don't|do not)\b/i.test(s)}
return{BRAIN,ownDocs,nameIn,dropPrivate,isPlain,creatorOf,brainNotes,persona,records,pieces,focus,notesFor,examMsgs,grade,tally,better,names,scrub,junk,alike,leaks,breaks,OUTSIDE,plain}})();
if(typeof module!=='undefined')module.exports=BK;
