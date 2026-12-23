import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portscene/construct.mjs';
import {installConstruction} from '../web/portscene-construction.mjs';

const {near,report}=suite('construction');
const prefix='KIT.procedural.construct.';
const lookup=path=>path.split('.').reduce((a,k)=>a[k],original);
const entries=new Map(),tested=new Set();
installConstruction({ink(name){assert.equal(name,'portscene_construct');return I;},load:lookup,
  provide(path,fn,opts){
    if(!path.startsWith(prefix))return;
    assert.equal(opts.partial,!path.endsWith('.supportGraph'));
    entries.set(path.slice(prefix.length),[lookup(path),fn]);
  }});
function check(key,...args){
  tested.add(key);
  const [a,b]=entries.get(key).map(fn=>fn(...args));
  equal([a,b]);
}
function equal([a,b]){assert.deepStrictEqual(b,a);near(a,b,'construction',0);}
function fail(key,...args){
  const [ref,fn]=entries.get(key);
  let error;
  try{ref(...args);}catch(e){error=e;}
  assert.ok(error,key);
  assert.throws(()=>fn(...args),{name:error.name,message:error.message});
}
const ring=[[0,0],[4,0],[4,3],[0,3]],hole=[[1,1],[2,1],[2,2],[1,2]];
for(const key of ['profile','offset','extrude']){
  tested.add(key);
  for(const rings of [[ring],[[...ring,ring[0]],hole],[[...ring].reverse()]]){
    const rows=entries.get(key).map(fn=>fn(rings,key==='offset'?.2:key==='extrude'?{low:-.5,high:.7}:undefined));
    assert.ok(Object.isFrozen(rows[1]));
    equal(rows.map(({sd,contours,...data})=>data));
    for(const p of [[1,2,3],[.25,.8,-.1],[1.2,1.4,1.5],[0,0,0]])equal(rows.map(row=>row.sd(...p)));
    if(key==='offset')equal(rows.map(row=>row.contours({cell:.4})));
  }
}
fail('profile',[]);
fail('profile',[ring,ring]);
fail('profile',[[[0,0],[1,1],[.1,1],[2,0]]]);
fail('offset',[ring],NaN);
fail('extrude',[ring],{high:0});
for(const rings of [[ring],[ring,hole],[[[0,0],[4,0],[1,2]]]]){
  tested.add('weightedRoof');
  const rows=entries.get('weightedRoof').map(fn=>fn(rings));
  equal(rows.map(({query,solid,profile,...data})=>data));
  for(const p of [[.2,.6],[1.2,1.4],[2,2],[4.1,1]])equal(rows.map(row=>row.query(...p)));
  if(rows[0].status==='ok')equal(rows.map(row=>row.solid().sd(1,.23,.7)));
}
fail('weightedRoof',[ring],{pitch:0});
const supports=[{id:'a',links:['b']},{id:'b',links:['c','missing']},{id:'c',grounded:true},
  {id:'d',links:['e']},{id:'e',links:['d']}];
check('supportGraph',supports);
check('supportGraph',[]);
check('supportGraph',Array.from({length:96},(_,i)=>({id:String(i),grounded:i===95,
  links:[String(i+1),'54','54',String(i)]})));
fail('supportGraph',[{id:'a',links:[undefined]}]);
fail('supportGraph',[supports[0],supports[0]]);
const points={a:{position:[0,1,0],sockets:{tip:[0,2,0]}},b:{position:[1,0,2]},c:{position:[-.1,2,-1]}};
const constraints=[{type:'pin',point:'a',id:'p',position:[.5,1,0]},
  {type:'level',id:'y',points:['a/tip','b']},{type:'range',id:'span',axis:'x',a:'a',b:'b',min:2,max:3},
  {type:'align',id:'line',a:'a',b:'c',offset:[1,0,1]}];
for(const list of [[],constraints,[...constraints,{type:'pin',point:'b',id:'q',position:[-1,0,0]}]]){
  tested.add('constraints.compile');
  const solvers=entries.get('constraints.compile').map(fn=>fn(points,list));
  equal(solvers.map(s=>s.passages));
  equal(solvers.map(s=>s.has('a/tip')));
  equal(solvers.map(s=>s.solve()));
  if(list.length)equal(solvers.map(s=>s.solve({p:[1,2,3]})));
  for(const s of solvers)assert.throws(()=>s.checkPins({unknown:[1,2,3]}));
}
fail('constraints.compile',points,[{id:'bad',type:'align',a:'a',b:'missing'}]);
const nodes=[{id:'a',point:[0,3,0]},{id:'b',point:[7,2,0]}],spans=[{id:'bridge',a:'a',b:'b'}];
for(const options of [{},{clear:(a,b,info)=>info.role!=='brace'},{maxChecks:1},{maxSamples:1},{ground:()=>null}]){
  check('loadPaths',nodes,spans,{ground:(x,z)=>.1*x,...options});
}
fail('loadPaths',nodes,spans,{});
const parts=[{key:'leg',role:'post'},{key:'deck',role:'top'}];
const options={rules:[{id:'fall',role:'post',to:'missing',chance:.75},{id:'crack',to:'cracked',weight:.1}],
  supports:[{child:'deck',by:['leg']}]};
for(const seed of [0,1,-5,8921])check('damage',parts,{...options,seed,steps:3});
check('damage',parts,{...options,maxChecks:4});
fail('damage',parts,{...options,supports:[...options.supports,{child:'leg',by:['deck']}]});
assert.equal(tested.size,8);
report();
