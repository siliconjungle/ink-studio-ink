import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/output.mjs';
import {installOutput} from '../web/portagents.mjs';

const {near,report}=suite('simulation outputs');
const W=original.KIT.world,methods={},pending=new Set();
installOutput({
  ink(name){assert.equal(name,'portagents_output');return I;},
  original(path){assert.equal(path,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(partial,['validate','surface','fieldMesh','trace','audio','points'].includes(key));
    assert.equal(typeof W[group][key],'function');
    assert(!pending.has(path));
    pending.add(path);
    (methods[group]??={})[key]=fn;
  }
});
function outcome(fn,args){
  try{return {value:fn(...args)};}catch(e){return {error:[e.name,e.message]};}
}
function check(group,key,args){
  const path='KIT.world.'+group+'.'+key;
  const expected=outcome(W[group][key],args),actual=outcome(methods[group][key],args);
  assert.deepEqual(actual,expected,path);
  near(expected.error??expected.value,actual.error??actual.value,path,0);
  if(!actual.error)pending.delete(path);
  return actual.value;
}
function compare(key,...args){
  const alias={grid:'field',slice:'fieldRaster',surface:'fieldMesh'}[key]??key;
  const value=check('outputAdapters',alias,args);
  if(key!=='pointRecords'){
    const group=Object.hasOwn(methods.outputGeometry,key)?'outputGeometry':'outputTiming';
    assert.equal(methods[group][key],methods.outputAdapters[alias]);
    check(group,key,args);
  }
  return value;
}

for(const path of [undefined,'/a~1b/~0key/0',['a/b','~key',0],'/bad~2','/bad~','/constructor','/missing','',[],[''],['😀']])
  check('outputGeometry','select',[{'a/b':{'~key':[{status:'ok',value:3}]},'😀':true},path]);
for(const [type,value] of [['number',42],['gridField',{}],['pointBuffer',null],['raster',{}],['trace',{}],['audio',{}],['unknown',{}]])
  check('outputGeometry','validate',[type,value]);
for(const path of ['/x~01','/😀','/x~2','/a/~1',Array(65).fill('a')])
  check('outputGeometry','select',[{'x~1':2,'😀':true,a:{'/':123}},path]);
const image={width:2,height:2,data:new Uint8Array([1,2,3,4,5,6,7,8]),colorSpace:'srgb'};
const raster=compare('raster',{status:'ok',value:{img:image}},{path:'/img'});
assert.notEqual(raster.data,image.data);
compare('raster',{width:0,height:1,data:[]});
compare('raster',{status:'empty',reason:'no frame'});
compare('grid',image);
compare('grid',{}, {oops:1});
compare('grid',{shape:[2],data:[1]});
compare('grid',{width:0,height:1,data:[]});
for(const shape of [[4],[3,2],[2,3,4]])for(const components of [1,2]){
  const data=Float64Array.from({length:shape.reduce((a,b)=>a*b,components)},(_,i)=>i/10-1);
  const field=compare('grid',{data,shape,components,origin:shape.map((_,i)=>i-2),spacing:shape.map((_,i)=>i+.5)});
  assert.notEqual(field.data,data);
  for(const axis of shape.length===3?['x','y','z']:[undefined]){
    const index=axis?1:0;
    for(const component of [undefined,0,1])for(const share of [true,false]){
      const slice=compare('slice',field,{axis,index,component,share});
      if(slice)assert.equal(slice.value.data.buffer===field.data.buffer,!!slice.report.borrowed);
    }
    compare('surface',field,{axis,index,component:0,heightScale:-2,heightOffset:1});
    compare('surface',field,{axis,index,heightScale:NaN});
  }
  compare('slice',field,{share:1});
  compare('slice',field,{axis:'q'});
  compare('slice',field,{index:-1});
  compare('slice',field,{component:.5});
}
// Cross the chunk boundary with both a strided cut and a contiguous view.
const large=compare('grid',{shape:[65,65,2],data:Float64Array.from({length:8450},(_,i)=>i)});
for(const opts of [{axis:'z',index:1,share:true},{axis:'z',index:1},{axis:'x',index:64}])
  compare('slice',large,opts);
for(const input of [[],[0,1,2],new Float32Array([0,1,2,3,4,5]),[[1,2],[3,4,5]],
  [{point:[1,2],velocity:[1,2,3],id:'p'},{position:[2,3,4]}],
  {positions:[1,2,3],velocities:[2,3,4],ids:['a']}]){
  const value=compare('points',input);
  assert(value);
  compare('pointRecords',value);
}
for(const input of [{},[1,2],[[1,NaN]],[{id:'a',point:[1,2]},{id:'a',point:[2,3]}]])compare('points',input);
compare('pointRecords',{});

const pcm={sampleRate:48000,channels:2,samples:new Float32Array([.1,.2,-.25,1])};
const authored={sampleRate:24000,startSample:100,channels:{left:[0,.5,-1],right:{samples:[1,-.5,0],unit:'Pa'}}};
const trace=compare('trace',authored);
compare('trace',pcm);
compare('trace',{...authored,frames:4});
compare('trace',authored,{measure:'force'});
const native={version:1,start:10,end:12,info:{sampleRate:44100}};
const samples={a:[.1,.2]};
for(const [record,options] of [
  [{format:W.waveNetworks.traceFormat,pressure:samples},{}],
  [{format:W.waveNetworks.traceFormat,flow:samples},{measure:'flow'}],
  [{format:W.resonantModes.traceFormat,pickups:samples},{unit:'m'}],
  [{format:W.resonantModes.coupledTraceFormat,velocities:{body:samples}},{track:'body',measure:'velocity'}],
  [{format:W.virtualSensors.reportFormat,kind:'wave',readings:samples,rig:{sensors:{a:{quantity:{unit:'m'}}}}},{}],
  [{format:W.contactExciters.traceFormat,tracks:{ball:{force:[1,2,3,4,5,6]}}},{track:'ball'}]
])assert(compare('trace',{...native,...record},options));
for(const options of [undefined,{from:101,to:103},{from:100,to:100},{from:99},{to:104},{from:102,to:101},{to:101.5}]){
  const window=compare('traceWindow',trace,options);
  if(window)assert.notEqual(window.channels.left.samples.buffer,trace.channels.left.samples.buffer);
}
for(const options of [{gain:.5},{gain:-1,channels:['right','left'],startSample:1},{gain:1,channels:['left','left']},
  {gain:2},{gain:NaN},{gain:.5,startSample:Number.MAX_SAFE_INTEGER},{}])compare('audio',trace,options);
compare('audio',pcm);
compare('audio',{audio:pcm,startSample:5});
compare('audio',pcm,{gain:1});
assert.deepEqual([...pending],[]);
report();
