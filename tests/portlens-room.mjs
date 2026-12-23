import assert from 'node:assert/strict';
import studio from 'ink-studio';
import {suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/room.mjs';
import {installRoom} from '../web/portlens.mjs';
const {near,report}=suite('Lighting room assets');
const source={studio,...studio.load()},load=p=>p.split('.').reduce((o,k)=>o[k],source);
let room;
installRoom({load,ink:k=>{assert.equal(k,'portlens_room');return I;},provide(path,fn,{partial}){
  assert.equal(path,'studio.createLightingRoom');assert(partial);room=fn;
}});
const images=source.KIT.procedural.graphImages;
function image(intent,channels,width=5,height=2){
  const data=Uint8Array.from({length:width*height*channels},(_,i)=>i*23);
  return images.declare({width,height,channels,data},{intent});
}
const baseColor=image('color',4,84,78);
const plan={format:'ink-studio/lighting-room',version:1,label:'Maps',source:{output:'material'},
  view:{width:160,height:120,textureSize:80}};
for(const values of [{source:baseColor},{roughness:image('data',1)},{baseColor,roughness:image('data',1),
  emission:image('color',3),metalness:image('mask',1),opacity:image('mask',1),normal:image('normal',3)}]){
  const project={async previewFrame(watches,run,options){
    assert.deepEqual(options,{encodeArtifacts:false});return {report:{passed:true},values};
  }};
  const config={...plan};
  if(!values.source){
    delete config.source;
    config.maps=Object.fromEntries(Object.keys(values).map(k=>[k,{output:k}]));
  }
  near(await studio.createLightingRoom(project,config),await room(project,config),'room',0);
}
for(const invalid of [null,{...plan,selected:'missing'},{...plan,carriers:['cube','cube']}]){
  const expected=await studio.createLightingRoom({},invalid).catch(e=>e);
  await assert.rejects(room({},invalid),{name:expected.name,message:expected.message});
}
report();
