import {execFileSync} from 'node:child_process';
import {mkdirSync,readdirSync,writeFileSync,renameSync,existsSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
process.chdir(fileURLToPath(new URL('..',import.meta.url)));
const parts=['geometry','physics','animation','splats','lighting','studio'];
const sources=readdirSync('src').sort();
const files=[],modules=[],installers=[];
mkdirSync('build',{recursive:true});
for(const part of parts){
  if(!existsSync('web/'+part+'.mjs'))continue;
  installers.push(part);
  files.push("import {install as "+part+"} from '../web/"+part+".mjs';");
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
    files.push("import {functions as "+id+"} from './"+dest+"';");
  }
}
files.push("import {connect} from '../web/bridge.mjs';",
  'export function createStudio(reference){return connect(reference,{'+modules.join(',')+'},{'+installers.join(',')+'});}');
writeFileSync('build/studio.tmp',files.join('\n')+'\n');
renameSync('build/studio.tmp','build/studio.mjs');
console.log('Linked',modules.length,'Ink modules for',installers.join(', '));
