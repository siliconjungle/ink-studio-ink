import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as rewrite} from '../build/portfield/rewrite.mjs';
import {functions as sample} from '../build/portfield/sample.mjs';
import {installGrammar} from '../web/portfield-grammar.mjs';
const {near,report}=suite('portfield-grammar');
const api={},ref=original.KIT.procedural.grammar;
installGrammar({ink:k=>({portfield_rewrite:rewrite,portfield_sample:sample})[k],
  load:path=>path.split('.').reduce((v,k)=>v[k],original),provide:(k,f)=>api[k.split('.').at(-1)]=f});
const layout={parts:[{key:'a'},{key:'b'}],sockets:[{key:'c'}]};
for(const options of [{},{partType:'block',socketType:'hole'}]){
  const rows=api.children(layout,options);
  near(ref.children(layout,options),rows);
  assert.equal(rows[2].parameters,layout.sockets[0]);
}
const input=['ab...','...ba','a..b.'];
const rules=[{id:'move',find:['a*'],replace:['.a']},{id:'drop',weight:2.5,find:['b','.'],replace:['.','b']},
  {id:'paint',find:['.'],replace:['b']}];
for(const seed of [0,-5,187])for(const wrap of [false,true])for(const maxChecks of [1,52,103,401,5000]){
  const opts={seed,wrap,maxChecks,steps:17,pinned:[[1,0],[2,1]]};
  near(ref.rewriteGrid(input,rules,opts),api.rewriteGrid(input,rules,opts));
}
for(const opts of [{steps:-1},{pinned:[[10,1]]}])
  assert.throws(()=>ref.rewriteGrid(input,rules,opts),e=>{assert.throws(()=>api.rewriteGrid(input,rules,opts),{message:e.message});return true;});
report();
