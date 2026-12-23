// Pose tracks have a fixed three-channel schema. Preserve native trigonometric
// rounding at the signed angle boundary and logarithmic scale interpolation.
export function poseTrack(I,rows){
  const modes=['linear','smooth','step','step-start','in-sine','out-sine','in-out-sine'];
  const keys=rows.map(({time,ease,value})=>{
    if(!Number.isFinite(time)||time<0)throw Error('Each keyframe needs a nonnegative time and every channel');
    ease??='smooth';
    if(!modes.includes(ease)){
      if(!Array.isArray(ease)||ease.length!==4||!Array.from(ease).every((v,i)=>
        Number.isFinite(v)&&(i%2?I.within(v,-16,16):I.within(v,0,1))))throw Error('Unknown keyframe easing');
      ease=ease.slice();
    }
    return {time,ease,angle:value.angle,translate:value.translate.slice(),scale:value.scale};
  }).sort((a,b)=>a.time-b.time);
  const angle=a=>Math.atan2(Math.sin(a),Math.cos(a));
  let rotation=0;
  for(const [i,key] of keys.entries()){
    if(i&&keys[i-1].time===key.time)throw Error('Keyframe times must be unique');
    rotation+=angle(angle(key.angle)-rotation%(2*Math.PI));
    key.angle=rotation;
  }
  function eased(t,mode){
    if(Array.isArray(mode))return I.bezier(...mode,t);
    switch(mode){
      case 'smooth':return I.smoothKey(t);
      case 'step':return t===1?1:0;
      case 'step-start':return t===0?0:1;
      case 'in-sine':return 1-Math.cos(t*Math.PI/2);
      case 'out-sine':return Math.sin(t*Math.PI/2);
      case 'in-out-sine':return (1-Math.cos(Math.PI*t))/2;
      default:return t;
    }
  }
  return time=>{
    const t=Math.max(keys[0].time,Math.min(keys.at(-1).time,time));
    let lo=0,hi=keys.length-1;
    while(hi-lo>1){
      const mid=(lo+hi)>>1;
      if(keys[mid].time<=t)lo=mid;
      else hi=mid;
    }
    const a=keys[lo],b=keys[hi];
    const u=t===a.time?0:t===b.time?1:eased(I.progress(a.time,b.time,t),a.ease);
    const endpoint=u===0?a:u===1?b:null;
    return {
      angle:endpoint?endpoint.angle:I.blendKey(a.angle,b.angle,u),
      translate:a.translate.map((v,i)=>I.blendKey(v,b.translate[i],u)),
      scale:endpoint?endpoint.scale:Math.exp(I.blendKey(Math.log(a.scale),Math.log(b.scale),u))
    };
  };
}
