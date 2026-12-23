import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/plants.mjs';
import {functions as shared} from '../build/portcurve/shared.mjs';
import {installPlants,installPipe} from '../web/portcurve.mjs';
const {near,report}=suite('parametric plants');
const prefix='KIT.procedural.growth.',api={};
const studio={
  ink:name=>({portcurve_plants:I,portcurve_shared:shared})[name],
  provide(path,fn){
    assert(path.startsWith(prefix));
    assert(!api[path.slice(prefix.length)]);
    api[path.slice(prefix.length)]=fn;
  },
  load:path=>path===prefix+'pipe'?api.pipe:path.split('.').reduce((v,k)=>v[k],original)
};
installPipe(studio);
installPlants(studio);
const ref=original.KIT.procedural.growth;
function compare(key,test){
  const result=[ref,api].map(test);
  near(...result,key,0);
}
function invalid(key,...args){
  compare(key,p=>{
    try{p[key](...args);}catch(e){return [e.name,e.message];}
    assert.fail(key+' expected failure');
  });
}
for(const tape of ['', 'F[+F[-F&L]F]L/f^F\\F',[
  {symbol:'F',args:[.3,.04],id:'trunk'},'[',{symbol:'!',args:[.09]},'L','-', 'f',']','F','X'
]]){
  compare('turtle',p=>{
    const out=p.turtle(tape,{origin:[1,2,3],forward:[.2,1,.1],up:[1,0,3],marks:['L','X']});
    assert(Object.isFrozen(out.frames));
    return out;
  });
}
for(const tape of [']','[','!',[{symbol:'F',args:[-1]}],[{symbol:'F',args:[1,0]}]])invalid('turtle',tape);
invalid('turtle','[[F]]',{maxStack:1});
invalid('turtle','F',{origin:[0,1e6,0]});
invalid('turtle','F',{up:[0,1,0]});
for(const seed of [0,301,-5])compare('lsystem',p=>{
  const trace=[];
  const tape=p.lsystem([{symbol:'F',args:[1]}],[
    {from:'F',weight:(token,ctx)=>ctx.index%3+1,to:[{symbol:'F',args:[{arg:0,scale:.6,offset:.1}]},'[','+','L',']']},
    {from:'F',weight:2,when:(token,ctx)=>ctx.environment,to:token=>[token,'-',token,'/']},
    {from:'F',to:'ignored',weight:0}
  ],{seed,generations:5,environment:(t,c)=>{trace.push([t,c.frame]);return c.frame.depth===0;}});
  return {trace,tape,turtle:p.turtle(tape.tokens)};
});
invalid('lsystem','A',[{from:'A',to:'AA'}],{maxChecks:1});
invalid('lsystem','A',[{from:'A',to:[{symbol:'B',args:[{arg:0}]}]}]);
for(const options of [{length:.7,branchChance:1},{maxSteps:3},{maxNodes:2},{length:.8,seed:-56,gravity:[.3,-1,.4]}]){
  compare('roots',p=>{
    const trace=[];
    const run=p.roots([[0,0,0],[.2,0,.1]],{...options,
      moisture:(x,y,z)=>{trace.push(['water',x,y,z]);return x*.1+z*y;},
      obstacle:(x,y,z)=>{trace.push(['sdf',x,y,z]);return .2+x+y*.1;},
      allowed:(x,y,z)=>{trace.push(['mask',x,y,z]);return z<.75;}
    });
    assert(Object.isFrozen(run.nodes));
    return {trace,run};
  });
}
compare('roots no fields',p=>p.roots([[0,1,0]],{length:1.3,seed:11,branchChance:.7}));
invalid('roots',[[0,0,0]],{allowed:()=>false});
invalid('roots',[[0,0,0]],{moisture:()=>NaN});
const outline=[[-1,0],[0,-.1],[1,0],[.4,1],[0,1.3],[-.4,1]];
for(const root of [[0,0],[0,-.1]])compare('venation',p=>p.venation(outline,{root,toward:[0,1],trunk:.2,
  sourceSpacing:.27,seed:34,iterations:8,maxSources:28,maxNodes:50}));
invalid('venation',outline,{root:[0,5],toward:[0,1]});
report();
