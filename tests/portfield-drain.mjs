import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as drain} from '../build/portfield/drain.mjs';
import {functions as network} from '../build/portfield/network.mjs';
import {installDrain} from '../web/portfield-drain.mjs';
const ref=original.KIT.procedural.hydrology.analyze;
const {near,report}=suite('portfield-drain');
let analyze;
installDrain({ink:k=>({portfield_drain:drain,portfield_network:network})[k],
  load:path=>path.split('.').reduce((v,k)=>v[k],original),provide:(k,f)=>{analyze=f;}});
const bounds={min:[-2,-1,-2],max:[3,4,3]};
for(const height of [()=>1,(x,z)=>x*x+z*z,(x,z)=>Math.sin(x*3.2)*Math.cos(z*1.9)-.21*x,(x,z)=>x+z*.4])
  for(const distributed of [false,true]){
    const opts={bounds,distributed,cell:distributed?.5:.4,channelArea:.4,origin:[.1,0],
      rain:(x,z)=>Math.abs(x+.25*z),lakeAt:(x,z)=>x*x+z*z<.8?{id:'lake',level:.5}:null};
    const a=ref(height,opts),b=analyze(height,opts);
    for(const key of ['grid','fields','lakes','nodes','catchments','distributed'])near(a[key],b[key],key);
    const reaches=t=>t.reaches.map(({route,...rest})=>({...rest,points:route.points}));
    near(reaches(a),reaches(b),'reaches');
    for(const p of [[0,0],[1,1.21],[-1,-1],[2.5,3],[100,100]]){
      near(a.sample(...p),b.sample(...p));near(a.wetness(...p),b.wetness(...p));
    }
  }
for(const opts of [{cell:0},{maxCells:4},{lakeAt:()=>({id:''})},{rain:()=>-1}]){
  const params={bounds,...opts};
  assert.throws(()=>ref(()=>0,params),e=>{assert.throws(()=>analyze(()=>0,params),{message:e.message});return true;});
}
report();
