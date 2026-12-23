import {factory as Bitmap} from './portworld-material-bitmaps.mjs';
import {factory as Vector} from './portworld-material-vectors.mjs';
import {factory as Font} from './portworld-material-fonts.mjs';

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
