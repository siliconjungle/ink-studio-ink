// Validate the public union of named easings and four-number curves.
export function poseTrack(I,rows){
  const modes=['linear','smooth','step','step-start','in-sine','out-sine','in-out-sine'];
  const input=rows.map(({time,ease,value})=>{
    if(!Number.isFinite(time)||time<0)throw Error('Each keyframe needs a nonnegative time and every channel');
    ease??='smooth';
    if(!modes.includes(ease)){
      if(!Array.isArray(ease)||ease.length!==4||!Array.from(ease).every((v,i)=>
        Number.isFinite(v)&&(i%2?I.within(v,-16,16):I.within(v,0,1))))throw Error('Unknown keyframe easing');
      ease=ease.slice();
    }
    return {time,mode:Array.isArray(ease)?'bezier':ease,curve:Array.isArray(ease)?ease:[],
      angle:value.angle,x:value.translate[0],y:value.translate[1],scale:value.scale};
  });
  const keys=I.poseKeys(input,input[0]);
  if(!keys.length)throw Error('Keyframe times must be unique');
  return time=>{
    const {angle,x,y,scale}=I.poseAt(keys,keys[0],keys.length-1,time);
    return {angle,translate:[x,y],scale};
  };
}
