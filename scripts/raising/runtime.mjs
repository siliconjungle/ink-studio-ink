// Keep relative imports for standalone Ink builds and unbundled browsers.
// The versioned compiler owns the implementation. No application rules here.
import {readFileSync,writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {fileURLToPath,pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
const compiler=createRequire(import.meta.resolve('@ink/web-compiler'));
const runtime=new URL('runtime/',pathToFileURL(compiler.resolve('@ink/web-runtime')));
const check=process.argv.includes('--check');
function sync(name,source){
  const file=new URL('../../'+name,import.meta.url);
  if(check)assert.equal(readFileSync(file,'utf8'),source,'Stale '+name+'. Run npm run sync:runtime');
  else writeFileSync(file,source);
}
for(const name of ['number','vectors','trig','math']){
  const file=name==='number'?'number.ink':'js-'+name+'.ink';
  const source=readFileSync(new URL(file,runtime),'utf8')
    .replace(/^module Ink\.Web\.(?:Js)?/, 'module Studio.Js')
    .replace('import "number.ink"','import "js_number.ink"')
    .replace('import "js-trig.ink"','import "js_trig.ink"');
  sync('src/js_'+name+'.ink',source);
}
for(const name of ['record-shapes','numeric-values']){
  const source=readFileSync(fileURLToPath(import.meta.resolve('@ink/web-compiler/typed/'+name)),'utf8');
  sync('web/'+name+'.mjs',source);
}
