// The host owns raster buffers, pixel traversal and stable depth ordering.
// The same Ink compositor handles stack, height and depth coverage.
export function layerRuns(K,{dimensions,view,aligned,image,coverage}){
  const blends={normal:(_,b)=>b,multiply:K.multiply,screen:K.screen,overlay:K.overlay,
    hardLight:(a,b)=>K.overlay(b,a),softLight:K.softLight,darken:K.min,lighten:K.max,
    difference:K.difference,exclusion:K.exclusion,add:K.lightenAdd,subtract:K.darkenSubtract};
  function prepare(layer,ordering){
    const {source,x=0,y=0,mode='normal',opacity=1,mask,maskOptions,tint=[1,1,1]}=layer??{};
    if(![x,y].every(Number.isSafeInteger)||!Object.hasOwn(blends,mode)||!Number.isFinite(opacity)||opacity<0||opacity>1)
      throw new RangeError('Raster layer needs integer offsets, a known blend and opacity from 0 to 1');
    const {width,height,data,channels}=view(source);
    const level=ordering==='stack'?0:layer[ordering]??0;
    const levels=Number.isFinite(level)?null:aligned(level,width,height,true).data;
    if(!Array.isArray(tint)||tint.length!==3||!Array.from(tint).every(v=>Number.isFinite(v)&&v>=0&&v<=1))
      throw new TypeError('Raster tint needs three RGB multipliers from 0 to 1');
    const gate=mask===undefined?null:coverage(mask,width,height,maskOptions);
    const alphaIndex=K.alphaIndex(channels),rgb=[0,1,2].map(c=>K.channelIndex(channels,c));
    return {x,y,width,height,opacity,level,levels,gate,alphaIndex,rgb,data,channels,tint,blend:blends[mode]};
  }
  function stack({width,height,layers,options:{softness=0,bias=0}={}},ordering){
    dimensions(width,height);
    if(!Array.isArray(layers)||layers.length>512||!Number.isFinite(softness)||softness<0||!Number.isFinite(bias))
      throw new RangeError('Invalid raster stack layers, ordering or height blend options');
    const size=width*height;
    if(size*layers.length>64e6)throw new RangeError('Raster stack exceeds its layer visit budget');
    const entries=Array.from(layers,l=>({layer:prepare(l,ordering)}));
    const color=new Uint8Array(size*4),scalar=ordering==='stack'?null:new Float64Array(size);
    const hits=[],state=new Float64Array(3);
    for(let y=0,i=0;y<height;y++)for(let x=0;x<width;x++,i++){
      hits.length=0;
      for(const entry of entries){
        const l=entry.layer,u=x-l.x,v=y-l.y;
        if(!l.opacity||u<0||v<0||u>=l.width||v>=l.height)continue;
        const p=K.offset(u,v,l.width,1),at=p*l.channels;
        const opacity=l.alphaIndex<0?1:K.unit(l.data[at+l.alphaIndex],255);
        const alpha=K.multiply(K.multiply(opacity,l.opacity),l.gate?l.gate(p):1);
        if(!alpha)continue;
        entry.at=at;
        entry.alpha=alpha;
        entry.level=l.levels?l.levels[p]:l.level;
        hits.push(entry);
      }
      if(ordering==='depth')hits.sort((a,b)=>K.subtract(b.level,a.level));
      state.fill(0);
      let opacity=0,level=0;
      for(const hit of hits){
        const {layer:l,at,alpha}=hit,old=opacity;
        const front=ordering==='height'&&old?K.heightWeight(K.add(K.subtract(hit.level,level),bias),softness):1;
        for(let c=0;c<3;c++){
          const src=K.tint(l.data[at+l.rgb[c]],l.tint[c]);
          const blended=old?l.blend(K.divide(state[c],old),src):src;
          state[c]=K.composite(state[c],alpha,front,old,src,blended);
        }
        opacity=K.opacity(old,alpha);
        if(ordering==='height')level=K.lerp(level,hit.level,K.coverage(alpha,old,front,opacity));
        if(ordering==='depth')level=hit.level;
      }
      color[i*4+3]=K.byte(K.multiply(opacity,255));
      if(color[i*4+3]){
        for(let c=0;c<3;c++)color[i*4+c]=K.straight(state[c],opacity);
        if(scalar)scalar[i]=level;
      }
    }
    const shape={width,height};
    return {value:image(shape,4,color),...(scalar&&{[ordering]:image(shape,1,scalar)})};
  }
  function blend({background,foreground,options}){
    const {width,height,pivot}=view(background);
    const {value}=stack({width,height,layers:[{source:background},{...options,source:foreground}]},'stack');
    if(pivot)value.pivot=pivot.slice();
    return {value};
  }
  const runs={'raster.blend':blend};
  for(const ordering of ['stack','height','depth']){
    runs['raster.'+ordering]=({width,height,layers,options})=>stack({width,height,layers,options:{...options}},ordering);
  }
  return runs;
}
