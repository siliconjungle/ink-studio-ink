import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as P} from '../build/portlens/project.mjs';
import {functions as I} from '../build/portlens/cookies.mjs';
import {installCookies} from '../web/portlens.mjs';

const {near,report}=suite('Cookie sampling and staging overlay');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const api={},pending=new Set();
installCookies({ink:name=>({portlens_cookies:I,portlens_project:P})[name],original:read,load:read,
  provide(path,fn,{partial=false}={}){
    assert.equal(typeof read(path),'function');
    assert.equal(partial,/invalidate|overlay/.test(path));
    assert(!pending.has(path));
    api[path]=fn;pending.add(path);
  }});
assert.equal(pending.size,12);
function compare(path,run){
  pending.delete(path);
  near(run(read(path)),run(api[path]),path,0);
}
for(const prefix of ['LightCookies.','KIT.lightEmitters.cookies.']){
  for(const pattern of ['stripes','checker','rings','rosette','window','stainedGlass']){
    compare(prefix+'pattern',fn=>{
      const image=fn({pattern,width:23,height:13,colors:['#112233','#334455'],phase:-.3,frequency:4.5});
      return [image,image.toJSON()];
    });
  }
  assert.throws(()=>api[prefix+'pattern']({pattern:'bad'}),RangeError);
  for(const filter of ['nearest','linear'])for(const [key,channels] of [['mask',1],['rgb',3],['rgba',4]]){
    const raw={width:3,height:2,filter,[key]:Uint8Array.from({length:6*channels},(_,i)=>i*29)};
    compare(prefix+'prepare',fn=>{
      const source={...raw};
      const result=fn(source);
      assert(Object.isFrozen(result));
      assert.equal(fn(source),result);
      source.revision=1;
      assert.notEqual(fn(source),result);
      return result;
    });
    const image=original.LightCookies.prepare(raw);
    compare(prefix+'sample',fn=>[[-.1,0],[0,0],[.3,.45],[.8,.7],[.999,.999],[1,1]].flatMap(([x,y])=>{
      const out=new Float32Array(3);
      assert.equal(fn(image,x,y,out),out);
      return [fn(image,x,y),out];
    }));
    compare(prefix+'projection',fn=>{
      const result=fn({...raw,wrap:true,offset:t=>[-.3,t],repeat:[3,1],roll:12},[1,2,-3],40,.25);
      const {sample,...rest}=result;
      return [rest,sample([0,0,0],0),sample([0,0,0],1),sample([.1,.2,.1],1),sample([3,2,1],.01)];
    });
    compare(prefix+'invalidate',fn=>{
      const before=original.LightCookies.prepare(raw);
      const local=api[prefix+'prepare'](raw);
      const result=fn(raw);
      if(fn===api[prefix+'invalidate'])assert.notEqual(api[prefix+'prepare'](raw),local);
      assert.notEqual(original.LightCookies.prepare(raw),before);
      return result;
    });
  }
}
compare('KIT.lightEmitters.cookie',fn=>fn({width:5,height:7}));
const stage=original.KIT.cameraStaging,w=17,h=9;
const cameraStaging=stage.inspect(stage.prepare({guides:{center:true}}),{},{w,h});
const bytes=n=>Uint8Array.from({length:n*w*h},(_,i)=>i*13);
for(const data of [{rgb:bytes(3)},{rgb:bytes(3),alpha:bytes(1)},{rgba:bytes(4)}]){
  compare('KIT.cameraStaging.overlay',fn=>{
    assert.equal(fn(data),data);
    return fn({...data,w,h,cameraStaging});
  });
}
assert.deepEqual([...pending],[]);
report();
