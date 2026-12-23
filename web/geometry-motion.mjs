import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const uv=a=>({x:a[0],y:a[1]});
const pair=a=>[a.x,a.y];
const bounded=(n,a,b)=>Number.isFinite(n)&&n>=a&&n<=b;
const valid=(p,n)=>Array.isArray(p)&&p.length===n&&p.every(v=>bounded(v,-1e7,1e7));

export function periodicCoordinates(I){
  function loop(spans){
    if(!Array.isArray(spans)||!spans.length)throw Error('A periodic loop needs ordered keyed spans');
    const fail=()=>{throw Error('Loop spans need unique keys and positive finite lengths');};
    const keys=[],lengths=[],lookup=new Map();
    for(const span of spans){
      const {key,length}=span||{};
      if(typeof key!=='string'||!key||lookup.has(key)||!Number.isFinite(length)||length<=0)fail();
      lookup.set(key,keys.length);
      keys.push(key);lengths.push(length);
    }
    const table=I.loop(lengths);
    if(!table.valid)fail();
    function locate(station){
      if(!Number.isFinite(station))throw Error('Loop station must be finite');
      const {index,fraction}=I.locate(table,lengths,station);
      return {key:keys[index],fraction};
    }
    function station(key,fraction){
      const i=lookup.get(key);
      const value=i!==undefined&&Number.isFinite(fraction)?I.station(table.starts[i],lengths[i],fraction):NaN;
      if(!Number.isFinite(value))throw Error('Loop station needs a known span and a finite fraction');
      return value;
    }
    return Object.freeze({length:table.length,locate,station});
  }
  return {
    wrap:(value,period=1)=>numberValue(I.wrap(value,period)),
    delta:(value,origin,period=1)=>numberValue(I.delta(value,origin,period)),
    unwrap:(values,period=1)=>I.unwrap(Array.from(values),period).map(numberValue),loop
  };
}

