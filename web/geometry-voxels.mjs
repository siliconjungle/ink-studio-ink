import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

const cellVector=cl=>point(cl.length?cl:[cl,cl,cl]);
const coords=p=>xyz(p).map(numberValue);
const codes=row=>{
  const text=row.replace(/\s+$/,'');
  return Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
};
function layer(entry){
  const repeated=Array.isArray(entry)&&typeof entry[1]==='number';
  const data=repeated?entry[0]:entry;
  const rows=(typeof data==='string'?data.split(/[\/\n]/):data).map(codes);
  return {rows,copies:repeated?Math.max(0,Math.ceil(entry[1])||0):1};
}
const passKeys=['tag','whole','ghost','neg','k','g','hold','bump','reach'];

export function voxelModels(module,sampler){
  const I=module.functions,F=sampler.functions,cache=new WeakMap();
  function read(spec){
    if(cache.has(spec))return cache.get(spec);
    const src=spec.front||spec.layers,front=!!spec.front;
    if(!src)throw Error('vox: a model needs layers or front');
    const layers=Array.from(src,layer),keys=Object.keys(spec.key||{});
    const mirror=spec.mirror==='x'?1:spec.mirror==='xo'?2:0;
    const result=I.parse(layers,keys.map(k=>k.length===1?k.charCodeAt(0):65536),front,mirror);
    if(result.error)throw Error("vox: the letter '"+String.fromCharCode(result.error-1)+"' is not in the model's key");
    const size=result.size;
    // Empty Math.max calls in the original document format expose -Infinity.
    if(!(front?size.ny:size.nz))size.nx=-Infinity;
    if(!(front?size.nz:size.ny))size[front?'ny':'nz']=-Infinity;
    const entry={value:{...size,grid:new Uint8Array(result.values),keys},exposed:false};
    cache.set(spec,entry);
    return entry;
  }
  function parse(spec){
    const entry=read(spec);
    entry.exposed=true;
    return entry.value;
  }
  function size(spec,cell){
    const {nx,ny,nz}=read(spec).value,cl=cellVector(cell||spec.cell||.1);
    if(nx===-Infinity)return [nx*cl.x,ny*cl.y,nz*cl.z];
    return coords(I.dimensions({nx,ny,nz},cl));
  }
  function add(local,S,spec,options){
    const o=options||{},entry=read(spec),{nx,ny,nz,grid,keys}=entry.value;
    if(!grid.length)return [];
    const hard=o.hard===undefined?!!spec.hard:!!o.hard;
    const yaw=+(o.yaw||0),at=o.at||[0,0,0];
    const placement=I.place({nx,ny,nz},{cell:cellVector(o.cell||spec.cell||.1),hard,yaw,
      rounding:+(o.round===undefined?spec.round||0:o.round),up:point(o.ax?.[1]||[0,1,0]),
      frame:!!o.ax,origin:point(at),res:+S.res});
    const {model,axes}=placement;
    const ax=o.ax||(yaw?[coords(axes.x),coords(axes.y),coords(axes.z)]:undefined);
    const center=o.anchor==='centre'?at:coords(placement.center);
    const res=o.res||spec.res||numberValue(placement.res),pass={};
    for(const key of passKeys)if(o[key]!==undefined)pass[key]=o[key];

    // One distance query serves every material at a location. Capture a
    // private grid once, but preserve edits through a public parse() result.
    const body={model,grid:Array.from(grid)};
    const bind=retained(module,body,grid.length>=16&&grid.length<=100000);
    const sampleBind=retained(sampler,body,grid.length>=128&&grid.length<=100000);
    let qx=NaN,qy=NaN,qz=NaN,hit,ask,facesFor;
    function distance(id,x,y,z){
      if(x!==qx||y!==qy||z!==qz){
        const q={x,y,z};
        if(entry.exposed){
          const w=I.window(model,q);
          hit=I.evaluate(model,w,w.cells.map(c=>grid[c.index]??0));
        }else{
          ask??=bind('ask');
          hit=ask(q);
          hit={key:hit.key,distance:numberValue(hit.distance),penalty:numberValue(hit.penalty)};
        }
        qx=x;qy=y;qz=z;
      }
      return numberValue(I.distance(hit,id));
    }
    let seed=12345;
    function scatter(faces,emit,watch=false){
      let cursor={face:0,i:0,j:0,seed};
      while(cursor.face<faces.length){
        const batch=F.samples(faces,cursor,hard);
        for(const sample of batch){
          const previous=cursor.face;
          cursor=sample.next;
          seed=cursor.seed;
          emit(...coords(sample.point));
          // An emitter may obtain the grid for the first time. Finish this
          // face, then resume with live neighbor reads at the next side.
          if(watch&&entry.exposed&&previous!==cursor.face)return faces[previous];
          // A nested sample may have advanced the shared scatter sequence.
          if(seed!==cursor.seed){cursor={...cursor,seed};break;}
        }
      }
    }
    function sample(id,rs,emit){
      function visitLive(index,first=0){
        for(const side of F.sides(model,index,rs)){
          if(side.face.direction>=first&&!grid[side.neighbor])scatter([side.face],emit);
        }
      }
      for(let start=0;start<grid.length;){
        if(entry.exposed){
          if(grid[start]===id)visitLive(start);
          start++;
        }else{
          facesFor??=sampleBind('faces');
          const n=Math.min(128,grid.length-start);
          const resume=scatter(facesFor(id,rs,start,n),emit,true);
          if(resume){
            visitLive(resume.owner,resume.direction+1);
            start=resume.owner+1;
          }else start+=n;
        }
      }
    }
    const active=new Set(I.ids(body.grid));
    return keys.map((key,index)=>{
      const id=index+1,value=spec.key[key],mat=typeof value==='number'?{r:[value]}:value;
      if(!(entry.exposed?grid.includes(id):active.has(id)))return null;
      return local(center,placement.radius,(x,y,z)=>distance(id,x,y,z),(rs,emit)=>sample(id,rs,emit),
        mat,Object.assign({res,ax},hard?{}:{reach:placement.reach},pass));
    }).filter(Boolean);
  }
  return {parse,add,size};
}
