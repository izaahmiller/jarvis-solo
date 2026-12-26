// writes the made-up saved history every test runs on: node fixture.js <out file>. No real client is in it.
const fs=require('fs'),path=require('path'),H=path.join(__dirname,'../..'),rd=f=>JSON.parse(fs.readFileSync(path.join(H,f)));
const own=rd('prompts/ownwords.json'),ex=rd('prompts/exam.json');const o={...rd('train/bench.json'),...rd('solo/tests/fixture.json'),directive:fs.readFileSync(path.join(H,'prompts/no-ceiling-directive.md'),'utf8'),school:{v:ex.v||1,exam:ex.items,words:own.words||own.items||own}};
fs.writeFileSync(process.argv[2],JSON.stringify(o));
