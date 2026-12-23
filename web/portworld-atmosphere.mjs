import {numberValue as num} from './numeric-values.mjs';

const channels={density:0,temperature:1,fuel:2,vapor:3,velocity:4};
const descriptors=ambient=>({
  density:{background:0,units:'concentration'},temperature:{background:ambient,units:'K'},
  fuel:{background:0,units:'concentration'},vapor:{background:0,units:'concentration'},
  velocity:{background:[0,0,0],units:'world/s'}
});

export function atmosphere(I,{original,check,fields,equal}){
  function options(raw={}){
    check(fields(raw,['factor','strength','frequency','flow','maxCells']),'Unknown atmosphere up-resolution option');
    const value={factor:2,strength:.56,frequency:1.85,flow:.65,maxCells:210000,...raw};
    const {factor,strength,frequency,flow,maxCells}=value;
    const args=[factor,strength,frequency,flow,maxCells];
    check(args.every(Number.isFinite)&&I.atmosphere_options(...args),'Invalid atmosphere up-resolution factor or budget');
    return value;
  }
  function unpack(document){
    const {brickSize,grid,fields}=document,ambient=fields.temperature.background;
    const cells=new Map();
    for(const brick of document.bricks)for(const [name,runs] of Object.entries(brick.fields)){
      const startChannel=channels[name],width=name==='velocity'?3:1;
      for(const {start,values} of runs)for(let i=0;i<values.length;i+=width){
        const key=I.brick_key(start+i/width,brickSize,brick.at,grid.size);
        const row=cells.get(key)??Array(7).fill(0);
        for(let k=0;k<width;k++)row[startChannel+k]=values[i+k]-(name==='temperature'?ambient:0);
        cells.set(key,row);
      }
    }
    return cells;
  }
  function upRes(source,raw,{seed=1,time=0}={}){
    const sparse=original('KIT.procedural.sparseVolume');
    const volume=sparse.create(source),{factor,strength,frequency,flow,maxCells}=options(raw);
    const {grid,brickSize}=volume,{size,spacing,origin}=grid,width=spacing[0],ambient=volume.fields.temperature?.background;
    check(Number.isSafeInteger(seed)&&Number.isFinite(time)&&I.within(time,0,1e6)&&spacing.every(v=>v===width)&&
      Number.isFinite(ambient)&&equal(descriptors(ambient),volume.fields),'Up-resolution needs a native atmosphere frame');
    const base=unpack(volume);
    check(I.child_count(base.size,factor)<=maxCells,'Atmosphere up-resolution exceeds its child-cell budget');
    const fine={origin,size:size.map(v=>v*factor),spacing:spacing.map(v=>v/factor)};
    const children=I.children(factor),out=new Map(),strides=[1,size[0],size[0]*size[1]];
    const settings={factor,strength,frequency,flow,time,width,phase:I.phases(seed)};
    let detail={sum:0,count:0,peak:0};
    for(const [key,row] of base){
      const p=I.coarse_position(key,size);
      const neighbors=strides.flatMap((stride,i)=>[
        p[i]>0?base.get(key-stride)??[]:[],p[i]+1<size[i]?base.get(key+stride)??[]:[]
      ]);
      const result=I.refine(settings,p,fine.size,row,neighbors,children,detail);
      detail=result.detail;
      for(const cell of result.cells)out.set(cell.id,cell.row.map(num));
    }
    const {document}=sparse.bakeSparse({grid:fine,brickSize,fields:descriptors(ambient),maxCells},
      [...out.keys()].sort((a,b)=>a-b),(name,_,key)=>{
        const row=out.get(key);
        return name==='velocity'?row.slice(4):name==='temperature'?row[1]+ambient:row[channels[name]];
      });
    const from=I.totals([...base.values()]),to=I.totals([...unpack(document).values()]);
    const mass=Object.fromEntries(['density','fuel','vapor'].map(name=>{
      const i=channels[name],values=I.mass(from[i],to[i],width,fine.spacing[0]);
      return [name,Object.fromEntries(Object.entries(values).map(([k,v])=>[k,num(v)]))];
    }));
    return {document,report:{factor,strength,frequency,flow,seed,time,baseCells:base.size,childCells:out.size,maxCells,
      bricks:document.bricks.length,densityDetailRms:num(I.rms(detail.sum,detail.count)),densityPeak:num(detail.peak),mass}};
  }
  return {options,upRes};
}
