import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/build.mjs';
import {installBuild} from '../web/portsky-build.mjs';

let allowDrawing=false;
const ref=original.KIT.diorama,api={},prefix='KIT.diorama.';
const load=path=>path.split('.').reduce((obj,k)=>obj[k],original);
const {near,report}=suite('Diorama assembly');
installBuild({ink:name=>{assert.equal(name,'portsky_build');return I;},
  original:path=>{assert.ok([prefix+'scene',prefix+'check'].includes(path)||allowDrawing&&path===prefix+'build',path);return load(path);},
  load:path=>api[path.slice(prefix.length)]&&path.startsWith(prefix)?api[path.slice(prefix.length)]:load(path),
  provide(path,fn,{partial}){
    assert.ok(partial);
    assert.equal(fn.length,load(path).length,path);
    api[path.slice(prefix.length)]=fn;
  }});
assert.equal(Object.keys(api).length,10);
const ball={id:'a',kind:'ball',at:[0,1,0],r:.36,res:.18};
const box={id:'b',kind:'box',half:[.3,.2,.3],round:.05,at:[1,2,0],mat:'dark',res:.18};
const spec={id:'probe',seed:32,solids:[ball,box]};
for(const s of [spec,{...spec,id:'Bad ID',solids:[ball,ball,{kind:'bal'},{kind:'ground',rad:60}]},
  {id:'test',solids:[{kind:'ball',r:'bad',res:.01,mat:'stine'},{kind:'box',at:[2,3],half:0}]},
  {id:'empty',solids:[]}])assert.deepEqual(api.check(s),ref.check(s));
for(const style of [{},{style:'moss'},{style:{extends:'slate',amb:.1,sky:.2},light:{amb:0,sun:[1,1,0]}}])
  assert.deepEqual(api.assemblyLighting(style),ref.assemblyLighting(style));
for(const transform of [undefined,{rotation:[0,.2,.5]},{translation:[0,.1,.1],rotation:[.1,.3,.1],scale:.98}]){
  const s={transform,surfaceState:{charts:{patch:{origin:[0,0,0],u:[1,0,0],v:[0,1,0],depth:1}}}};
  const frame=original.makeBuilder(1,ref.styles.slate.palette).frame;
  if(transform?.translation)s.restAffine={position:[.1,.2,.3],matrix:[1,.1,0,0,.9,0,0,0,1]};
  const a=api.surfaceChart(s,frame),b=ref.surfaceChart(s,frame);
  for(const p of [[.25,.5,.1],[0,0,0],[1,1,2]]){
    const n=[0,0,1];
    near(b(p,n),a(p,n),'chart',0);
    near(b.inspect('patch',p,n),a.inspect('patch',p,n),'inspect',0);
  }
}
function sameError(call){
  let expected;
  try{call(ref);}catch(e){expected=e;}
  assert.ok(expected);
  assert.throws(()=>call(api),e=>{
    assert.deepEqual(e.problems,expected.problems);
    assert.equal(e.message,expected.message);
    assert.equal(e.name,expected.name);
    return true;
  });
}
sameError(d=>d.build({...spec,solids:[{...ball,r:-1,mat:'nonexistent'}]}));
sameError(d=>d.sculptRestTrace(spec,'missing'));
const transformed={...spec,solids:[{...ball,transform:{translation:[1,2,3],scale:.8,rotation:[.3,0,.5]}},box]};
assert.deepEqual(api.solidBounds(transformed,['a','b']),ref.solidBounds(transformed,['a','b']));
for(const ids of [[],['a'],['a','b','c']])
  assert.deepEqual(api.solidBounds(spec,ids),ref.solidBounds(spec,ids));
