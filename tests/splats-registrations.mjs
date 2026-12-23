import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {original,suite} from './geometry-reference.mjs';
import {install as splats} from '../web/splats.mjs';
import {install as lighting} from '../web/lighting.mjs';
import {celestials} from '../web/portsky-celestial.mjs';

// Keep this a focused installer check. Only load the compiled kernels actually
// called by the cross-module comparisons, never the whole Studio build.
const require=createRequire(import.meta.url);
const entries=new Map(),modules=new Map();
const lookup=p=>p.split('.').reduce((value,key)=>value[key],original);
const studio={
  original:lookup,
  load:p=>entries.get(p)?.fn??lookup(p),
  provide(path,fn,{partial=false}={}){
    assert.ok(!entries.has(path),path);
    assert.equal(typeof lookup(path),'function',path);
    assert.equal(typeof fn,'function',path);
    entries.set(path,{fn,partial});
  },
  ink(name){
    if(!modules.has(name)){
      const path='../build/'+name.replace('_','/')+'.mjs';
      modules.set(name,new Proxy({}, {get:(_,key)=>(...args)=>require(path).functions[key](...args)}));
    }
    return modules.get(name);
  }
};
splats(studio);
lighting(studio);
for(const name of ['axialUnits','timedOpacity','hardGroup','overlapsDepth'])
  assert.ok(!entries.has('KIT.curveSplats.renderKernel.'+name));
assert.ok(!entries.has('KIT.curveSplats.strandLod.visible'));
for(const key of Object.keys(original.SplatFootprints).filter(k=>typeof original.SplatFootprints[k]==='function'))
  assert.equal(entries.get('SplatFootprints.'+key)?.partial,false,key);
for(const key of Object.keys(original.KIT.splatEffects))
  assert.equal(entries.get('KIT.splatEffects.'+key)?.partial,key==='surfaceSource',key);
for(const key of ['bundle','draw','bind','grow','bakedRibbon','world'])
  assert.equal(entries.get('KIT.curveSplats.'+key)?.partial,true,key);
for(const key of ['appendStatic','join','subset'])
  assert.equal(entries.get('SplatProvenance.'+key)?.partial,false,key);
for(const key of ['layer','colorCurve','colorLut','colorStack','prepareMask'])
  assert.equal(entries.get('SplatEffects.'+key)?.partial,false,key);
for(const key of Object.keys(original.KIT.light).filter(k=>typeof original.KIT.light[k]==='function'))
  assert.equal(entries.get('KIT.light.'+key)?.partial,false,key);
for(const key of Object.keys(original.KIT.procedural.lod).filter(k=>typeof original.KIT.procedural.lod[k]==='function'))
  assert.equal(entries.get('KIT.procedural.lod.'+key)?.partial,['mergeSplats','reduceWorld'].includes(key),key);
for(const key of Object.keys(original.KIT.procedural.lod.preview))
  assert.ok(entries.has('KIT.procedural.lod.preview.'+key),key);
for(const key of ['compile','restore'])
  assert.equal(entries.get('KIT.splatInteractionDetail.'+key)?.partial,false,key);
for(const key of Object.keys(original.SplatProvenance))
  assert.equal(studio.load('SplatProvenance.'+key),studio.load('KIT.procedural.splatProvenance.'+key));
const {near,report}=suite('Lighting and splat installer paths with celestial relighting');
const sky=celestials(studio.ink('portsky_core'));
entries.set('CelestialTracks.settings',{fn:sky.settings});
const world={relighting:{sun:'environment'},celestialTracks:{primarySun:'key',bodies:[{
  kind:'sun',id:'key',keys:[{at:0,azimuth:.25,elevation:.4},{at:1,azimuth:1.1,elevation:.9}]
}]}};
for(const skyTime of [0,.25,.5,.75,1,2]){
  const args=[world,{relighting:{ambient:.6}},{skyTime}];
  const before=original.KIT.splatRelighting.frame(...args);
  assert.ok(before.sun?.intensity>0);
  near(before,studio.load('KIT.splatRelighting.frame')(...args));
}
report();
