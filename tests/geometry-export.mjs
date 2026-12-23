import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {makeSculpt} from '../web/geometry-sdf.mjs';
import {functions as ground} from '../build/geometry/ground.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as I} from '../build/geometry/sdf.mjs';
import {functions as M} from '../build/geometry/metadata.mjs';

const {near,vec,report}=suite('Sculpt export, retained cutouts, paint overlays and material ownership');
const factories=[original.makeSculpt,makeSculpt(I,M,math(m),original.makeSculpt,ground)];
const sites=[[0,0,0],[.2,.1,0],[.32,0,0],[-.2,0,0],[0,.5,0],[.7,.1,.1],[.4,.8,.1],[1,0,-1],
  [1e3,2,1e3],...Array.from({length:58},()=>vec(3,1.4))];
function probe(S){
  if(!S)return null;
  return sites.map(p=>{
    const {body,owner}=S.renderSurface(...p);
    return [S.sdf(...p),S.sdf.forShadow(...p),S.proxySdf()(...p),body?.tag,owner?.tag,
      S.surfaceAt(...p,true)];
  });
}
function summarize(source){
  return {parts:source.parts.map(p=>p.tag),maskNames:source.maskNames,paintedOpacity:source.paintedOpacity,
    paintLayers:source.paintLayers.map(({sculpt,...meta})=>({...meta,field:probe(sculpt)})),field:probe(source.field)};
}
function capture(create,method){
  const B=original.makeBuilder(185),S=create(B,{measureBounds:true});
  const log=[];
  S.res=.85;
  S.capture=()=>{};
  const observe=()=>log.push([S.solidCount(),S.geometryBounds(),probe(S)]);
  const first=S.grp(.15);
  S.ball([0,0,0],.84,{r:[1],model:{masks:{stone:1}}},{tag:'foundation'});
  S.ready();
  observe();
  S.ball([.4,.18,0],.82,{r:[2]},{tag:'beam',...first});
  S.ball([.48,.28,0],.72,{r:[3]},{tag:'edge',...first});
  S.ball([0,0,0],.27,{r:[4],model:{masks:{arch:1}}},{neg:true,tag:'opening',surfaceId:'door',objectId:'lintel'});
  S[method]();
  observe();
  S.ball([.4,0,0],1,{r:[5],surfaceState:{maskNames:['base','arch'],hasOpacity:true},model:{masks:{stone:2,arch:2}}},
    {tag:'body',target:{castsShadow:false}});
  const part=S.ball([0,.1,0],.4,{r:[6]},{tag:'separate',model:{separate:true}});
  const ghost=S.torus([0,.8,0],.6,.14,{r:[7]},{tag:'trim',model:'separate',ghost:true});
  S.box([-1,0,0],[.3,.5,.4],[8],{tag:'ignored',ghost:true});
  S.box([.25,.15,0],[.2,.35,.2],{r:[9],model:{masks:{edge:1,stone:1}}},{tag:'slot',neg:true});
  const overlay=S.box([0,.8,0],[.8,.06,.5],[10],{tag:'overlay',paintOverlay:true,target:{entity:'plaster'}});
  overlay.clippedPaint={area:2};
  S.ready();
  observe();
  const source=S.modelSource();
  assert.equal(source.palette,B.P);
  assert.equal(source.noise,B.n3);
  assert.equal(source.parts[0],part);
  assert.equal(source.parts[1],ghost);
  log.push(summarize(source));
  S.freeze();
  observe();
  assert.throws(()=>S.modelSource(),/unbaked sculpt/);
  log.push(summarize(source));
  S.ground([1],{y:-1,tag:'ground'});
  S.ball([0,0,0],.74,{r:[2],omitFromProxy:true},{tag:'roof'});
  S.ready();
  assert.throws(()=>S.geometryBounds(),/finite solids/);
  log.push(probe(S));
  return log;
}
for(const method of ['freeze','bake']){
  const [a,b]=factories.map(create=>capture(create,method));
  near(a,b,method,1e-12);
}
for(const create of factories){
  const S=create(original.makeBuilder(172));
  assert.throws(()=>S.modelSource(),/unbaked sculpt/);
  S.box([0,0,0],[1,1,1],{},{model:'separate'});
  assert.throws(()=>S.modelSource(),/analytic primitive/);
  S.freeze();
  const p=S.torus([0,1,0],.5,.2,{},{model:'separate',ghost:true});
  const source=S.modelSource();
  assert.equal(source.field,null);
  assert.equal(source.parts[0],p);
}
report();
