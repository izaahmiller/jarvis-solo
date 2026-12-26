// runs the page's REAL install code on Windows, with small stand-ins for the desktop app's file and command functions
const fs=require('fs'),cp=require('child_process'),path=require('path'),os=require('os');
const src=fs.readFileSync(path.join(__dirname,'../../../jarvis.html'),'utf8');const L=src.split('\n');
const a=L.findIndex(x=>x.startsWith('const SOLOV=')),b=L.findIndex(x=>x.startsWith('async function openSolo('));
const pick=re=>{const l=L.find(x=>re.test(x));if(!l)throw new Error('missing '+re);return l};
const home=os.homedir(),fix=p=>p.replace(/^~/,home).replace(/\//g,'\\');
const env=`const log=[];const store={};const ls={get:(k,d)=>k in store?store[k]:d,set:(k,v)=>{store[k]=v}};const deskOK=true,plat='win32',home=${JSON.stringify(home)};
const desk={fs:{mkdir:async(p,o)=>fs.mkdirSync(fix(p),o),writeFile:async(p,t)=>fs.writeFileSync(fix(p),t),readFile:async p=>fs.readFileSync(fix(p),'utf8')},childProcess:{exec:(c,o)=>new Promise(r=>cp.exec(c,{timeout:o?.timeout,maxBuffer:1e8},(e,so,se)=>r({code:e?(e.code||1):0,stdout:so,stderr:se})))}};
const db={doc:n=>({set:async v=>log.push(n+' '+JSON.stringify(v))})};const pushStatus=t=>log.push('STATUS '+t),errLog=(...x)=>log.push('ERR '+x.map(String).join(' ')),soloSync=async()=>log.push('sync');`;
const one=n=>{const m=src.match(new RegExp('\\b'+n+"='([^']*)'"));if(!m)throw new Error('missing '+n);return 'const '+n+'='+JSON.stringify(m[1])+';'};
const code=env+one('JDIR')+one('LHANDS')+one('LMINDPS')+one('LSTOREPS')+one('LTRAINNB')+L.slice(L.findIndex(x=>x.startsWith("let psHome=")),L.findIndex(x=>x.startsWith('async function launch('))).join('\n')+'\n'+pick(/^async function homeDir\(/)+'\n'+L.slice(a,b).join('\n')+`\n;(async()=>{const t0=Date.now();const r=await installSolo(false);console.log('INSTALL SAID: '+r);console.log('took '+Math.round((Date.now()-t0)/1000)+' s');log.forEach(x=>console.log('  '+x.slice(0,1500)));process.exit(/installed and running/.test(r)?0:1)})().catch(e=>{console.log('INSTALL CRASHED',e);process.exit(1)})`;
new Function('fs','cp','fix','require','process',code)(fs,cp,fix,require,process);
