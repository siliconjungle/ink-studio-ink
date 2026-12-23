import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const vector=value=>xyz(value).map(numberValue);
const selector=kind=>{
  const name=String(kind);
  if(Object.hasOwn(Object.prototype,name))throw TypeError('rows.map is not a function');
  return name;
};

export function actions(I,anim,load){
  const durations=load('KIT.acts.DUR');
  const poseAt=(sequence,progress)=>anim.solo({parts:[sequence[0][1]]},sequence,progress);
  const frames=(kind,d=1)=>I.frames(selector(kind),d).map(({at,x,y,sx,sy,r})=>
    ({at,x:numberValue(x),y,sx,sy,r:numberValue(r)}));
  function tracks(kind,options){
    const o=options||{},part=o.part||'body',dur=o.dur||durations[kind]||.6,keep=o.keep!==false;
    const {unit=1/180,d=1,gain=1}=o;
    const keys=I.tracks(selector(kind),d,dur,unit,point(o.along||[1,0,0]),keep,gain);
    return {
      [part+'.pos']:keys.map(k=>[numberValue(k.at),vector(k.pos)]),
      [part+(keep?'.stretch':'.scale')]:keys.map(k=>[numberValue(k.at),keep?numberValue(k.stretch):vector(k.scale)]),
      [part+'.rot']:keys.map(k=>[numberValue(k.at),vector(k.rot)])
    };
  }
  function clip(kind,options){
    const o=options||{};
    return anim.clip({id:kind,dur:o.dur||durations[kind]||.6,loop:false,
      tracks:Object.assign(tracks(kind,o),o.more||{}),cues:o.cues,tools:o.tools,parents:o.parents});
  }
  function spin(options){
    const o=options||{},part=o.part||'body',dur=o.dur||8;
    const keys=I.spin(dur,o.bob===undefined?.09:o.bob);
    return anim.clip({id:'spin',dur,loop:true,tracks:{
      [part+'.rot']:keys.rotations.map(k=>[numberValue(k.at),vector(k.value),'linear']),
      [part+'.pos']:keys.positions.map(k=>[numberValue(k.at),vector(k.value)])
    }});
  }
  function newLeaf(origin,direction=1,seed=NaN){
    const init=I.leaf_init(direction,seed);
    return {origin:origin.slice(),life:numberValue(init.life),vx:numberValue(init.vx),vz:numberValue(init.vz),
      phase:numberValue(init.phase),size:numberValue(init.size),landAt:null};
  }
  return {poseAt,frames,tracks,clip,spin,newLeaf};
}
