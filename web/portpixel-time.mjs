import {numberValue as num} from './numeric-values.mjs';

export function installTime({ink,load,provide},{view,size,center,raster,sampler,paint}){
  const I=ink('portpixel_effects'),K=ink('portpixel_raised');
  const finite=Number.isFinite,bounded=x=>typeof x==='number'&&K.bounded(x);
  const int=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
  const budget=16e6;
  const plane=(source,w,h,label)=>{
    const data=source?.data;
    if(source?.width!==w||source.height!==h||(source.channels??1)!==1||
        (!Array.isArray(data)&&!ArrayBuffer.isView(data))||data.length!==w*h)
      throw new RangeError(label+' needs 1 aligned channel(s)');
    for(const v of data)if(!finite(v)||v<0||v>255)
      throw new RangeError(label+' needs finite samples in [0, 255]');
    return data;
  };

  function frames(source,{tag='all',layers}={}) {
    const asset=load('KIT.procedural.graph.raster')(source), clip=asset.clipInfo(tag);
    const {start,end,fps,loop}=clip,count=end-start;
    size(asset.width,asset.height);
    if (asset.width*asset.height*count>budget) throw new RangeError('Raster clip exceeds its time sampling budget');
    const value=Array.from({length:count},(_,i)=>asset.composite(num(I.seconds(i,fps)),{tag,layers}));
    return {value,fps,times:value.map((_,i)=>num(I.seconds(i,fps))),loop};
  }

  function prepareTime(source,options={},cache) {
    const history = !Array.isArray(source) && source;
    const origin = history ? history.origin : 0;
    if (history) source = history.frames;
    const {fps=history?.fps ?? 12,times=history?.times,mode='offset',scale=1,bias=0,
      interpolation='linear',playback='hold',channel=0,duration}=options;
    if (!bounded(origin) || !Array.isArray(source) || !int(source.length,1,512) || !finite(fps) || fps<=0 || fps>4096 ||
        !['offset','absolute'].includes(mode) || !bounded(scale) || !bounded(bias) ||
        !['hold','loop','pingpong'].includes(playback) || !['step','nearest','linear'].includes(interpolation))
      throw new RangeError('Invalid raster frame list or time remap options');
    const {width,height} = source[0] ?? {};
    size(width,height);
    if (width*height*source.length>budget || !Array.from(source).every(frame=>frame?.width===width && frame?.height===height))
      throw new RangeError('Time remap needs equal frame dimensions within its pixel budget');
    const keys=times ?? source.map((_,i)=>num(I.seconds(i,fps))), count=source.length;
    if (!Array.isArray(keys) || keys.length!==count || keys[0]!==0 ||
        !Array.from(keys).every((t,i)=>bounded(t) && (!i || t>keys[i-1])))
      throw new RangeError('Raster frame times must increase from zero');
    const last=keys[count-1], loop=duration ?? num(I.duration(last,fps));
    if (!bounded(loop) || loop<=last) throw new RangeError('Loop duration must exceed the last frame time');
    const inputs=source.map(frame=>{
      if (cache?.has(frame)) return cache.get(frame);
      const read=sampler(frame,options);
      cache?.set(frame,read);
      return read;
    });
    function locate(t,out) {
      if (count===1) { out[0]=out[1]=out[2]=0; return; }
      t=num(I.playback(t,playback,last,loop));
      if (t>=last) {
        out[0]=count-1; out[1]=playback==='loop' ? 0 : count-1; out[2]=I.fraction(t,last,loop);
        return;
      }
      let first=0,high=count-1;
      while (high-first>1) {
        const middle=(first+high)>>1;
        if (keys[middle]<=t) first=middle;
        else high=middle;
      }
      out[0]=first; out[1]=high; out[2]=I.fraction(t,keys[first],keys[high]);
    }
    return (map,time=0,{mask,valid}={})=>{
      const {width:w,height:h,channels,data}=view(map);
      if (channel==='magnitude' && channels!==2) throw new RangeError('Motion magnitude needs a two-channel map');
      const read=channel==='magnitude' ? p=>num(I.magnitude(data[p*2],data[p*2+1])) :
        Number.isInteger(channel) && channel>=0 && channel<channels ? p=>data[p*channels+channel] : undefined;
      const selected=read ? null : load('KIT.procedural.raster.channel')(map,{channel}).data;
      const coverage=mask == null ? null : plane(mask,w,h,'Time map mask');
      const validity=valid == null ? null : plane(valid,w,h,'Time map validity');
      if (!bounded(time)) throw new RangeError('Raster remap time must be finite');
      const rgba=new Uint8Array(w*h*4), at=new Float64Array(3);
      const a=new Float64Array(4),b=new Float64Array(4),out=new Float64Array(4);
      const present=I.present(time,origin);
      for (let y=0,p=0;y<h;y++) for (let x=0;x<w;x++,p++) {
        const t=num(I.target(present,mode==='offset',bias,read?read(p):selected[p],scale,coverage?.[p]??255,!validity||!!validity[p]));
        if (!bounded(t)) throw new RangeError('Pixel time map produced an out-of-range time');
        locate(t,at);
        const [first,second,fraction]=at, u=center(x,w),v=center(y,h);
        if (interpolation==='linear' && fraction && first!==second) {
          inputs[first](u,v,a); inputs[second](u,v,b); for(let c=0;c<4;c++)out[c]=I.mix(a[c],b[c],fraction);
        } else inputs[interpolation==='nearest' && fraction>=.5 ? second : first](u,v,out);
        paint(rgba,p*4,out);
      }
      return raster(w,h,4,rgba);
    };
  }

  function timeRemap(source,map,options={}) {
    return prepareTime(source,options)(map,options.time ?? 0,options);
  }

  function instantiate(){
        let prepared,priorSource,priorOptions,cache;
        return ({frames,history,map,mask,valid,options},{time})=>{
          if (history!=null && frames.length) throw new TypeError('Time remap needs frames or bank history');
          const source=history ?? frames;
          if (!prepared || priorSource!==source || priorOptions!==options) {
            if (priorOptions!==options) cache=new WeakMap();
            // Bank snapshots share immutable frames as the window advances.
            prepared=prepareTime(source,options,history!=null && Object.isFrozen(history) ? cache : undefined);
            priorSource=source; priorOptions=options;
          }
          return {value:prepared(map,time,{mask,valid})};
        };
      }
  const prefix='KIT.procedural.rasterWarp.';
  provide(prefix+'timeRemap',timeRemap);
  provide(prefix+'operations.warp%2EtimeRemap.instantiate',instantiate);
  provide(prefix+'frames',frames,{partial:true});
  provide(prefix+'operations.warp%2Eframes.run',({source,options})=>frames(source,options),{partial:true});
}
