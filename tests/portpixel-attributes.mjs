import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_attributes} from '../build/portpixel/attributes.mjs';
import {functions as portpixel_relief} from '../build/portpixel/relief.mjs';
import {functions as portpixel_rows} from '../build/portpixel/rows.mjs';
import {functions as R} from '../build/portfield/raster.mjs';
import {functions as O} from '../build/portfield/ops.mjs';
import {raster} from '../web/portfield-raster.mjs';
import {installRelief} from '../web/portpixel-relief.mjs';
import {installAttributes} from '../web/portpixel-attributes.mjs';
const {near,report,random}=suite('tile attribute maps');
const api={},prefix='KIT.procedural.pixelEffects.',ref=original.KIT.procedural.pixelEffects;
const service=raster(R,O);
const studio={ink:k=>({portpixel_attributes,portpixel_relief,portpixel_rows})[k],
  load:p=>p.endsWith('.channel')?service.channel:p.split('.').reduce((o,k)=>o[k],original),
  provide:(path,fn)=>api[path.slice(prefix.length)]=fn};
installAttributes(studio,installRelief(studio));
const palette={palette:[0,'#fabc12',[.3,.5,.6],0xff3300],roles:{sun:1,wave:2}};
const mask={width:5,height:4,data:Uint8Array.from({length:20},()=>random()*255)};
const cells=[{cell:[1,1],attributes:{ink:'sun',paper:null,priority:5}},{cell:[0,0],attributes:{paper:3}}];
const writes=[{id:'base',rect:[-1,0,17,12],attributes:{ink:0,paper:2}},
  {id:'a',cells:[[1,1],[1,0]],attributes:{paper:'wave'},priority:5},
  {id:'b',mask,threshold:128,at:[3,3],attributes:{ink:null},priority:5}];
const source={width:11,height:9,channels:1,pivot:[2,3],data:Uint8Array.from({length:99},()=>random()>.4)};
function compare(opts,draw=writes,input=source){
  function run(compile){
    const a=compile(input,palette,opts);
    const b=a.paint([{cell:[0,0],attributes:null},{cell:[1,0],attributes:{ink:null}}]);
    return [a,b].map(s=>{
      const {value,inspect}=s.frame({writes:draw});
      const painted=inspect([1,1]).painted;
      assert.ok(Object.isFrozen(painted));
      assert.equal(painted,inspect([1,1]).painted);
      return [value,s.tileMap(),s.frame().value,inspect([1,1]),inspect([0,0]),inspect([1,0])];
    });
  }
  let a;
  try{a=run(ref.tileAttributes.compile);}catch(e){
    assert.throws(()=>run(api['tileAttributes.compile']),{name:e.name,message:e.message});return;
  }
  near(a,run(api['tileAttributes.compile']),'compile',0);
  const args={source:input,palette,options:opts,writes:draw};
  near(ref.operations['fx.tileAttributes'].run(args),api['operations.fx%2EtileAttributes.run'](args),'graph',0);
}
compare({cells,tileSize:[3,2]});
compare({},[]);
compare({tileSize:1,cells},writes,{width:105,height:81,channels:1,data:new Uint8Array(105*81)});
compare({tileSize:0});
compare({cells},[{rect:[1,2,0,1],attributes:{ink:null}}]);
compare({},[{cells:[[5,1]],attributes:{paper:'bad'}}]);
compare({},[{cells:[[0,1]],mask,attributes:{ink:0}}]);
report();
