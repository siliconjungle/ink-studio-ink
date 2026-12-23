import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portfield/vector.mjs';
import {functions as D} from '../build/portfield/document.mjs';
import {functions as A} from '../build/portfield/affine.mjs';
import {installVector} from '../web/portfield-vector.mjs';
const {near,report}=suite('portfield-vector');
const ref=original.KIT.procedural.vectorResources,api={},ops={};
installVector({ink:key=>key==='portfield_vector'?I:key==='portfield_document'?D:A,load:path=>path.split('.').reduce((o,k)=>o[k],original),
  provide:(path,fn)=>{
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
  '<svg><desc>⛵</desc><rect width="10" height="10"/></svg>','<svg/>']){
  const source=api.importSVG(xml);
  near(ref.importSVG(xml),source);near(ref.exportSVG(source),api.exportSVG(source));
}
for(const [key,...args] of [['importSVG','<svg><g>'],['importSVG','<svg><use href="#dead"/></svg>'],
  ['importSVG','<svg><g id="a"><use href="#a"/></g></svg>'],['exportSVG',{}],['handles',[['Z']]],['edit',source,[{key:'bad'}]],
  ['describe',null],['path',source,'missing'],['path',source,'road',{maxPoints:1}],['fillMask',source,'dot',{samples:3}]]){
  let error;try{ref[key](...args);}catch(e){error=e;}
  assert.ok(error);assert.throws(()=>api[key](...args),{name:error.name,message:error.message});
}
report();
