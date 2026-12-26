// stands in for the ollama program where only installing and removing a brain is tested
const fs=require('fs'),path=require('path'),M=process.env.MODELS||path.join(__dirname,'models.txt'),a=process.argv.slice(2);const rd=()=>fs.existsSync(M)?fs.readFileSync(M,'utf8').split('\n').filter(Boolean):[];
if(a[0]==='create'){const t=fs.readFileSync(a[a.indexOf('-f')+1],'utf8');if(!/^FROM .*model\.gguf/m.test(t)||!/^TEMPLATE/m.test(t)){console.log('Error: bad Modelfile');process.exit(1)}fs.writeFileSync(M,[...rd(),a[1]].join('\n')+'\n')}
else if(a[0]==='rm')fs.writeFileSync(M,rd().filter(x=>x!==a[1]).join('\n')+'\n');else if(a[0]==='show')console.log('# comment\nFROM /x/blob\nTEMPLATE hi\nPARAMETER stop x');else if(a[0]==='list')console.log('NAME\n'+rd().join('\n'));
