import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/hybrid.mjs';
import {installHybrid} from '../web/portauthor-hybrid.mjs';

const {near,report}=suite('hybrid parts, channel authority and incremental rebuilds');
const reference=original.KIT.authoring.hybridOwnership;
const api={},covered=new Set();
const local=installHybrid(I,k=>original[k],(path,fn,{partial})=>{
  const key=path.split('.').at(-1),ref=reference[key];
  assert.equal(partial,true);
  assert.equal(fn.length,ref.length);
  api[key]=(...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},key);
      return;
    }
    const actual=fn(...args);
    near(expected,actual,key,0);
    assert.deepEqual(expected,actual);
    assert.equal(Object.isFrozen(expected),Object.isFrozen(actual));
    covered.add(key);
    return actual;
  };
});
const sources={
  form:{kind:'sdf',target:{object:'base'}},paint:{kind:'atlas',target:{object:'swatches',part:'coat'}},
  trim:{kind:'curves',target:{object:'thread'}},frame:{kind:'mesh',target:{object:'frame'}}
};
const owners={shape:{source:'form'},pigment:{source:'paint',destination:'albedo'},coverage:{source:'paint'},detail:{source:'trim'}};
const body={object:'awning',part:'cloth',owners,derived:[
  {id:'drape',kind:'mesh',uses:['detail','shape','pigment'],target:{object:'display',part:'fabric'}},
  {id:'shadow',kind:'proxy'},{id:'sprite',kind:'card'}]};
const posts={object:'awning',part:'poles',owners:{...owners,shape:{source:'frame'}},
  derived:[{id:'support',kind:'mesh'},{id:'collision',kind:'proxy',uses:['shape','coverage']}]};
const raw={format:'ink-studio/hybrid-ownership',version:1,sources,parts:[body,posts]};
const prepared=api.prepare(raw);
assert.equal(local.prepare(prepared),prepared);
for(const patch of [{parts:[]},{sources:{}},{parts:[body,body]},{version:0},{sources:{...sources,form:{...sources.form,kind:'atlas'}}},
  {parts:[{...body,derived:[{id:'cover',kind:'proxy',uses:['shape']}]}]},
  {parts:[{...body,derived:[{id:'cover',kind:'mesh',uses:['shape','shape']}]}]},
  {parts:[{...body,owners:{}}]},{parts:[{...body,derived:[body.derived[0],body.derived[0]]}]}])api.prepare({...raw,...patch});
for(const channel of ['shape','pigment','coverage','detail','wrong'])
  api.route(raw,{object:'awning',part:'cloth',channel});
api.route(raw,{object:'awning',part:'missing',channel:'detail'});
api.manages(undefined,{});
for(const scope of [{object:'awning'},{object:'base',part:'x'},{object:'display',part:'fabric'},
  {object:'display',part:'other'},{object:'swatches'},{object:'missing'}])api.manages(raw,scope);
const pins={form:4,paint:{pigment:'v2',coverage:7},trim:1,frame:2};
const initial=api.plan(raw,pins);
assert.ok(api.plan(raw,pins,initial).outputs.every(row=>row.status==='reuse'));
for(const changes of [{form:'4'},{frame:3},{paint:{pigment:'v3',coverage:7}},{paint:4},{form:-1},{paint:{coverage:3}}])
  api.plan(raw,{...pins,...changes},initial);
api.plan(raw,pins,{...initial,version:4});
api.plan({...raw,parts:[{...body,derived:[{...body.derived[0],uses:['shape']}]}]},pins,initial);
api.plan({...raw,sources:{...sources,trim:{...sources.trim,target:{object:'seam'}}}},pins,initial);
api.create(raw,{});
function exercise(service){
  const calls=[];
  let rebuild,mode='normal';
  function build({output,owned}){
    calls.push([output.id,Object.keys(owned),Object.values(owned).map(input=>input.value)]);
    assert.ok(Object.isFrozen(owned));
    if(mode==='fail')throw Error('interrupted');
    if(mode==='nested')return rebuild({});
    if(mode==='async')return Promise.resolve({});
    return {id:output.id,serial:calls.length};
  }
  const state=service.create(raw,{mesh:build,card:build,proxy:build});
  rebuild=state.rebuild;
  assert.equal(state.current(),null);
  const snapshots=Object.fromEntries(Object.entries(pins).map(([id,revision])=>[id,{value:{id},revision}]));
  const first=rebuild(snapshots);
  const second=rebuild(snapshots);
  for(const id of Object.keys(first.assets))assert.equal(first.assets[id],second.assets[id]);
  const next={...snapshots,form:{value:{id:'new shape'},revision:5}};
  for(mode of ['fail','nested','async']){
    assert.throws(()=>rebuild(next),/interrupted|inside another|synchronous/);
    assert.equal(state.current(),second);
  }
  mode='normal';
  const third=rebuild(next);
  assert.notEqual(third.assets.drape,second.assets.drape);
  assert.equal(third.assets.support,second.assets.support);
  return {calls,report:third.report,assets:third.assets};
}
near(exercise(reference),exercise(local),'builders',0);
covered.add('create');
assert.equal(covered.size,5);
report();
