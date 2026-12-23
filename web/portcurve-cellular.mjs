import {numberValue as num} from './numeric-values.mjs';

const check=(ok,msg)=>{if(!ok)throw new RangeError('Continuous cellular: '+msg);};
const positive=x=>Number.isFinite(x)&&x>0;
const unit=x=>Number.isFinite(x)&&x>=0&&x<=1;
const name=s=>typeof s==='string'&&/^[a-zA-Z][\w-]{0,47}$/.test(s);
const freeze=Object.freeze;

export function installCellular(I,provide,original){
  // The reference simulations recognize kernels and reversible rules by identity.
  // Let their constructors validate, normalize and register the computed tables.
  const register=(path,fn)=>provide('KIT.cellular.'+path,fn,{partial:true});
  const margolus=table=>original('KIT.cellular.rules.margolus')(table);
  register('rules.blockRotate',function blockRotate(turns=1){
    if(!Number.isSafeInteger(turns)||turns<1||turns>3)
      throw new RangeError('Block rotation needs 1–3 clockwise quarter turns');
    return margolus(Array.from({length:16},(_,i)=>I.rotateBlock(i,turns)));
  });
  register('rules.blockGas',function blockGas(){
    return margolus(Array.from({length:16},(_,i)=>I.gas(i)));
  });
  function kernel({taps,radius,weight,samples=1,normalize='sum'}={}){
    check(['sum','l1','none'].includes(normalize),'unknown kernel normalization');
    if(taps===undefined){
      check(positive(radius)&&radius<=64&&typeof weight==='function'&&Number.isSafeInteger(samples)&&samples>=1&&samples<=4,
        'sampled kernels need a radius up to 64, a weight function and 1–4 samples per axis');
      taps=[];
      const extent=Math.ceil(radius);
      for(let y=-extent;y<=extent;y++)for(let x=-extent;x<=extent;x++){
        let total=0;
        for(let j=0;j<samples;j++)for(let i=0;i<samples;i++){
          const dx=I.subpixel(x,i,samples),dy=I.subpixel(y,j,samples),d=I.radial(dx,dy);
          if(d>radius)continue;
          const value=weight(dx,dy,d/radius);
          check(Number.isFinite(value),'kernel weights must be finite');
          total=num(I.tap(total,value,samples));
        }
        if(total)taps.push([x,y,total]);
      }
    }
    return original('KIT.cellular.continuous.kernel')({taps,normalize});
  }
  register('continuous.kernel',kernel);
  function lenia({channel='life',field='potential',radius=13,peaks=[1],mu=.15,sigma=.016,dt=.1}={}){
    check(name(channel)&&name(field)&&channel!==field&&unit(mu)&&positive(sigma)&&sigma<=1&&positive(dt)&&dt<=1&&
      Array.isArray(peaks)&&peaks.length>=1&&peaks.length<=8&&Array.from(peaks).every(unit)&&peaks.some(positive),
      'invalid Lenia parameters');
    const shell=peaks.slice();
    const ring=kernel({radius,weight(x,y,r){
      const position=r*shell.length;
      return num(I.shell(position,shell[Math.floor(position)]??0));
    }});
    return freeze({channels:freeze([channel]),dt,neighborhoods:freeze({[field]:freeze({channel,kernel:ring})}),
      rule({state,fields,dt}){
        return {[channel]:num(I.lenia(state[channel],fields[field],mu,sigma,dt))};
      }});
  }
  function smoothLife({channel='life',inner='inside',outer='ring',radius=21,innerRadius=radius/3,
    birth=[.278,.365],survival=[.267,.445],alphaN=.028,alphaM=.147,mode='discrete',dt=mode==='rate'?.1:1}={}){
    check([channel,inner,outer].every(name)&&new Set([channel,inner,outer]).size===3&&positive(innerRadius)&&
      positive(radius)&&radius<=63.5&&innerRadius<radius&&[birth,survival].every(a=>
        Array.isArray(a)&&a.length===2&&Array.from(a).every(unit)&&a[0]<a[1])&&
      [alphaN,alphaM,dt].every(x=>positive(x)&&x<=1)&&['discrete','rate'].includes(mode),'invalid SmoothLife parameters');
    const [b0,b1]=birth,[s0,s1]=survival;
    const inside=kernel({radius:innerRadius+.5,weight:(x,y)=>I.coverage(innerRadius,I.radial(x,y))});
    const ring=kernel({radius:radius+.5,weight(x,y){
      const d=I.radial(x,y);
      return I.coverage(radius,d)-I.coverage(innerRadius,d);
    }});
    return freeze({channels:freeze([channel]),dt,neighborhoods:freeze({
      [inner]:freeze({channel,kernel:inside}),[outer]:freeze({channel,kernel:ring})}),
      rule({state,fields,dt}){
        const response=num(I.smoothLife(fields[inner],fields[outer],b0,b1,s0,s1,alphaN,alphaM));
        return {[channel]:mode==='discrete'?response:num(I.lifeRate(state[channel],dt,response))};
      }});
  }
  register('continuous.presets.lenia',lenia);
  register('continuous.presets.smoothLife',smoothLife);
}
