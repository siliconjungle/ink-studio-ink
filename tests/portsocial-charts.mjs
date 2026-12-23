import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/charts.mjs';
import {surfaceCharts} from '../web/portsocial-charts.mjs';
const K=original.KIT,R=K.world.surfaceState,P=surfaceCharts(I,K),s=suite('world surface charts');
const channels=K.procedural.surfaceState.channels();
const faces=['-x','+x','-y','+y','-z','+z'];
const shape={id:'box',half:[2,3,4],position:[1,2,3]};
const stamp={channel:'heat',brush:{kind:'rect',min:[0,0],max:[1,1]},value:123};
const spec={faces:{'+y':[stamp]},fresh:{material:'new',ramp:[2,255]}};
function same(label,a,b){
  assert.deepStrictEqual(b,a,label);
  s.near(a,b,label,0);
}
function compare(label,fn){
  const a=fn(R),b=fn(P);
  same(label,a,b);
  return b;
}
function error(label,fn){
  const result=compare(label,api=>{try{fn(api);}catch(e){return [e.name,e.message];}});
  assert.ok(result);
}
for(const face of [...faces,undefined,0,null,{},'Z','+X','-z '])compare('face',api=>api.isFace(face));
const palette=[[0,0,0],[233,192,140],[140,123,105]];
const base={r:[0,1],materialId:'wood'};
for(const axis of [0,1,2])for(const index of [0,1,2]){
  const {parent,child,charts}=compare('fragment',api=>{
    const charts={},parent=api.init(shape,spec,charts,channels);
    const fragment={...shape,id:'piece',half:shape.half.map((v,i)=>axis===i?v/3:v)};
    assert.equal(api.fragment(shape,fragment,axis,index,3,charts),fragment);
    const child=api.fragment(parent,fragment,axis,index,3,charts);
    assert.equal(child.surfaceState.fresh,parent.surfaceState.fresh);
    if(index!==1){
      const side=faces[axis*2+(index===2?1:0)];
      assert.equal(child.surfaceState.faces[side],parent.surfaceState.faces[side]);
    }
    return {parent,child,charts};
  });
  const state={bodies:{box:parent,piece:child},surfaceCharts:charts};
  compare('validate',api=>api.validate(state,channels));
  const args={body:'piece',face:faces[(axis*2+2)%6],stamp};
  compare('checkStamp',api=>api.checkStamp(args,channels));
  const {next}=compare('apply',api=>{
    const events=[];
    const next=api.apply(state,args,channels,{emit:(...event)=>events.push(event)});
    assert.equal(next.bodies.box,parent);
    assert.notEqual(next.bodies.piece,child);
    return {next,events};
  });
  const originalHit=R.sample(child,charts,channels,args.face,[.25,.5]);
  const edited=compare('edited',api=>api.sample(next.bodies.piece,next.surfaceCharts,channels,args.face,[.25,.5]));
  assert.equal(originalHit.chart,edited.chart);
  assert.equal(edited.values.heat,123);
  compare('prune',api=>{
    const kept={...next.surfaceCharts,orphan:{}};
    api.prune(kept,{piece:next.bodies.piece,empty:{}});
    assert.equal(Object.keys(kept).length,6);
    return kept;
  });
  for(const face of faces){
    const uv=[.31,.82];
    const sample=compare('sample',api=>api.sample(child,charts,channels,face,uv));
    assert.equal(sample.uv,uv);
  }
  compare('materialSampler',api=>{
    const material=api.materialSampler(child,{charts,channels},base,palette);
    return faces.map((_,i)=>material(...shape.position,...shape.position.map((v,j)=>j===Math.floor(i/2)?(i%2?1:-1):0)));
  });
}
for(const rotation of [undefined,K.M.rot([0,0,1],1.25)])for(const axis of [-1,0,1,2]){
  const bend=axis<0?null:{axis,offsets:[[0,0,0],[1,2,0],[0,4,1],[1,2,3]]};
  const body={...shape,rotation,bend};
  const a=R.frame(body),b=P.frame(body);
  for(let i=0;i<80;i++){
    const p=[Math.sin(i),Math.cos(i),i/4-9];
    const n=i%3===0?null:i%3===1?[0,0,0]:[1,Math.sin(i),-1];
    const chosen=i%7===0?faces[i%6]:undefined;
    same('frame',a(p,n,chosen),b(p,n,chosen));
  }
}
const charts={},body=R.init(shape,spec,charts,channels),saved={...body.surfaceState,charts};
compare('captured',api=>api.captured(saved,{...shape,at:shape.position}));
for(const override of [false,true])compare('bindCaptured',api=>{
  const capture=api.captured(saved,{...shape,at:shape.position});
  const rest=override?Object.assign(()=>({edited:true}),{maskNames:['a'],hasOpacity:true}):null;
  const {surfaceState:surface}=api.bindCaptured(base,capture,palette,rest);
  const hit=surface.locate([1,5,3],[0,1,0]);
  return override?[hit,surface.maskNames,surface.hasOpacity]:[hit,surface.apply(base,{...hit,fresh:true},[1,5,3])];
});
compare('absent',api=>[api.materialSampler(shape,null,base,palette),api.sample(shape,{},channels,'+x',[])]);
for(const fresh of [{material:'  '},{ramp:[]},{ramp:[0.5]},{ramp:[256]}])error('bad style',api=>api.init(shape,{fresh},{},channels));
error('bad stamp',api=>api.checkStamp({body:'box',face:'+x',stamp:{...stamp,window:{}}},channels));
error('bad chart',api=>api.validate({bodies:{box:body},surfaceCharts:{}},channels));
error('bad capture',api=>api.captured({...saved,charts:{...charts,x:{}}},shape));
error('bad edit',api=>api.apply({bodies:{}},{body:'missing'},channels,{}));
compare('nested fragments and collisions',api=>{
  const charts={'box/+x':{},'box/+x~1':{}};
  const parent=api.init(shape,spec,charts,channels);
  assert.equal(parent.surfaceState.faces['+x'].chart,'box/+x~2');
  const left=api.fragment(parent,{...shape,id:'left'},0,0,3,charts);
  const small=api.fragment(left,{...shape,id:'small'},0,1,3,charts);
  const edge=api.fragment(small,{...shape,id:'edge'},1,1,2,charts);
  api.prune(charts,{edge});
  const sample=api.sample(edge,charts,channels,'+z',[.27,.81]);
  return {edge,charts,sample};
});
compare('first stamp',api=>{
  const state={bodies:{box:shape}},events=[];
  const next=api.apply(state,{body:'box',face:'+z',stamp},channels,{emit:(...args)=>events.push(args)});
  return {next,events};
});
compare('position and rotation lifetime',api=>{
  const moving={...shape,rotation:K.M.id()},locate=api.frame(moving);
  moving.rotation[0]=-1;
  moving.position=[4,5,6];
  return locate([1,2,3],new Float64Array([2,1,1]));
});
error('invalid chosen face',api=>api.frame(shape)([0,0,0],null,'+a'));
s.report();
