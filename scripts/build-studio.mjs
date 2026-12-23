import {execFileSync} from 'node:child_process';
import {mkdirSync,readFileSync,readdirSync,writeFileSync,renameSync,existsSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
process.chdir(fileURLToPath(new URL('..',import.meta.url)));
// Separate optional installers let independent ports participate in both
// target builds. A helper (with a hyphen) is loaded only by its installer.
const ports=readdirSync('web').filter(name=>/^port[a-z0-9]+[.]mjs$/.test(name)).sort().map(name=>name.slice(0,-4));
const parts=['geometry','physics','animation','splats','lighting','studio',...ports];
const sources=readdirSync('src').sort();
const files=[],modules=[],installers=[],browser=[];
files.push("import {createRequire} from 'node:module';",
  "import {lazyModule} from '../web/lazy.mjs';",
  "const require=createRequire(import.meta.url);");
mkdirSync('build',{recursive:true});
for(const part of parts){
  if(!existsSync('web/'+part+'.mjs'))continue;
  installers.push(part);
  files.push("import {install as "+part+"} from '../web/"+part+".mjs';");
  browser.push(files.at(-1));
  for(const file of sources.filter(name=>name.startsWith(part+'_')&&name.endsWith('.ink'))){
    const id=file.slice(0,-4);
    if(!/^[a-z][a-z_0-9]*$/.test(id))throw Error('Unexpected kernel name '+id);
    const dest=part+'/'+id.slice(part.length+1)+'.mjs';
    mkdirSync('build/'+part,{recursive:true});
    if(!process.argv.includes('--link')){
      execFileSync(process.env.INK||'ink',['build','src/'+file,'--target','javascript','-o','build/'+dest],{stdio:'inherit'});
    }
    if(!existsSync('build/'+dest))throw Error('Missing build/'+dest);
    modules.push(id);
    const plan=JSON.parse(readFileSync('build/'+dest+'.plan.json','utf8'));
    const exported=Object.keys(plan.backend.wire.functions).filter(k=>!k.startsWith('ink_m'));
    files.push("const "+id+"=lazyModule(()=>require('./"+dest+"'),"+JSON.stringify(exported)+");");
    browser.push("import * as "+id+" from './"+dest+"';");
  }
}
for(const [name,lines] of [['studio',files],['studio-web',browser]]){
  lines.push("import {connect} from '../web/bridge.mjs';",
    'const compiled={'+modules.join(',')+'};',
    'const kernels=Object.fromEntries(Object.entries(compiled).map(([k,v])=>[k,v.functions]));',
    'export function createStudio(reference){return connect(reference,kernels,{'+installers.join(',')+'},compiled);}');
  writeFileSync('build/'+name+'.tmp',lines.join('\n')+'\n');
  renameSync('build/'+name+'.tmp','build/'+name+'.mjs');
}
console.log('Linked',modules.length,'Ink modules for',installers.join(', '));
