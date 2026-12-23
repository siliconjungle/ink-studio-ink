import {numberValue as num} from './numeric-values.mjs';

export function gait(I,K){
  function spring(initial=0){
    let value=initial,v=0;
    function step(target,dt,hz,damping=.75,limit=Infinity){
      [value,v]=I.spring(+value,v,+target,+dt,+hz,+damping,+limit).map(num);
      return value;
    }
    step.reset=x=>{value=x;v=0;};
    return step;
  }
  function curve(keys,{loop=false}={}){
    if(!Array.isArray(keys)||keys.length<2||keys.some((k,i)=>
      !Array.isArray(k)||!Number.isFinite(k[0])||!Number.isFinite(k[1])||
      (i>0&&k[0]<=keys[i-1][0])))throw new TypeError('Expected increasing [phase, value, easing?] keys');
    const start=keys[0][0],end=keys[keys.length-1][0];
    if(loop&&keys[0][1]!==keys[keys.length-1][1])throw new RangeError('Loop endpoints must match');
    // The authored key values remain editable after construction.
    return t=>num(I.curve(keys.map(([at,value,name,b])=>({
      at,value,ease:name?typeof name==='string'?name:'':'smooth',
      bezier:name==='bezier'&&b?Array.from({length:4},(_,i)=>+b[i]):[]
    })),!!loop,start,end,+t));
  }
  function stride(phase,length,duty,lift,curl=0){
    const r=I.stride(+phase,+length,+duty,+lift,+curl);
    return {z:num(r.z),height:num(r.height),swing:r.planted?null:num(r.swing),roll:num(r.roll)};
  }
  // The returned object aliases its arguments. Map the generated record's
  // field handles back to the caller's original values without coercion.
  function style(exaggeration,weight,elasticity,anticipation,followThrough,limits){
    const handles=K.style(0,1,2,3,4,5);
    return Object.fromEntries(Object.entries(handles).map(([name,i])=>[name,arguments[i]]));
  }
  return {spring,curve,stride,style,
    clamp:(x,a=0,b=1)=>num(K.clamp(+x,+a,+b)),
    smooth:x=>num(I.smooth(+x)),
    pulse:(t,start,peak,end)=>num(I.pulse(+t,+start,+peak,+end)),
    accent:(t,amount=.35,keys=1)=>num(K.accent(+t,+amount,+keys)),
    drop:(hip,ankle,span,maxDrop)=>num(K.drop(Array.from(hip,Number),Array.from(ankle,Number),+span,+maxDrop))
  };
}
