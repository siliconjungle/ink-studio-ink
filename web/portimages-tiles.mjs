// Stamp callbacks, metadata and map adapters from paq-def-tile-generator and paq-def-tile-sampler.
export function makeTiles({I,P,load,descriptor,wrap,pack,storage,dimensions,fields,axis,requireImage,
  integerMax,convertColor,ColorSpace,ColorCurves},{sampler}) {
  const compile=source=>load('KIT.procedural.shapeLibrary.compile')(source);
  const stamp={type:'rectangle',size:[1,1]};
  const freeze=v=>load('KIT.procedural.data.freeze')(v);
  const hash=P.salt,hash01=P.draw;
  const addressGrid=(cols,rows,{periodic:[u,v],aspect})=>({cols,rows,u,v,aspect});
  const patterns=Object.freeze(['grid','brick','column-stagger','checker']);
  const finite=Number.isFinite, safe=Number.isSafeInteger;
  const within=(n,lo,hi)=>finite(n)&&n>=lo&&n<=hi;
  const pair=(values,test)=>Array.isArray(values)&&values.length===2&&Array.from(values).every(test);
  let linear;
  const toLinear=rgb=>(linear??=ColorSpace.prepare('srgb','srgb-linear'))(rgb);
  function color(value) {
    if (Array.isArray(value)&&value.length===4&&Array.from(value).every(n=>within(n,0,1))) return value.slice();
    return [...ColorCurves.color(value),1];
  }

  function settings(columns,rows,options,seed) {
    if (![columns,rows].every(n=>safe(n)&&within(n,1,128))||columns*rows>4096)
      throw new RangeError('Tile grid needs 1–128 counts and at most 4096 cells');
    if (!fields(options,['pattern','size','gutter','rotation','rowOffset','columnOffset','wrap','crop','aspect',
      'color','palette','colorMode','background','jitter','samples','precision','seed']))
      throw new TypeError('Unknown Tile Generator option');
    const {pattern='grid',size=[1,1],gutter=[.08,.08],rotation=0,rowOffset=pattern==='brick'?.5:0,
      columnOffset=pattern==='column-stagger'?.5:0,wrap:periodic=[true,true],crop=[0,0,1,1],aspect=1,
      color:base='#b97853',palette,colorMode='tile',background=[0,0,0,0],jitter={},
      samples=1,precision='unorm8',seed:resolvedSeed=seed}=options;
    if (!patterns.includes(pattern)||!pair(size,n=>within(n,.025,3))||!pair(gutter,n=>within(n,0,.98))||
        !finite(rotation)||![rowOffset,columnOffset].every(n=>within(n,-4,4))||!within(aspect,.125,8)||
        !pair(periodic,n=>typeof n==='boolean')||!['tile','course','column','cycle'].includes(colorMode)||
        ![1,2,4].includes(samples)||!Object.hasOwn(storage,precision)||!safe(resolvedSeed))
      throw new RangeError('Invalid tile pattern, size, gutter, angle, offset, wrap, sampling or seed');
    if (pattern==='checker'&&(periodic[0]&&columns%2||periodic[1]&&rows%2))
      throw new RangeError('Checker needs an even count on each wrapped axis');
    if (!Array.isArray(crop)||crop.length!==4||!Array.from(crop).every(n=>within(n,-32,32))||
        crop[2]-crop[0]<1/8192||crop[3]-crop[1]<1/8192)
      throw new RangeError('Tile crop needs increasing left, top, right, bottom bounds in texture coordinates');
    if (!fields(jitter,['position','size','rotation','color'])) throw new TypeError('Unknown tile jitter control');
    const {position=[0,0],size:scale=[0,0],rotation:turn=0,color:tone=0}=jitter;
    if (!pair(position,n=>within(n,0,.95))||!pair(scale,n=>within(n,0,.95))||
        !within(turn,0,180)||!within(tone,0,1))
      throw new RangeError('Tile jitter needs bounded position, size, angle and color variations');
    if (palette!==undefined&&(!Array.isArray(palette)||palette.length<1||palette.length>64))
      throw new RangeError('A tile palette needs 1–64 colors');
    const colors=Array.from(palette??[base],color);
    return {pattern,size,gutter,rotation,rowOffset,columnOffset,periodic,crop,aspect,colors,colorMode,
      background:color(background),position,scale,turn,tone,samples,precision,seed:resolvedSeed};
  }

  const courseOffsets=P.offsets;
  function prepare(columns,rows,config,stamps,driver) {
    const {pattern,periodic,aspect,size,gutter,rotation,colors,colorMode,seed,position,scale,turn,tone}=config;
    const toDisplay=ColorSpace.prepare('srgb-linear',{space:'srgb',outOfRange:'clamp'});
    const course=courseOffsets(rows,config.rowOffset,periodic[1]);
    const column=courseOffsets(columns,config.columnOffset,periodic[0]);
    const buckets=Array.from({length:columns*rows},()=>[]), placements=[];
    const salt=hash('tile generator/'+seed), grid=addressGrid(columns,rows,config);
    const stream=name=>driver?.salts[name]??salt;
    const positionSalt=stream('position'), scaleSalt=stream('scale'), rotationSalt=stream('rotation'), colorSalt=stream('color');
    const signed=(id,channel,key)=>P.signed(channel+'/'+id,key);
    const rejected={density:0,visibility:0};
    let visits=0,maxCandidates=0,maxCost=0;
    for (let r=0;r<rows;r++) for (let c=0;c<columns;c++) {
      if (pattern==='checker'&&(c+r)%2) continue;
      const id=1+r*columns+c;
      const u=c+.5+course.phases[r], v=r+.5+column.phases[c], anchor=[u/columns,v/rows];
      const driven=driver?.at(id,anchor);
      if (driven?.skip) { rejected[driven.skip]++; continue; }
      const stampId=driven?.stampId??1, shape=stamps[stampId-1], priority=driven?.priority??0;
      const center=[(u+position[0]*signed(id,'u',positionSalt)+(driven?.position[0]??0))/columns,
        (v+position[1]*signed(id,'v',positionSalt)+(driven?.position[1]??0))/rows];
      const stampSize=size.map((n,i)=>n*(1-gutter[i])*(1+scale[i]*signed(id,i?'height':'width',scaleSalt))*(driven?.scale[i]??1));
      const angle=(rotation%360+turn*signed(id,'angle',rotationSalt)+(driven?.rotation??0))%360;

      let slot = id-1;
      if (colorMode==='course') slot=r;
      if (colorMode==='column') slot=c;
      if (colorMode==='tile') slot=Math.floor(hash01('palette/'+id,colorSalt)*colors.length);
      const rgba=colors[slot%colors.length], shift=tone*signed(id,'tone',colorSalt);
      const rgb=rgba.slice(0,3).map(n=>shift<0 ? n*(1+shift) : n+(1-n)*shift);
      const rgbaLinear=[...toLinear(rgb),rgba[3]];
      const tint=driven?.color;
      if (tint) for (let i=0;i<4;i++) rgbaLinear[i]*=tint[i];
      const displayColor=tint ? [...toDisplay(rgbaLinear),rgbaLinear[3]] : [...rgb,rgba[3]];
      const box=P.extent(grid,center,stampSize,angle), {sx,sy,cos,sin,count}=box;
      if ((visits+=count)>1e6) throw new RangeError('Tile placements exceed their bucket budget');
      const tile={id,row:r+1,cos,sin,sx,sy,rgba:rgbaLinear,shape,stampId,priority};
      if (count) maxCost=Math.max(maxCost,shape.cost);
      for(const {bucket,x,y} of P.copies(grid,center,box)){
        buckets[bucket].push({tile,x,y});
        maxCandidates=Math.max(maxCandidates,buckets[bucket].length);
      }
      placements.push({id,row:r+1,column:c+1,center,size:stampSize,rotation:angle,color:displayColor,
        ...(driver&&{anchor,stampId,priority})});
    }
    if (driver?.prioritize) for (const bucket of buckets)
      bucket.sort((a,b)=>a.tile.priority-b.tile.priority || a.tile.id-b.tile.id);
    return {buckets,work:Math.max(1,maxCandidates*maxCost),layout:{pattern,columns,rows,wrap:periodic.slice(),aspect,seed,
      rowOffset:course,columnOffset:column,placements,...(driver&&{rejected,seeds:driver.seeds})}};
  }

  // Invoke each external distance/profile callback at its local coordinates.
  function hits({bucket,x,y},buckets,aspect) {
    const copies=buckets[bucket]??[], result=[];
    for(let i=copies.length;i>0;){
      const {tile}=copies[i-1], {id,row,stampId,cos,sin,sx,sy,rgba}=tile;
      const {distance,profile}=tile.shape;
      let opacity=0;
      do {
        const copy=copies[--i];
        const {x:px,y:py}=P.local(x,y,copy.x,copy.y,aspect,cos,sin,sx,sy);
        if(px>=0&&px<=1&&py>=0&&py<=1&&distance(px,py)<=0)
          opacity=Math.max(opacity,profile?profile(px,py):1);
      } while(i>0&&copies[i-1].tile===tile);
      if(opacity)result.push({id,row,stampId,rgba,opacity});
    }
    return result;
  }

  function render(width,height,columns,rows,sources,options,seed,controls) {
    if (![width,height].every(n=>safe(n)&&n>0)||!dimensions({width,height})||width*height>4e6)
      throw new RangeError('Tile bake exceeds its four-million-texel budget');
    const config=settings(columns,rows,options,seed);
    if (!Array.isArray(sources)||sources.length<1||sources.length>32)
      throw new RangeError('Tile sampling needs 1–32 signed stamp definitions');
    const stamps=Array.from(sources,source=>compile(source));
    const driver=controls?.(config.seed,config.periodic,stamps.length);
    const {buckets,work,layout}=prepare(columns,rows,config,stamps,driver);
    const {samples,precision,crop,periodic}=config, subpixels=samples*samples, count=width*height;
    if (count*(subpixels+(samples===1?0:1))*work>160e6)
      throw new RangeError('Tile bake exceeds its sample budget');
    const [left,top,right,bottom]=crop, spans=[right-left,bottom-top];
    const bake=P.bake(crop,width,height,samples);
    const address=spans.map((n,i)=>periodic[i]&&Math.abs(n-Math.round(n))<1e-12?'wrap':'clamp');
    const tiling={u:address[0],v:address[1]}, materialSeed=config.seed;
    const data=new storage[precision](count*4), coverage=new Float32Array(count);
    const id=new Float32Array(count), course=new Float32Array(count);
    const picked=driver&&new Float32Array(count);
    const grid={width,height,channels:4,data}, colorSpec=descriptor(grid,{intent:'color',colorSpace:'srgb',
      precision,tiling,materialSeed,sampling:samples===1?'nearest':'linear'});
    const addressSpec=addressGrid(columns,rows,config);
    const bg=[...toLinear(config.background.slice(0,3)),config.background[3]];
    const toDisplay=ColorSpace.prepare('srgb-linear',{space:'srgb',outOfRange:'clamp'});
    const batch=Math.max(1,Math.floor(8192/work/bake.stride));
    let p=0;
    for(let y=0;y<height;y++) for(let start=0;start<width;start+=batch){
      const points=P.tileLine(addressSpec,bake,y,Math.min(batch,width-start),start);
      const layer=points.map(q=>hits(q,buckets,config.aspect));
      for(const pixel of P.tilePixels(bake,layer,bg)){
        const rgb=toDisplay([pixel.r,pixel.g,pixel.b]);
        for(let c=0;c<3;c++)data[4*p+c]=pack(rgb[c],colorSpec,false,'clamp');
        data[4*p+3]=pack(pixel.a,colorSpec,true,'clamp');
        coverage[p]=pixel.coverage;
        id[p]=pixel.id;
        course[p]=pixel.row;
        if(picked)picked[p]=pixel.stampId;
        p++;
      }
    }
    function scalar(data,intent,sampling='nearest') {
      const raster={width,height,channels:1,data};
      return wrap(raster,descriptor(raster,{intent,precision:'float32',tiling,materialSeed,sampling}));
    }
    return {value:wrap(grid,colorSpec),coverage:scalar(coverage,'mask',samples===1?'nearest':'linear'),
      tileId:scalar(id,'data'),course:scalar(course,'data'),layout:freeze(layout),
      ...(picked&&{stampId:scalar(picked,'data')})};
  }
  function generate(width,height,columns=4,rows=6,source=stamp,options={},seed=0) {
    return render(width,height,columns,rows,[source],options,seed);
  }
  const mapNames=['selection','position','rotation','scale','color','density','visibility','priority'];
  const streams=['selection','position','rotation','scale','color','density'];
  const stampDefaults=Object.freeze([stamp]);
  const unit=I.unit;
  const neutralPosition=[0,0], neutralScale=[1,1];

  function mapReader(name,source,filter) {
    const {raster,descriptor}=requireImage(source), {width,height,channels,data}=raster;
    const {intent,units,precision,tiling,sampling}=descriptor, colored=name==='color'&&intent==='color';
    const counts=name==='position'?[2]:name==='scale'?[1,2]:[1];
    if (!colored&&(!['data','mask'].includes(intent)||units!=='unitless'||!counts.includes(channels))) {
      const expected=name==='color'?'typed color or a unitless scalar image':'unitless '+counts.join(' or ')+' channel samples';
      throw new TypeError('Tile '+name+' map needs '+expected);
    }
    const axes=[tiling.u,tiling.v].map(axis), values=new Float64Array(colored?4:channels);
    const scale=integerMax(precision)||1;
    const rgb=[0,0,0], read=colored&&convertColor(descriptor,'srgb-linear');
    const accumulate=colored ? (i,out,weight)=>{
      const a=I.mul(read(data,i,rgb),weight);
      if (!a) return;
      for(let c=0;c<3;c++) out[c]=I.accumulate(out[c],a,unit(rgb[c]),1);
      out[3]=I.accumulate(out[3],1,a,1);
    } : (i,out,weight)=>{
      for(let c=0;c<channels;c++) out[c]=I.accumulate(out[c],weight,unit(I.decode(data[i+c],scale)),1);
    };
    const sample=sampler({width,height,accumulate},channels,filter==='image'?sampling:filter,...axes);
    return (u,v)=>{
      values.fill(0); sample(u,v,1,values);
      if(colored) {
        const a=values[3];
        if(a) for(let c=0;c<3;c++) values[c]=I.decode(values[c],a);
      }
      for(let c=0;c<values.length;c++) values[c]=unit(values[c]);
      return values;
    };
  }

  function drivers(maps,controls) {
    if(!fields(maps,mapNames)||!fields(controls,['positionAmount','scaleRange','rotationAmount','density',
      'visibilityThreshold','mapFilter','seeds'])) throw new TypeError('Unknown Tile Sampler map or control');
    const {positionAmount=[1,1],scaleRange=[.25,1.75],rotationAmount=180,density=1,
      visibilityThreshold=.5,mapFilter='image',seeds}=controls;
    if(!pair(positionAmount,n=>within(n,0,4))||!pair(scaleRange,n=>within(n,.025,4))||scaleRange[0]>scaleRange[1]||
      !within(rotationAmount,0,360)||!within(density,0,1)||!within(visibilityThreshold,0,1)||
      !['image','nearest','linear'].includes(mapFilter)||seeds!==undefined&&
      (!fields(seeds,streams)||!Object.values(seeds).every(Number.isSafeInteger)))
      throw new RangeError('Invalid Tile Sampler map range, filter, density, visibility or seed stream');
    const reader=Object.fromEntries(Object.entries(maps).filter(([,source])=>source!==null)
      .map(([name,source])=>[name,mapReader(name,source,mapFilter)]));
    const [lo,hi]=scaleRange;
    return (root,periodic,count)=>{
      const keys=Object.fromEntries(streams.map(name=>[name,seeds?.[name]??root]));
      const salts=Object.fromEntries(streams.map(name=>[name,hash('tile generator/'+keys[name])]));
      const normalize=(n,i)=>periodic[i]?n-Math.floor(n):n;
      return {seeds:keys,salts,prioritize:!!reader.priority,at(id,anchor){
        const u=normalize(anchor[0],0),v=normalize(anchor[1],1);
        if(reader.visibility&&reader.visibility(u,v)[0]<visibilityThreshold) return {skip:'visibility'};
        const probability=density*(reader.density?.(u,v)[0]??1);
        if(hash01('density/'+id,salts.density)>=probability) return {skip:'density'};
        const selection=reader.selection?.(u,v)[0]??hash01('selection/'+id,salts.selection);
        const stampId=Math.min(count,1+Math.floor(unit(selection)*count));
        const rg=reader.position?.(u,v), size=reader.scale?.(u,v), tint=reader.color?.(u,v);
        const rotation=reader.rotation ? (2*unit(reader.rotation(u,v)[0])-1)*rotationAmount : 0;
        const priority=reader.priority?.(u,v)[0]??0;
        const color=tint?.length===1 ? [tint[0],tint[0],tint[0],1] : tint;
        return {stampId,priority,rotation,position:rg?[(2*unit(rg[0])-1)*positionAmount[0],(2*unit(rg[1])-1)*positionAmount[1]]:neutralPosition,
          scale:size?[lo+(hi-lo)*unit(size[0]),lo+(hi-lo)*unit(size[1]??size[0])]:neutralScale,
          color};
      }};
    };
  }

  function sample(width,height,columns=4,rows=6,stamps=stampDefaults,maps={},options={},controls={},seed=0) {
    return render(width,height,columns,rows,stamps,options,seed,drivers(maps,controls));
  }
  return {tileGenerator:generate,tileSampler:sample};
};
