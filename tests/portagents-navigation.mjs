import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/navigation.mjs';
import {installNavigation} from '../web/portagents.mjs';

const A=original.KIT.world,B={}, {near,report}=suite('tiled navigation and destination caches');
let installed=false;
installNavigation({ink(name){assert.equal(name,'portagents_navigation');return I;},
  load(name){assert(installed);return name.split('.').reduce((a,b)=>a[b],original);},
  provide(path,fn,{partial}){
    const [,,group,key]=path.split('.');assert.equal(typeof A[group][key],'function');
    assert.equal(partial,key==='create');(B[group]??={})[key]=fn;
  }});
installed=true;
function compare(run){const a=run(A),b=run(B);near(a,b,'navigation',0);assert.deepEqual(b,a);}
function fail(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const ref={id:'area'};
for(const [before,after] of [[[],[]],[[ref],[ref]],[[ref,1,0,2],[ref,1,3,2]],[[ref],[{...ref}]],[[0,1,2],[0]]])
  compare(w=>w.navigationTiles.appended(before,after,(row,i,all)=>row&&[row,i,all.length]));
const bounds={min:[0,-1,0],max:[5,1,4]},start=[.25,0,.3],end=[4.92,0,3.73];
const options=(query,spec)=>({height:(x,z)=>query.slope*x,clearance:x=>query.blocked&&x>2&&x<3?0:1,
  minClearance:spec.radius,cost:(x,y,z)=>z>1&&z<3?.1:0,maxSlope:spec.maxSlope});
const query=(key,changes,slope=.03,blocked=false)=>({navigationSource:()=>({key,changes:()=>changes}),slope,blocked});
const region={axes:'xz',min:[1,0],max:[2,2]};
for(const tiles of [{},{flowFields:{}},{flowFields:{maxCells:1}},{maxVisits:2},{flowFields:{maxFields:1},maxTiles:4}]){
  compare(w=>{
    const api=w.navigationTiles.create({bounds,bed:'ground',cell:.5,tiles:{size:4,...tiles}},options);
    const q=query(1),view=api.bind(q),result=[];
    assert.equal(view,api.bind(q));assert(Object.isFrozen(view));
    for(const spec of [{},{strategy:'astar'},{radius:.31},{maxSlope:Infinity}]){
      const route=view.route(start,end,spec);
      result.push(route,view.report());
      if(route.points.length){
        const path=route.points;
        for(const cursor of [0,1,path.length-1]){
          result.push(view.valid(start,path,cursor,end,spec),view.safeEnd(start,path,cursor,spec),
            view.remainingCost(start,path,cursor,spec),view.valid(start,path,cursor,end,spec));
        }
      }
    }
    result.push(view.route(start,start),view.route([7,0,0],end),view.route(start,[.6,0,.7]));
    if(view.flow)result.push(view.flow(start,end),view.flow(start,start),view.flow([7,0,0],end),view.route(start,end,{strategy:'flow'}));
    for(const next of [query(2,[region]),query(3,null,.04,true),query(4,null,4)]){
      const frame=api.bind(next);
      result.push(frame.report(),frame.route(start,end),frame.report());
    }
    return result;
  });
}
compare(w=>{
  const api=w.navigationFlow.create({maxFields:1}),profile={},out=[];
  const map={profile,pad:.3,sampler:{pin:()=>0,edge:()=>1},near:()=>[0],node:()=>({p:[1,0,0]}),neighbors(){}};
  for(const trace of [true,false])out.push(api.sample(map,start,end,{direct:false,trace}),api.report([profile]));
  api.invalidate([profile],null);out.push(api.report([profile]));
  return out;
});
for(const run of [w=>w.navigationFlow.create({maxCells:0}),w=>w.navigationFlow.create({oops:true}),
  w=>w.navigationTiles.create({bounds,tiles:{size:1}},options),w=>w.navigationTiles.create({bounds,tiles:{},cell:0},options),
  w=>w.navigationTiles.create({bounds,tiles:{}},options).bind(query(1)).route(start,end,{strategy:'flow'})])
  compare(w=>fail(()=>run(w)));
report();
