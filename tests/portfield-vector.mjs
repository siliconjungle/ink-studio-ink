import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portfield/vector.mjs';
import {functions as D} from '../build/portfield/document.mjs';
import {functions as A} from '../build/portfield/affine.mjs';
import {functions as C} from '../build/portfield/contour.mjs';
import {functions as F} from '../build/portfield/fill.mjs';
import {functions as E} from '../build/portfield/edit.mjs';
import {installVector} from '../web/portfield-vector.mjs';
const {near,report}=suite('portfield-vector');
const ref=original.KIT.procedural.vectorResources,api={},ops={};
installVector({ink:key=>key==='portfield_edit'?E:key==='portfield_fill'?F:key==='portfield_contour'?C:key==='portfield_vector'?I:key==='portfield_document'?D:A,load:path=>path.split('.').reduce((o,k)=>o[k],original),
  provide:(path,fn,{partial})=>{
    assert.equal(partial,path.endsWith('.importSVG')||path.endsWith('vector%2Eimport.run'));
    if(path.endsWith('.run'))ops[decodeURIComponent(path.split('.').at(-2))]=fn;
    else api[path.split('.').at(-1)]=fn;
  }});
const svg='<svg viewBox="0 0 10 12"><g transform="translate(1 1) rotate(20 4 4) scale(.9) skewY(4)">'+
  '<path id="road" d="m1 1 c1 3 2 4 4 3 s2 0 2 1 Q3 6 5 8 T1 9 Z"/>'+
  '<rect id="box" x="2" y="1" width="6" height="8" rx="1.5"/><circle id="dot" r="2" cx="4" cy="4"/>'+
  '<path id="arc" d="M1 3A2 4 10 0 1 5 7L1 5Z"/></g></svg>';
function op(key,p){const name='vector.'+key;near(ref.operations[name].run(p),ops[name](p),name);}
const source=ref.importSVG(svg);
near(source,api.importSVG(svg));op('import',{svg});op('export',{source});
near(ref.exportSVG(source),api.exportSVG(source));near(ref.describe(source),api.describe(source));
const segments=source.root.children[0].children[0].segments;
near(ref.handles(segments),api.handles(segments));
for(const tangent of ['free','aligned','mirrored']){
  const edits=[{kind:'point',key:'road',segment:1,handle:'c2',at:[3,2],tangent},
    {kind:'attributes',key:'box',attrs:{fill:'#ab1000'}}];
  near(ref.edit(source,edits),api.edit(source,edits));op('edit',{source,edits});
}
for(const key of ['box','road','arc','dot']){
  for(const space of ['local','document']){
    const options={space,tolerance:.08};
    near(ref.path(source,key,options),api.path(source,key,options),key);op('path',{source,key,options});
  }
  for(const samples of [1,2,4]){
    const options={width:21,height:17,samples,rule:samples===2?'evenodd':'nonzero'};
    near(ref.fillMask(source,key,options),api.fillMask(source,key,options),key);op('fillMask',{source,key,options});
  }
}
for(const xml of ['<svg><title>A &amp; B</title><g id="one"><path d="M0 0L1 1"/></g><use href="#one"/></svg>',
  '<svg><desc>⛵</desc><rect width="10" height="10"/></svg>','<svg><g><g id="_ink1"><title><![CDATA[<A>]]></title></g><desc id="_ink3">A &amp; B</desc></g><path d="M1 1L2 2"/></svg>',
  '<svg/>']){
  const source=api.importSVG(xml);
  near(ref.importSVG(xml),source);near(ref.exportSVG(source),api.exportSVG(source));
}
for(const [key,...args] of [['importSVG','<svg><g>'],['importSVG','<svg><use href="#dead"/></svg>'],
  ['importSVG','<svg><g id="a"><use href="#a"/></g></svg>'],['exportSVG',{}],['handles',[['Z']]],['edit',source,[{key:'bad'}]],
  ['describe',null],['path',source,'missing'],['path',source,'road',{maxPoints:1}],['fillMask',source,'dot',{samples:3}]]){
  let error;try{ref[key](...args);}catch(e){error=e;}
  assert.ok(error);assert.throws(()=>api[key](...args),{name:error.name,message:error.message});
}
const nested=ref.importSVG('<svg viewBox="0 0 24 16" fill-rule="evenodd"><svg x="2" y="4" viewBox="0 0 8 8" width="12" height="10">'+
  '<polygon id="triangle" points="0 0 8 4 0 8"/><polyline id="wire" points="1 1 3 4 5 5"/><ellipse id="oval" cx="3" cy="4" rx="3" ry="1"/>'+
  '<path id="double" d="M0 0 L8 0 8 8 0 8 0 0 Z M2 2 L6 2 6 6 2 6 Z"/>'+
  '<path id="after" d="M1 1 Z L7 7 L7 1 Z M4 4 Q4 4 4 4"/><line id="line" x2="4" y2="4"/></svg></svg>');
for(const key of ['triangle','wire','oval','double','after','line']){
  near(ref.path(nested,key),api.path(nested,key));
  for(const rule of ['evenodd','nonzero']){
    const options={width:31,height:17,rule,samples:4};
    near(ref.fillMask(nested,key,options),api.fillMask(nested,key,options));
  }
}
for(const [key,maxPoints] of [['arc',2],['road',2],['dot',3]]){
  let error;
  try{ref.path(source,key,{maxPoints});}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>api.path(source,key,{maxPoints}),{name:error.name,message:error.message});
}
const loops='<svg><g id="g"><path id="loop" d="m0 0 c1 2 3 4 1 1 s2 1 -1 -1 z m1 2 h3 v-1 t2 2 q1 1 2 4 t1 1"/></g><g id="end"/></svg>';
const loop=ref.importSVG(loops);
near(loop,api.importSVG(loops));
for(const [segment,handle] of [[0,'end'],[2,'end'],[1,'c1'],[2,'c2'],[1,'c2'],[7,'control']]){
  for(const tangent of handle==='control'?['free']:['mirrored','aligned','free']){
    const edits=[{kind:'point',key:'loop',segment,handle,at:[-2,4],tangent},{kind:'move',key:'loop',parent:'end'}];
    near(ref.edit(loop,edits),api.edit(loop,edits));
  }
}
const edits=[{kind:'path',key:'loop',d:'M1 1l3 4 2 3H4V2a1 2 0 1 0 2 2Z'},
  {kind:'segment',key:'loop',segment:1,value:['L',3,4]}];
near(ref.edit(loop,edits),api.edit(loop,edits));
assert.throws(()=>api.edit(loop,[{kind:'move',key:'g',parent:'g'}]),/own subtree/);
report();
