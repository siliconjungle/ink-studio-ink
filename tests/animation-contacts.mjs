import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/contacts.mjs';
import {functions as raised} from '../build/animation/raised.mjs';
import {functions as S} from '../build/animation/contact_surfaces.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {contactSurfaces} from '../web/animation-contact-surfaces.mjs';
import {authoredContacts,inspectPoses} from '../web/animation-contacts.mjs';

const {near,report}=suite('Contact windows, moving sockets, grip offsets, handoff scrubbing and pose restoration');
const K=original.KIT,geometry=math(G),deform=deformation(D,geometry);
const load=path=>path.split('.').reduce((item,key)=>item[key],original);
const surfaces=contactSurfaces(S,deform,load);
const A=K.anim.contacts.create,B=authoredContacts(I,raised,surfaces,deform,geometry,load);
function actor(){
  const poses={body:[[0,0,0]],upper:[[0,.9,.1],'body'],fore:[[.5,1,.03],'upper'],
    hand:[[1,1,0],'fore'],other:[[-.5,1.1,.1],'body'],prop:[[0,.5,0]]};
  const count=Object.keys(poses).length,data=new Float32Array(count*16);
  const parts=Object.fromEntries(Object.entries(poses).map(([name,[pivot,parent]],i)=>{
    data.set(pivot,16*i);
    data[i*16+4]=data[i*16+5]=data[i*16+6]=.05;
    return [name,{ids:[i],pivot,parent,pieces:[pivot]}];
  }));
  return K.puppet({count,data},{parts}).solve();
}
const sample=t=>({body:{pos:[.12*t,0,.02],rot:[0,5*t,0]},hand:{rot:[0,10,-5*t]},
  other:{pos:[0,.1*t,0]},prop:{show:.5}});
const sockets={
  box:{point:[1.05,.85,-.25],normal:[.15,1,.05]},grip:{part:'hand',p:[1.1,1,0],rotation:[0,30,-15]},
  far:{part:'other',p:[-.5,1.2,.1],normal:[0,1,.15],tangent:[0,-.05,1]},wall:{point:[-.25,.8,.45]}
};
const captured={kind:'surface',hit:true,point:[1.2,.92,.3],normal:[.15,1,-.1]};
const holds=[
  {id:'grip',upper:'upper',lower:'fore',part:'hand',point:[1.1,1,0],target:captured,
    start:0,end:.45,fadeIn:.1,fadeOut:.15,weight:.75,align:true,assist:[{part:'body',maxDegrees:15}]},
  {id:'rest',part:'other',point:[-.5,1.2,.1],target:'wall',start:1,end:1.4,align:{normal:[0,1,0],weight:.5}},
  {id:'miss',part:'body',point:[0,0,0],target:{kind:'surface',hit:false},start:1.2,end:2.8},
  {id:'muted',part:'other',point:[-.5,1,.1],target:[.6,.4,0],enabled:false,start:.25,end:1}
];
const transfer={part:'prop',socket:'box',mount:{rotation:[0,15,0]},keys:[
  {id:'return',to:'box',time:2.2,mount:{position:[0,.12,0],rotation:[2,3,20]}},
  {id:'pick',to:'grip',time:.7,reach:{upper:'upper',lower:'fore',assist:[{part:'body',weight:.35}]}},
  {id:'pass',to:'far',time:1.5,settle:.32}
]};
const options={duration:3,height:1.8,sample,sockets,contacts:holds};
for(const prop of [undefined,transfer]){
  const left=actor(),right=actor(),a=A({...options,prop,puppet:left}),b=B({...options,prop,puppet:right});
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.contacts)&&Object.isFrozen(b.handoffs));
  near(a.contacts,b.contacts,'contact catalog');
  near(a.handoffs,b.handoffs,'transfers');
  for(const key of a.handoffs){
    const x=a.focus(key.id),y=b.focus(key.id);
    for(const field of ['start','end','duration','time','settleEnd','reachStart'])near(x[field],y[field],field);
    for(const t of [-3,0,1.5,2.2,5.1,x.start,x.reachStart,x.time,x.settleEnd,x.end]){
      near(x.phaseAt(t),y.phaseAt(t),'transfer phase');
      near(x.timeAt(t),y.timeAt(t),'wrapped focus');
    }
    assert.throws(()=>y.timeAt(NaN),TypeError);
  }
  assert.throws(()=>b.focus('missing'),/Unknown/);
  for(const t of [-1,0,.05,.1,.25,.31,.45,.52,.65,.7,.71,.85,1,1.25,1.5,1.52,2.5,2.2,2.25,3,1.9,.15,4]){
    const live=right.pose,frames=Object.values(right.parts).map(p=>p.frame);
    near(a.inspect(t),b.inspect(t),'preview '+t);
    assert.equal(right.pose,live);
    Object.values(right.parts).forEach((p,i)=>assert.equal(p.frame,frames[i]));
    near(a.pose(t),b.pose(t),'pose '+t);
    near(left.pose,right.pose,'solved '+t);
    const active=new Set(['rest','miss']);
    near(a.apply(t,{active}),b.apply(t,{active}),'selected '+t);
  }
  assert.throws(()=>b.pose(Infinity),TypeError);
  const previous=right.pose,frame=right.parts.body.frame;
  assert.throws(()=>inspectPoses(right,solve=>{solve(sample(.5));throw Error('probe');}),/probe/);
  assert.equal(right.pose,previous);
  assert.equal(right.parts.body.frame,frame);
}
for(const changed of [{height:0},{contacts:[{...holds[0],start:-1}]},{contacts:[holds[0],holds[0]]},
  {contacts:[{...holds[0],target:'grip'}]},{contacts:[{...holds[1],target:[0,0,1]}]},
  {sockets:{...sockets,bad:{p:[1,2,3],normal:[0,1,0],tangent:[0,1,0]}}},
  {prop:{...transfer,keys:[{id:'loop',time:.5,to:'box'}]}}]){
  let failure;
  try{A({...options,...changed,puppet:actor()});}catch(error){failure=error;}
  assert.ok(failure);
  assert.throws(()=>B({...options,...changed,puppet:actor()}),{name:failure.name,message:failure.message});
}
report();
