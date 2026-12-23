import {factory as Bitmap} from './portworld-material-bitmaps.mjs';
import {factory as Vector} from './portworld-material-vectors.mjs';
import {factory as Font} from './portworld-material-fonts.mjs';
import {factory as presets} from './portworld-material-presets.mjs';
import {factory as parameters} from './portworld-material-parameters.mjs';
import {factory as subgraphs} from './portworld-material-subgraphs.mjs';
import {factory as catalog} from './portworld-graph-catalog.mjs';
import {factory as diff} from './portworld-graph-diff.mjs';
import {factory as graphHost} from './portworld-graph-host.mjs';

export function installMaterial({ink,load,provide}){
  const I=ink('portworld_material');
  let requireHost;
  function require(path){
    if(!requireHost){
      const {createRequire}=globalThis.process.getBuiltinModule('module');
      requireHost=createRequire(createRequire(import.meta.url).resolve('ink-studio/cli/material-graph.js'));
    }
    return requireHost(path);
  }
  function valid(family,row){
    if(!row||![Object.prototype,null].includes(Object.getPrototypeOf(row))||
      typeof row.id!=='string'||row.label!==undefined&&typeof row.label!=='string')return false;
    return I.valid(family,typeof row.kind==='symbol'?'':String(row.kind),row.id,Object.keys(row),row.label?.length??0);
  }
  function describe(family,id,row,loaded){
    const details=family==='Vector'?require('../src/vector-resources.js').describe(loaded.value):{};
    const fields=I.description(family,row.label!==undefined,Object.keys(loaded.info),Object.keys(details));
    const values={id,label:row.label,...loaded.info,...(family!=='Bitmap'&&{sha256:loaded.sha256}),...details};
    return Object.fromEntries(fields.map(key=>[key,values[key]]));
  }
  const kit=()=>({KIT:load('KIT')});
  for(const [factory,names] of [[presets,['editMaterialPresets','exportMaterialPresets']],
    [parameters,['editMaterialParameters']],[subgraphs,['editMaterialSubgraph']],[diff,['diffGraphs']],
    [catalog,['describeGraphNode']],[graphHost,['createGraphHost']]]){
    let api;
    const id=value=>typeof value==='string'&&I.identifier(value,factory===graphHost?96:100);
    const record=factory===diff?v=>v!==null&&typeof v==='object'&&!Array.isArray(v):
      v=>v&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
    for(const name of names)provide('studio.'+name,(...args)=>{
      api??=factory({require,load,kit,id,I,record,own:Object.hasOwn});
      return api[name](...args);
    },{partial:true});
  }
  for(const [family,factory] of Object.entries({Bitmap,Vector,Font})){
    let api;
    for(const operation of ['describe','edit']){
      const name=operation+'Material'+family;
      provide('studio.'+name,(...args)=>{
        api??=factory({load,require,I,valid,describe});
        return api[name](...args);
      },{partial:true});
    }
  }
}