export function surfaceMotion(I,V,data,joins){
  function loopTrajectory(input,{period=1,tension=0}={}){
    if(!Array.isArray(input)||!bounded(input.length,2,2048)||!bounded(period,1e-5,1e6)||!bounded(tension,0,1))
      throw Error('Loop trajectories need a bounded periodic sequence');
    const knots=input.map((raw,i)=>{
      const {point:p,at=i/input.length,velocity}=Array.isArray(raw)?{point:raw}:raw??{};
      if(!valid(p,3)||!bounded(at,0,1)||at===1||velocity!==undefined&&!valid(velocity,3))
        throw Error('Loop knots need a phase below one and a finite position');
      return {at,p:point(p),provided:velocity!==undefined,velocity:point(velocity||[0,0,0])};
    });
    if(knots[0].at!==0||knots.some((k,i)=>i&&k.at-knots[i-1].at<1e-10)||1-knots.at(-1).at<1e-10)
      throw Error('Loop phases must increase from zero with positive seam spacing');
    const rows=I.knots(knots,period,tension);
    const points=rows.map(v=>({at:v.at,point:xyz(v.p),velocity:xyz(v.velocity)}));
    function sample(time){
      if(!Number.isFinite(time))throw Error('Loop sample time must be finite');
      const result=I.trajectory(rows,time,period);
      return {...result,point:xyz(result.point),velocity:xyz(result.velocity)};
    }
    return data.freeze({period,points,sample});
  }

  function surfaceAdvection(carrier,input,{
    velocity,time=0,step=.05,epsilon=.0025,min=[0,0],max=[1,1],wrap,boundary='clamp',maxUpdates=180000
  }={}){
    if(!(typeof carrier==='function'||typeof carrier?.sample==='function')||!Array.isArray(input)||input.length>18000||
      typeof velocity!=='function'||!bounded(time,-1e8,1e8)||!bounded(step,1e-5,5)||!bounded(epsilon,1e-7,.1)||
      !valid(min,2)||!valid(max,2)||min.some((v,i)=>max[i]-v<1e-7)||
      wrap!==undefined&&(!Array.isArray(wrap)||wrap.length!==2||!wrap.every(v=>typeof v==='boolean'))||
      !['clamp','stop'].includes(boundary)||!Number.isSafeInteger(maxUpdates)||!bounded(maxUpdates,1,3000000))
      throw Error('Surface advection needs a chart, bounded UV domain and velocity field');
    const ids=new Set(),lo=min.slice(),hi=max.slice(),explicit=wrap?.slice(),started=time;
    const original=Array.from(input,(raw,i)=>{
      const {id=String(i),uv, data:payload={}}=Array.isArray(raw)?{uv:raw}:raw??{};
      if(typeof id!=='string'||!id||id.length>240||ids.has(id)||!valid(uv,2)||uv.some((v,i)=>!bounded(v,lo[i],hi[i])))
        throw Error('Surface seeds need unique IDs and UV coordinates inside the chart');
      ids.add(id);
      return {id,uv:uv.slice(),data:data.freeze(data.clone(payload)),active:true};
    });
    let state=original;
    function chartAt(t){
      const chart=typeof carrier==='function'?carrier(t):carrier;
      if(typeof chart?.sample!=='function')throw Error('Surface carrier returned no chart');
      const topology=joins.has(chart.topology)?chart.topology:null;
      const flags=topology?[topology.periodicU,topology.periodicV]:[!!chart.periodicU,!!chart.periodicV];
      if(topology&&(lo.some((v,i)=>v!==0||hi[i]!==1)||explicit?.some((v,i)=>v&&!flags[i])))
        throw Error('Lifted surface charts need their unit domain and can only wrap joined axes');
      const [u,v]=explicit??flags;
      return {chart,topology,domain:{lo:uv(lo),hi:uv(hi),u,v,lift:!!topology}};
    }
    function frame({chart,topology,domain},at,t,derivatives){
      const lift=pair(I.normalize(uv(at),domain)),source=chart.sample(lift,t);
      if(!valid(source?.p,3)||!valid(source?.n,3)||V.len(source.n)<1e-10)
        throw Error('Surface charts must return a finite position and normal');
      const axes=I.axes(point(source.n),valid(source.tangent,3)?[point(source.tangent)]:[]);
      const result={position:source.p.slice(),normal:xyz(axes.normal)};
      if(topology)Object.assign(result,topology.canonical(lift),{lift});
      if(!derivatives)return {...result,tangent:xyz(axes.tangent),bitangent:xyz(axes.bitangent)};
      function partial(value,u){
        if(valid(value,3))return value;
        const diff=I.difference(uv(at),domain,u,epsilon);
        const a=chart.sample(pair(diff.a),t)?.p,b=chart.sample(pair(diff.b),t)?.p;
        if(!valid(a,3)||!valid(b,3))throw Error('Surface finite differences must return finite positions');
        return xyz(I.derivative(point(a),point(b),diff.span));
      }
      return {...result,du:partial(source.du,true),dv:partial(source.dv,false)};
    }
    function speed(chart,at,t,p){
      const f=frame(chart,at,t,true);
      const v=velocity(...f.position,t,{uv:f.uv??at.slice(),normal:f.normal,id:p.id,data:p.data,
        ...(chart.topology&&{lift:f.lift,orientation:f.orientation,du:f.du.slice(),dv:f.dv.slice()})});
      if(!valid(v,3))throw Error('Surface velocities must be finite XYZ');
      return I.speed(point(f.du),point(f.dv),point(v));
    }
    function resolve(t,particles){
      const chart=chartAt(t);
      return data.freeze({time:t,particles:particles.map(p=>({...p,uv:p.uv.slice(),...frame(chart,p.uv,t,false)}))});
    }
    function snapshot(){return resolve(time,state);}
    function advance(duration){
      if(!bounded(duration,0,60))throw Error('Surface advection needs a nonnegative bounded duration');
      if(!duration)return snapshot();
      const n=Math.ceil(duration/step),h=duration/n;
      if(n*state.length>maxUpdates||n>60000)throw Error('Surface advection exceeds its step budget');
      let draft=state;
      for(let j=0;j<n;j++){
        const t=time+j*h,a=chartAt(t),b=chartAt(t+h/2),c=chartAt(t+h);
        draft=draft.map(p=>{
          if(!p.active)return p;
          const v=speed(a,p.uv,t,p),half=I.midpoint(uv(p.uv),v,b.domain,h);
          const w=speed(b,pair(half),t+h/2,p);
          const next=I.advance(uv(p.uv),w,c.domain,h,boundary==='stop');
          return {...p,uv:pair(next.uv),active:next.active};
        });
      }
      // Defer the commit until the final host callback also succeeded.
      const output=resolve(time+duration,draft);
      state=draft;time+=duration;
      return output;
    }
    return Object.freeze({advance,snapshot,reset(){state=original.slice();time=started;return snapshot();}});
  }
  return {loopTrajectory,surfaceAdvection};
}
