import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/spine.mjs';
import {spine} from '../web/animation-spine.mjs';

const {near,vec,report}=suite('Spine arcs, orthogonal frames, rings, segmentation and drive');
const ref=original.KIT.spine,port=spine(I);
function sample(s){
  const {n,L,SL,C,T,D,B,P,want}=s;
  return {n,L,SL,C,T,D,B,P,want};
}
function prepare(s){
  const order=[],names=['still'],rig={part:name=>names.push(name)-1,resolve:p=>p.override};
  const first=s.parts(rig,'leg:');
  const skin=s.skin({tube(p,r,a,mat,o){return {...o,p,r:[r(0),r(.5),r(1)],mat,a};}},'fur',{
    res:.35,tag:'back',off:.12,k:.88,where:(_,b)=>b<s.L*.99||s.n<9,keep:(_,a)=>a<1.8
  });
  for(const part of skin){
    const {spine,sample,...tube}=part;
    order.push(tube,rig.resolve(part));
    part.sample((...p)=>order.push([rig.resolve(part),s.cur.l,s.cur.a,...p]));
  }
  const id=rig.resolve({override:4});
  return {first,id,names,order,pending:s.pending,cur:s.cur};
}
function settle(s,base){
  const count=base.length/16;
  const rig={names:new Array(s.n+2),bid:new Uint16Array(count).fill(s.first),list:[]};
  rig.bid[2]=0;
  s.settle({rig,base,N:count});
  return {bid:rig.bid,list:rig.list};
}
for(let trial=0;trial<24;trial++){
  const ctrl=trial?Array.from({length:2+trial%6},()=>vec(3,1.4)):[[0,1,0],[0,3,0]];
  const n=2+trial,options=trial%3?{
    shape:p=>{for(let i=0;i<p.length;i++)p[i][1]+=.13*Math.sin(i*.18);},
    back:(l,c,t)=>[c[2]*.5,1+l*.01,t[0]*.2],rad:l=>.25+.08*Math.sin(l)
  }:{};
  const a=ref(ctrl,n,options),b=port(ctrl,n,options);
  near(sample(a),sample(b),'centreline');
  for(let j=0;j<ctrl.length+3;j++)near(a.lenAt(j),b.lenAt(j),'knot');
  near(prepare(a),prepare(b),'skin');
  const base=vec(16*80);
  near(settle(a,base),settle(b,base),'settle');
  for(let i=-1;i<n+2;i++){
    const t=(i+.42)*a.SL,fa=a.frame(t),fb=b.frame(t);
    near(fa,fb,'frame');
    near(a.at(fa,.9,t,.1),b.at(fb,.9,t,.1),'radial point');
  }
  for(let turn=0;turn<8;turn++){
    for(let i=0;i<=n;i++){
      const target=turn===0?[0,0,0]:vec(3,turn%2?.1:4);
      a.wish(i,...target);b.wish(i,...target);
    }
    const drive=s=>{
      const calls=[];
      const start=turn%2?n:0,end=turn%2?0:n;
      s.lay(start,end);
      s.lay(end,end);
      const last=s.drive({set(...args){calls.push(args);}},turn%3?{
        twist:i=>.1*i,squash:i=>.75+Math.sin(i+turn)*.23
      }:{});
      return {P:s.P,calls,last};
    };
    near(drive(a),drive(b),'lay and drive');
  }
}
report();
