import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as rules} from '../build/portfield/rules.mjs';
import {functions as sample} from '../build/portfield/sample.mjs';
import {installRules} from '../web/portfield-rules.mjs';
const ref=original.KIT.procedural.grammar.rewriteGraph;
const {near,report}=suite('portfield-rules');
let rewrite;
installRules({load:path=>path.split('.').reduce((v,k)=>v[k],original),ink:k=>k==='portfield_rules'?rules:sample,provide:(k,f)=>{rewrite=f;}});
const graph={nodes:['a','b','c'].map(id=>({id,type:'T',data:{id}})),
  edges:['x','y'].map(type=>({from:'a',to:'b',type}))};
const grow={id:'grow🌱',find:{nodes:[{key:'a',type:'T'}],edges:[]},
  replace:{nodes:[{key:'a'},{key:'z',type:'T',data:{leaf:true}}],edges:[{from:'a',to:'z',type:'x'}]}};
const reduce={id:'reduce',weight:2,find:{nodes:[{key:'a'},{key:'b'}],edges:[{from:'a',to:'b'}]},
  replace:{nodes:[{key:'b',type:'Q'}],edges:[]}};
const flip={id:'flip',find:{...reduce.find,edges:[graph.edges[1]]},replace:{nodes:reduce.find.nodes,
  edges:[graph.edges[0],{...graph.edges[0],data:[0]}]}};
for(const spec of [[grow],[reduce],[flip],[reduce,grow,flip]]){
  for(const seed of [0,7,-1,9001])for(const maxChecks of [1,4,6,10,20,52,5000]){
    const opts={seed,maxChecks,steps:7};
    const out=rewrite(graph,spec,opts);
    near(ref(graph,spec,opts),out);
    assert.ok(original.KIT.procedural.data.isImmutable(out.nodes[0]));
  }
}
const id=ref(graph,[grow],{steps:1}).nodes.at(-1).id;
const collision={...graph,nodes:[...graph.nodes,{id,type:'reserved'}]};
near(ref(collision,[grow],{steps:3}),rewrite(collision,[grow],{steps:3}));
for(const opts of [{maxNodes:3},{maxEdges:2},{steps:-1},{seed:.1}]){
  assert.throws(()=>ref(graph,[grow],opts),e=>{assert.throws(()=>rewrite(graph,[grow],opts),{message:e.message});return true;});
}
report();
