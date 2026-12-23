import {point,xyz} from './geometry-values.mjs';

export function graphUtilities(I,load){
  const cubes=new WeakMap();
  function cube({stack,cubeSize:size}){
    let cache=cubes.get(stack);
    const key=JSON.stringify(stack);
    if(cache?.key!==key)cubes.set(stack,cache={key,sizes:new Map()});
    if(!cache.sizes.has(size)){
      const transform=load('ColorStack').prepare(stack),rgb=[0,0,0];
      const colors=I.cube(size).map(p=>{transform.sample(xyz(p),rgb);return point(rgb);});
      const {data,samples}=I.pack(colors),luts=load('ColorLUT');
      const lut=luts.normalize({size,interpolation:'trilinear',data:samples},true);
      cache.sizes.set(size,{size,data:Uint8Array.from(data),sample:luts.prepare(lut).sample});
    }
    return cache.sizes.get(size);
  }
  function ownerGroups(world){
    const index=load('TargetSelectors').index(world),tokens=new Map();
    function token(kind,value){
      if(value==null)return 0;
      const key=JSON.stringify([kind,value]);
      if(!tokens.has(key))tokens.set(key,tokens.size+1);
      return tokens.get(key);
    }
    const rows=Array.from({length:world.count},(_,i)=>{
      const {entity,object,material}=index.row(i);
      return {entity:token('entity',entity),object:token('object',object),material:token('material',material)};
    });
    return Uint32Array.from(I.groups(rows,tokens.size+1));
  }
  function resources(plan,w,h){
    if(!plan||!Array.isArray(plan.passes))throw new TypeError('Expected a prepared render graph');
    if(!Number.isSafeInteger(w)||!Number.isSafeInteger(h)||w<1||h<1||w>32768||h>32768)
      throw new RangeError('Invalid render graph dimensions');
    const ids=new Map([['scene',0]]);
    const id=name=>{if(!ids.has(name))ids.set(name,ids.size);return ids.get(name);};
    const nodes=plan.passes.map(node=>{
      const {budget,bank,window:pane}=node;
      return {id:id(node.id),input:id(node.input),kind:node.type,enabled:!!node.enabled,
        effect:!!node.effect,motion:!!node.motion,address:!!node.address,linear:node.address?.filter==='linear',
        regions:node.regions?.length??0,slots:node.slots??1,
        dependencies:Array.from(node.dependencies,k=>({id:id(k),last:plan.lastUse.get(k)??-1})),
        quality:{scale:budget?.scale??1,pixels:budget?.maxPixels??Infinity,samples:budget?.maxSamples??1,span:node.span??1},
        bank:{enabled:!!bank,grid:!!bank?.grid,rules:bank?.rules?.length??0,refresh:!!bank?.refresh},
        pane:{enabled:!!pane,w:pane?.place.size[0]??0,h:pane?.place.size[1]??0,linear:!!pane?.linear,mask:!!pane?.sourceMask}};
    });
    const {passes:rows,...metrics}=I.resources(nodes,ids.size,w,h);
    const limits=plan.budget??{maxTransientPixels:67108864,maxHistoryPixels:8388608,maxWork:268435456};
    if(metrics.transientPixels>limits.maxTransientPixels)throw new RangeError('Render graph exceeds its transient pixel budget');
    if(metrics.historyPixels>limits.maxHistoryPixels)throw new RangeError('Screen history exceeds its pixel budget');
    if(metrics.work>limits.maxWork)throw new RangeError('Render graph exceeds its work budget');
    const passes=rows.map(({size,work},i)=>{
      const {id,type,enabled}=plan.passes[i];
      return {id,type,...size,work,enabled};
    });
    return {width:w,height:h,passes,...metrics,limits};
  }
  return {resources,ownerGroups,cube};
}
