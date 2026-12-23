import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/paths.mjs';
import {installPaths} from '../web/portcurve.mjs';
const {near,random,report}=suite('route networks and Steiner trees');
const ref=original.KIT.procedural.routes,next={};
installPaths({ink:name=>{assert.equal(name,'portcurve_paths');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){next[path.split('.').at(-1)]=fn;}});
function value(result){
  assert(Object.isFrozen(result)&&Object.isFrozen(result.work));
  if(!result.edges)return result;
  const {edges,triangulation,...rest}=result;
  return {...rest,triangles:triangulation?.triangles,edges:edges.map(item=>{
    assert(Object.isFrozen(item));
    const {route,...edge}=item;
    return {...edge,length:route.length,points:route.points,sample:route.sample(.51)};
  })};
}
function run(key,...args){
  const a=ref[key](...args),b=next[key](...args);
  near(value(a),value(b),key,0);
  return a;
}
function invalid(key,...args){
  assert.throws(()=>next[key](...args),e=>{
    assert.throws(()=>ref[key](...args),{name:e.name,message:e.message});return true;
  });
}
const points=[[0,0,0],[1,1,0],[1,0,1],[0,0,1],[.4,.3,.6],[.9,-1,2]];
for(const loops of [0,1,3,8]){
  const result=run('network',points,{loops,minStretch:1});
  if(result.work.checks){
    run('network',points,{loops,minStretch:1,maxChecks:result.work.checks});
    run('network',points,{loops,minStretch:1,maxChecks:result.work.checks-1});
  }
  run('network',points,{loops,cost:()=>1});
  run('network',points,{loops,cost:(a,b,i,j)=>i===0||j===0?Infinity:.5});
}
invalid('network',points,{cost:()=>-1});
invalid('network',[],{});
const links=[{a:1,b:0},{a:1,b:2},{a:3,b:0},{a:3,b:2},{a:2,b:4},{a:2,b:4}];
run('steiner',points,links,[0,4,3]);
run('steiner',points,links,[0,4,5]);
run('steiner',points,[],[0,1]);
invalid('steiner',points,links,[0,0]);
invalid('steiner',points,[{a:0,b:1,cost:0}],[0,1]);
for(let k=0;k<45;k++){
  const n=5+Math.floor(random()*24);
  const sites=Array.from({length:n},(_,i)=>[i,random(),random()]);
  const edges=sites.slice(1).map((_,i)=>({a:i,b:i+1,cost:1+Math.floor(random()*8)}));
  for(let i=0;i<n*2;i++){
    const a=Math.floor(random()*n),b=Math.floor(random()*n);
    if(a!==b)edges.push({a,b,cost:.5+Math.floor(random()*5)});
  }
  const terminals=[n-1,0,2,Math.floor(n/2)+1];
  const answer=run('steiner',sites,edges,terminals);
  assert.equal(answer.status,'ok');
  run('steiner',sites,edges,terminals,{maxChecks:answer.work.checks-1});
  run('steiner',sites,edges,terminals,{maxChecks:answer.work.checks});
}
report();
