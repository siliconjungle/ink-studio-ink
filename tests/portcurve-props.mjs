import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/props.mjs';
import {installProps} from '../web/portcurve.mjs';

const {near,report}=suite('prop libraries, placement and starter geometry');
const ref=original.KIT.props,seen=new Set();
const api={starter:{...ref.starter,props:Object.fromEntries(Object.entries(ref.starter.props).map(([k,v])=>[k,{...v}]))}};
installProps({ink:name=>{assert.equal(name,'portcurve_props');return I;},
  load:key=>key==='KIT.props.starter'?api.starter:key.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){
    assert(!seen.has(path));
    seen.add(path);
    const parts=path.split('.').slice(2),key=parts.pop();
    const parent=parts.reduce((v,k)=>v[k],api);
    assert.equal(fn.length,parts.reduce((v,k)=>v[k],ref)[key].length,path);
    parent[key]=fn;
  }});
assert.equal(seen.size,24);
const materials=Object.fromEntries('stone moss leaf stem cap bark iron wood planks clay cloth bloom litter'.split(' ').map(k=>[k,{k}]));
const point={p:[.3,-.5,1.7],s:.93,yaw:-1.4,n:[0,1,0]};
function compare(label,run){
  const results=[ref,api].map(lib=>{
    const calls=[];
    const scene={px:.05,sun:[1,1,1],ready(){calls.push(['ready']);},
      heightAt(x,z,...rest){calls.push(['height',x,z,...rest]);return .02*x+.03*z;},
      sdf(x,y,z){calls.push(['sdf',x,y,z]);return y-.02*x-.03*z;}};
    for(const kind of ['tube','ball','facet','crate','barrel','canopy','lathe']){
      scene[kind]=(...args)=>{
        const values=args.map(v=>typeof v==='function'?[0,.25,.6,.86,1].map(t=>v(t)):v);
        calls.push([kind,...values]);
        return {index:calls.length};
      };
    }
    const value=run(lib,scene,calls);
    return {value,calls};
  });
  near(...results,label,0);
}
for(const key of ref.starter.keys){
  compare(key,(lib,scene)=>lib.place(scene,lib.starter,key,point,materials));
  compare(key+' direct',(lib,scene,calls)=>{
    let n=0;
    const q={...point,unit:.15,px:.07,at(...args){calls.push(['at',...args]);return args;}};
    const value=lib.starter.props[key].make(scene,q,materials,{h:6,r:3,len:12,w:4,lean:.1,k:1.4,
      rnd(){calls.push(['rnd',n]);return (++n*13%23)/23;}});
    return {value,n};
  });
}
compare('starter',(lib,scene)=>{
  const a=lib.starter.with({pot:0,log:3}),b=a.only('pot','log','unknown'),c=lib.starter.only('twig','twig');
  for(const branch of [a,b,c]){
    assert.equal(branch.props,lib.starter.props);
    assert.equal(branch.keys,lib.starter.keys);
  }
  return [a.weights,b.weights,c.weights,lib.assign(scene,b,[point],materials),lib.place(scene,c,'twig',point,{})];
});
const places=Array.from({length:20},(_,i)=>({...point,p:[i*.2,i*.51,3-i*.7]}));
compare('custom',(lib,scene,calls)=>{
  const make=(S,{at,p,unit},M,{height,rnd})=>calls.push([at(1,2,3),p,unit,height,rnd()]);
  const custom=lib.library('bespoke',{a:{make,vary:{height:[0,1]}},b:{make,weight:2,size:[.5,1]},c:{make,needs:['missing']}});
  return [lib.assign(scene,custom,places,materials,{seed:-9}),
    lib.assign(scene,custom,places,materials,{weights:{a:'1',b:2}}),lib.assign(scene,custom.only(),places,materials)];
});
compare('assignment',(lib,scene)=>lib.assign(scene,lib.starter,places,materials,{seed:1}));
const path=[[0,0],[1,.3],[1,.3],[1.2,1.3]];
const rules=[
  {where:'around',at:[[0,1],[2,.5]],n:4,size:[.8,1.3],arc:[-.25,1.4]},
  {where:'along',path,skip:.1,every:.4,face:'away'},
  {where:'wall',box:[0,1,.4,.6],sides:[0,2],yaw:.8},
  {where:'area',disc:[0,0,1],clumps:{n:2,r:.3,k:2},n:4,seed:2}
];
for(const rule of rules){
  compare(rule.where,(lib,scene)=>rule.where==='along'?lib.along(scene,path,rule):
    lib[rule.where==='wall'?'wallBase':rule.where](scene,{...rule,where:undefined}));
}
compare('simple area',(lib,scene)=>lib.area(scene,{disc:[1,-1,2],n:4}));
compare('walls',(lib,scene)=>lib.wallBase(scene,{walls:[[0,1,2,.1],[0,0,0,0]],corners:1}));
compare('clutter',(lib,scene)=>lib.clutter(scene,lib.starter,materials,rules));
assert.throws(()=>api.place({},api.starter,'missing',point,{}),/not in the library/);
report();
