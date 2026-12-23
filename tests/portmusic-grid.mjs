import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/grid.mjs';
import {installGrid} from '../web/portmusic-grid.mjs';

const {near,report}=suite('music grid');
const methods=new Map();
installGrid(I,(path,fn)=>{
  assert.ok(!methods.has(path));
  methods.set(path,fn);
});
assert.equal(methods.size,13);
const visited=new Set();
function compare(name,run){
  const path=name.startsWith('KIT.')?name:'KIT.procedural.music'+name;
  const before=path.split('.').reduce((v,k)=>v[k],original);
  const expected=run(before),actual=run(methods.get(path));
  visited.add(path);
  near(expected,actual,path,0);
  assert.deepEqual(actual,expected,path);
}
const spans=[{from:0,to:1},{from:1.5,to:2},{from:1.75,to:3},{from:5,to:6}];
for(const blocks of [[],spans,spans.slice().reverse(),[{from:-2,to:6}]])
  compare('ArrangementLocks.subtract',f=>f({from:.5,to:4},blocks));
const phrases=spans.map(raw=>({raw}));
for(const t of [-1,-1e-8,0,.25,.99999995,1,1.499999999,1.75,2,3,5,6,9]){
  compare('ArrangementLocks.inEdit',f=>f({windows:spans},t));
  compare('PhrasePerformance.at',f=>{
    assert.equal(f([],t),null);
    const hit=f(phrases,t);
    assert.ok(hit===null||phrases.includes(hit));
    return hit;
  });
  for(const points of [[[0,1]],[[0,2],[1,3],[1,4],[2,-1],[5,0]]])
    compare('PhrasePerformance.sample',f=>f(points,t));
  for(const row of [null,{from:.2,target:1,startFrame:0,endFrame:0},{from:0,target:.9,startFrame:1,endFrame:5}])
    compare('LayerGain.at',f=>f(row,t));
}
compare('LayerGain.curves',f=>{
  const c=f({kit:.5},{kit:{duck:.9},pad:{bus:.75}});
  const old=c.read('kit');
  const result=[c.read('unknown'),old(0),c.read('pad')(0),c.start('kit',null,1,1,10),
    c.start('kit',null,.3,5,15),c.start('kit','duck',.5,5,6)];
  c.append('kit','new',{from:.75,target:0,startFrame:2,endFrame:10});
  const current=c.read('kit');
  return [...result,...[0,1,5,6,8,10,15,4,-1,10].map(t=>[old(t),current(t)])];
});
const tails=[{startTime:0,endTime:.05,seconds:.5,fadeSeconds:.03},{startTime:.1,endTime:.3,seconds:.025,fadeSeconds:.01}];
for(const t of [0,.06,.1,.2,.4])for(const end of [.05,.125,.2,1])
  compare('CueMap.tailLimit',f=>f(tails,t,end));
for(const base of ['Production.','KIT.music.production.']){
  for(const t of [-1,-.5,-.25,0,.249999989,.249999999,.5,1,100])
    compare(base+'grooveAt',f=>f({step:.25,timing:[.01,-.03,.02],accents:[1,.7],offset:.01},t));
  compare(base+'applyChokes',f=>{
    const events={a:[{time:2},{time:0,choke:.2},{time:1}],b:[{time:0,start:1},{time:1.5}],c:[{time:.9}]};
    const tracks={a:{mix:{choke:'kit'}},b:{mix:{choke:'kit'}},c:{mix:{}}};
    return [f(tracks,events),events];
  });
  for(const overrides of [{},{start:.005,play:{releaseLimit:.01,attackFade:.015},renderGain:.8,
    renderFade:{at:.01,duration:.04}},{choke:.09},{choke:.09,chokeFade:.02},{clipEnd:.14},
    {performance:{release:true}},{time:0,start:0}]){
    for(const tail of [undefined,tails])compare(base+'prepareVoice',prepare=>{
      const log=[];
      const track={play:{prepare(note,rate,gate){
        log.push(note,rate,gate);
        return {asset:'sample',duration:.2,stereo:!!overrides.start,signal:(t,index,c)=>t+index*.1+c,
          extendGate:g=>g>.3?null:g+.02};
      }}};
      const voice=prepare(track,{time:.01,gate:.08,...overrides},.07,1000,tail);
      const data=new Float32Array(500).fill(.125);
      voice.write(data,0,250);
      const {first,last,asset}=voice;
      const samples=[first-1,first,first+1,last-1,last].map(i=>{const out=[];voice.read(i,out);return out;});
      const extended=voice.extend&&[voice.extend(170),voice.extend(400)];
      voice.write(data,0,250);
      return {first,last,asset,log,samples,extended,data};
    });
  }
}
assert.equal(visited.size,methods.size);
report();