assert.deepEqual(api.paintingPlacements(spec),ref.paintingPlacements(spec));
for(const measureBounds of [true,false])for(const {id,at} of spec.solids){
  const get=d=>d.sculptRestTrace(spec,id,undefined,{measureBounds});
  const a=get(api),b=get(ref);
  assert.deepEqual(Object.keys(a),Object.keys(b));
  assert.deepEqual(a.memberBumpPhases,b.memberBumpPhases);
  assert.deepEqual(a.materialAt(at,[0,1,0]),b.materialAt(at,[0,1,0]));
  for(const p of [at,[0,0,0],[1,1,1]])near(b.distance(b.output,p),a.distance(a.output,p),'trace',0);
}
for(const name of ['brushField','sculptFieldReceivers']){
  const a=api[name](spec),b=ref[name](spec);
  assert.deepEqual(a.frames,b.frames);
  const f=a.field??a,g=b.field??b;
  assert.deepEqual(Object.keys(f),Object.keys(g));
  for(const k of Object.keys(g))if(typeof g[k]==='number')near(g[k],f[k],k,0);
}
function world(a,b){
  assert.deepEqual(Object.keys(a),Object.keys(b));
  for(const k of Object.keys(b)){
    if(ArrayBuffer.isView(b[k])||typeof b[k]==='number'||['cam','spec','qualityParticleRanges'].includes(k))
      assert.deepEqual(a[k],b[k],k+' '+JSON.stringify(b.spec.effects??b.spec.motion??'static'));
  }
  if(b.lab){
    assert.deepEqual(a.lab.joints,b.lab.joints);
    assert.deepEqual(a.lab.parts,b.lab.parts);
    function frames(w){
      // The stage RNG is shared by both reference objects. Replay each run from the same seed.
      original.KIT.seed(0x9e3779b9 ^ w.count);
      return [0,.1,.23,.51,1.2].map(t=>{
        w.anim.update(.1,t);
        return [w.lab.rig.M?.slice(),...Object.values(w).filter(ArrayBuffer.isView).map(v=>v.slice())];
      });
    }
    assert.deepEqual(frames(a),frames(b));
  }
}
for(const s of [spec,{...spec,solids:[
  {...ball,transform:{translation:[2,-1,0],scale:.8,rotation:[.1,0,.2]}},box
]}, {...spec,solids:[
  {kind:'ground',rad:1,res:.2},{...ball,kind:'rock'},{kind:'torus',id:'ring',at:[0,2,0],R:.4,r:.12,res:.15},
  {kind:'tube',pts:[[1,2,1],[1,2,2]],r:[.2,.1],res:.16},{kind:'lathe',at:[1,1,1],h:.6,r:.2,res:.15},
  {kind:'regular',shape:'d6',at:[-1,1,1],r:.3,res:.16}
]}, {...spec,solids:[{...box,part:'top'},ball,{...ball,id:'c',part:'base'}],
  parts:{top:{parent:'base'}},motion:['turn','spin','bob','squash'].map((op,i)=>({do:op,part:i===0?'top':'base'}))},
  {...spec,effects:[{do:'dust',at:[0,1,0],every:.2,n:2},{do:'rain',box:[[-1,0,-1],[1,2,1]],rate:13}],spare:32}]){
  const logs=[[],[]];
  function build(d,log){
    return d.build(s,{makeBuilder(...args){log.push('builder');return original.makeBuilder(...args);},
      makeSculpt(...args){
        log.push('sculpt');
        const S=original.makeSculpt(...args);
        for(const key of ['ball','box','bake']){
          const fn=S[key];
          S[key]=function(...args){log.push(key);return fn.apply(this,args);};
        }
        return S;
      }});
  }
  const b=build(ref,logs[0]),a=build(api,logs[1]);
  assert.deepEqual(logs[1],logs[0]);
  world(a,b);
}
const a=api.scene(spec),b=ref.scene(spec);
assert.deepEqual(Object.keys(a),Object.keys(b));
world(a.build(2),b.build(2));
for(const s of [spec,{...spec,solids:[{...ball,part:'arm'}],motion:[{part:'arm',do:'spin'}]}]){
  const model=d=>d.scene(s).model(2,{resolution:.19,fps:4,duration:.5});
  const read=d=>JSON.parse(JSON.stringify(model(d),(_,v)=>typeof v==='function'?'callback/'+v.length:v));
  near(read(ref),read(api),'mesh',0);
}
sameError(d=>d.scene({...spec,solids:[{kind:'ground'}]}).model(1));
const aa=a.authoring(7),bb=b.authoring(7);
assert.deepEqual(aa.document.snapshot(),bb.document.snapshot());
world(aa.realize().world,bb.realize().world);
sameError(d=>d.scene(spec).build(0,{snapshot:{...bb.document.snapshot(),id:'elsewhere'}}));
allowDrawing=true;
const drawing={...spec,solids:[ball,{kind:'stroke',id:'pen',width:.5},box]};
const edit=d=>d.scene(drawing).authoring(7);
const x=edit(api),y=edit(ref);
assert.deepEqual(x.document.snapshot(),y.document.snapshot());
assert.deepEqual(x.realize().checks,y.realize().checks);
const snapshot=x.document.snapshot();
const replacement=structuredClone(snapshot);
replacement.entities.pen.type='fill';
replacement.entities.extra={...replacement.entities.pen,id:'extra'};
assert.deepEqual(x.realize(replacement).checks,y.realize(replacement).checks);
const invalid=structuredClone(snapshot);
invalid.entities.pen.type='ball';
sameError(d=>d.scene(drawing).authoring(3,{snapshot:invalid}));
allowDrawing=false;
sameError(d=>d.build(spec,{makeBuilder(){throw Error('builder failure');}}));
sameError(d=>d.brushField(spec,{makeSculpt(){throw Error('sculpt failure');}}));
assert.deepEqual(I.snapshot([0,3,1,2,2,0],3),[0,7,6,5,8]);
report();
