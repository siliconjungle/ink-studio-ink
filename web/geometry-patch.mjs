import {point} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const pair=v=>[numberValue(v.u),numberValue(v.v)];
const limits=w=>[w.x0,w.x1,w.y0,w.y1].map(numberValue);
const axis=a=>Array.isArray(a)&&a.length===2&&a.every(Number.isFinite)&&a[0]<a[1];
const positive=v=>Number.isSafeInteger(v)&&v>0;

export function patchSampling(I){
  function hash(text,seed){
    let state=seed===undefined?2166136261:seed>>>0;
    const units=[];
    for(let i=0;i<text.length;i++){
      units.push(text.charCodeAt(i));
      if(units.length===4096){
        state=I.hash(units,state);
        units.length=0;
      }
    }
    return units.length?I.hash(units,state):state;
  }
  const hash01=(text,seed)=>I.hash01(hash(text,seed));

  function samplePatch(spec,emit){
    const {u=[0,1],v=[0,1],steps=[1,1],spacing,jitter=0,seed=0,curvature=0,
      sample,accept=()=>true,maxDepth=24,maxSamples=1000000}=spec||{};
    if(!axis(u)||!axis(v)||!Array.isArray(steps)||steps.length!==2||!steps.every(n=>positive(n)&&n<=4096)||
      !Number.isFinite(spacing)||spacing<=0||!Number.isFinite(jitter)||jitter<0||jitter>1||
      !Number.isSafeInteger(seed)||!Number.isFinite(curvature)||curvature<0||curvature>100||
      typeof sample!=='function'||typeof accept!=='function'||typeof emit!=='function'||
      !positive(maxDepth)||maxDepth>30||!positive(maxSamples))throw Error('Invalid parametric sample patch');
    let count=0,visits=0;
    function read(x,y){
      const p=sample(x,y);
      if(!Array.isArray(p)||p.length!==3||!p.every(Number.isFinite))
        throw Error('Parametric samples must be finite 3D points');
      return p;
    }
    function visit(window,corners,depth){
      if(++visits>maxSamples*8)throw Error('Parametric sampling work budget exceeded');
      const taps=I.probes(window);
      const points=corners.concat(taps.map(v=>read(...pair(v))));
      const result=I.decide(window,points.map(point),spacing,curvature,depth,maxDepth);
      if(result.blocked)throw Error('Parametric sampling cannot meet spacing within its depth budget');
      if(result.children.length){
        for(const child of result.children)visit(child.window,child.ids.map(i=>points[i]),depth+1);
        return;
      }
      const uv=jitter?I.jitter(window,jitter,hash(JSON.stringify(limits(window)),seed)):taps[4];
      const [x,y]=pair(uv);
      if(accept(x,y)){
        if(count>=maxSamples)throw Error('Parametric sample budget exceeded');
        emit(jitter?read(x,y):points[8],x,y);
        count++;
      }
    }
    for(let i=0;i<steps[0];i++)for(let j=0;j<steps[1];j++){
      const window=I.cell({x0:u[0],x1:u[1],y0:v[0],y1:v[1]},i,j,steps[0],steps[1]);
      const [a,b,c,d]=limits(window);
      visit(window,[read(a,c),read(b,c),read(b,d),read(a,d)],0);
    }
    return count;
  }
  return {hash,hash01,samplePatch};
}
