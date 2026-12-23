import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/control.mjs';
import {functions as T} from '../build/animation/terrain.mjs';
import {characterControl} from '../web/animation-control.mjs';

const {near,report}=suite('Character controller and ordered terrain callbacks before animation');
function fixture(options={},makeWorld=()=>undefined){
  const left=[],right=[],effects=[];
  const spec={x0:0,pts:{hip:[0,1,0]},height:1.6,sculpt(){},cast:true,...options};
  const builder=original.makeBuilder(33,[0,1,2,3,4,5,6],{initialCapacity:64});
  const reference=original.KIT.character(builder,{...spec,world:makeWorld(left)},0);
  const js=reference.st,ink=structuredClone(js);
  left.length=0;
  const controller=characterControl(I,T,ink,{...spec,world:makeWorld(right)},reference.height,{
    puff:(...args)=>effects.push(['puff',...args]),
    spark:(...args)=>effects.push(['spark',...args]),
    place(){ink.hem=[ink.x,ink.y+.7,ink.z];ink.hemV=[0,0,0];}
  });
  near(reference.aw,controller.settings.wind);
  near(reference.as,controller.settings.strike);
  // The first operation of animate() reads goo. Trap that read so the
  // reference executes its actual update and control code, stopping before
  // presentation changes hit timers or writes splats. Control only writes goo.
  const boundary=Symbol('animation');
  let stop=false,goo=js.goo;
  Object.defineProperty(js,'goo',{enumerable:true,
    get(){if(stop)throw boundary;return goo;},set(value){goo=value;}});
  function check(name){
    near(left,right,name+' scene query order');
    left.length=right.length=0;
    near(js,ink,name);
    near(reference.striking(),controller.striking(),name+' striking');
  }
  function step(name,input,dt=1/60){
    let animate=false;
    const j=js.bolt,k=ink.bolt;
    stop=true;
    try{reference.update(dt,input,0);}
    catch(error){if(error!==boundary)throw error;animate=true;}
    finally{stop=false;}
    near(animate,controller.step(dt,input),name+' frozen');
    if(j&&j===js.bolt)assert.equal(ink.bolt,k);
    check(name);
  }
  return {step,ink,effects,
    set(patch){Object.assign(js,structuredClone(patch));Object.assign(ink,structuredClone(patch));},
    hurt(x,z){reference.hurt(x,z);controller.hurt(x,z);check('hurt');},
    respawn(x){reference.respawn(x);controller.respawn(x);check('respawn');}
  };
}
const terrain=trace=>({
  height(x,z,y){
    trace.push(['height',x,z,y]);
    if(z< -1.5)return -1e9;
    if(x>2.3||z>1.4)return 1e9;
    if(x< -.5&&y>=1.3&&y<2.2)return 1.3;
    if(x>.55&&x<1.55)return .75;
    return 0;
  },
  slick(x,z){trace.push(['slick',x,z]);return z>1;},
  water(x,z){trace.push(['water',x,z]);return x< -.3?.3:-1;}
});
for(const [style,world] of [['slash',undefined],['thrust',()=>({rad:1.7})],['pound',terrain],
  ['peck',terrain],['spin',terrain]]){
  const actor=fixture({atk:style,goo:true},world);
  actor.set({djOK:true,slamOK:true});
  for(let i=0;i<150;i++){
    const input={move:Math.sin(i*.047),mz:.7*Math.cos(i*.07),run:i%18<9,ice:i%23<6,
      jump:i===2||i===19||i===78||i===105,jumpHeld:i%27<16,dash:i===38||i===100,
      attack:i===28||i===60||i===134,cast:i===88,auto:i>108&&i<132,keep:i%6===0};
    actor.step(style+' frame '+i,input,i%3?.016:.032);
  }
  assert.ok(actor.effects.some(([type])=>type==='puff'));
}
const wall=fixture({},terrain);
for(const [label,state,input] of [
  ['overhead',{x:-.8,y:0,ground:false,vy:3},{move:0}],
  ['edge clearance',{x:-.4,y:0,ground:false,vy:3},{move:0}],
  ['step up',{x:.3,y:0,ground:true,vx:2},{move:1}],
  ['wall',{x:2.2,y:.42,ground:false,vx:4},{move:1}],
  ['wall kick',{x:2,y:1,ground:false,wallT:.16,wnx:-1,wnz:0},{move:-1,jump:true}],
  ['wall run',{x:2,y:1,ground:false,wallT:.16,wnx:-1,wnz:0},{move:0,mz:1,jumpHeld:true}],
  ['slide',{x:2,y:1,ground:false,wallT:.16,wnx:-1,wnz:0,vy:-6},{move:1}],
  ['double jump',{y:2,ground:false,djOK:true,djUsed:false},{move:1,jump:true}],
  ['slam',{y:3,ground:false,slamOK:true},{move:1,attack:true}],
  ['hard landing',{y:.2,ground:false,slam:2,slamY:3,vy:-30},{move:0}],
  ['leap',{dash:.15,dashAge:.1,ground:true},{move:1,jump:true}],
  ['slick wall',{z:1.3,y:.5,ground:false,vz:4},{move:0,mz:1}],
  ['world edge',{z:-1.4,y:.5,ground:false,vz:-4},{move:0,mz:-1}]
]){
  wall.set({x:0,y:0,z:0,vx:0,vy:0,vz:0,gh:0,grab:false,climb:false,climbT:0,
    wallT:0,wallLock:0,wrun:0,wrunN:0,wrunWall:null,lastWall:null,jbuf:0,coy:0,
    freeze:0,dash:0,slam:0,atk:-1,leap:0,crouch:0,hitT:0,...state});
  wall.step(label,input,.05);
}
const caster=fixture({gulp:true,goo:true,mortal:true},terrain);
for(let i=0;i<3;i++)caster.hurt(.3,.4);
caster.step('retaliate',{move:0},.15);
assert.ok(caster.ink.bolt);
assert.equal(caster.effects[0][0],'spark');
caster.step('bolt flight',{move:0},.1);
caster.step('bolt expired',{move:0},.9);
assert.equal(caster.ink.bolt,null);
for(let i=0;i<4;i++)caster.hurt(-.5,.2);
caster.step('dead',{move:1});
caster.respawn(-.6);
report();
