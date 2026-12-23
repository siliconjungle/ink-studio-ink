import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {inventory} from '../web/bridge.mjs';
import {createStudio} from '../build/studio.mjs';
const require=createRequire(import.meta.url);
const reference=require(process.env.INK_STUDIO_JS?resolve(process.env.INK_STUDIO_JS):'ink-studio');
const {coverage}=createStudio(reference);
const rows=inventory(reference).map(path=>{
  const entry=coverage[path];
  return {path,implementation:entry?entry.partial?'partial':'ink':'javascript',subsystem:entry?.part,aliasOf:entry?.aliasOf};
});
const count=kind=>rows.filter(row=>row.implementation===kind).length;
if(process.argv.includes('--json'))console.log(JSON.stringify(rows,null,2));
else console.log('Studio callable paths •',rows.length,'total •',count('ink'),'Ink •',count('partial'),'partial •',count('javascript'),'JavaScript •',rows.filter(row=>row.aliasOf).length,'shared method aliases');
if(process.argv.includes('--strict')&&count('ink')!==rows.length)process.exitCode=1;
