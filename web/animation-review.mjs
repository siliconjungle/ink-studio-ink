import {axes,point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {inspectPoses} from './animation-contacts.mjs';

const kinds=['foot-drift','spacing-spike','arc-kink','loop-pop'];
const labels=['Foot drift','Spacing spike','Arc kink','Loop pop'];
const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const channel=v=>({present:v!=null,vector:Array.isArray(v),values:v==null?[]:Array.isArray(v)?v:[v]});
const unpack=(v,array)=>array?v.map(numberValue):numberValue(v[0]);
function collect(puppet,probes,sample,times){
  const tracks=new Map(probes.map(probe=>[probe.id,{probe,points:[],parents:[]}]));
  return inspectPoses(puppet,solve=>{
    for(const t of times){
      solve(sample(t));
      for(const {probe,points,parents} of tracks.values()){
        const p=puppet.point(probe.part,probe.point);
        if(!vector(p))throw new Error('Non-finite probe position: '+probe.id);
        points.push(p);
        parents.push(puppet.parts[probe.part].P.slice());
      }
    }
    return tracks;
  });
}
function positionFix(I,finding,track,times,release){
  const {first,last,kind}=finding;
  const end=I.last_key(last,times.length-1,release,kind==='foot-drift');
  const points=track.points.slice(first,end+1).map(point),parents=track.parents.slice(first,end+1).map(axes);
  const result=I.position_fix(points,parents,last-first,kinds.indexOf(kind));
  if(!result.valid)return null;
  const keys=result.values.map((p,i)=>[times[first+i],xyz(p),'linear']);
  return {start:times[first],end:times[end],tracks:[{part:track.probe.part,ch:'pos',keys}]};
}
function loopFix(I,sample,times,first){
  const startPose=sample(0),lastPose=sample(times.at(-1)),tracks=[];
  const start=times[first],end=times.at(-1);
  for(const part of new Set([...Object.keys(startPose),...Object.keys(lastPose)])){
    const a=startPose[part]??{},b=lastPose[part]??{};
    for(const ch of new Set([...Object.keys(a),...Object.keys(b)])){
      if([a[ch],b[ch]].some(v=>v!=null&&!Array.isArray(v)&&!Number.isFinite(v)))continue;
      const fix=I.loop_fix(ch,channel(a[ch]),channel(b[ch]));
      if(fix.active)tracks.push({part,ch,keys:[[start,unpack(fix.neutral,fix.vector),'smooth'],
        [end,unpack(fix.delta,fix.vector)]]});
    }
  }
  return {start,end,tracks};
}
function findingsFor(I,tracks,schedule,ground,height,loop,duration){
  const {times,seam}=schedule,found=[];
  let gap=-1,largest;
  function emit(probe,{kind,first,last,frame,distance,angle}){
    const key=kinds[kind];
    const id=kind===3?key:key+'/'+probe.id+'/'+frame;
    found.push(Object.freeze({id,kind:key,label:labels[kind],probe:probe.id,part:probe.part,name:probe.label??probe.id,
      first,last,frame,time:kind===3?duration:times[frame],start:times[first],end:kind===3?duration:times[last],
      distance,...(kind===2&&{angle})}));
  }
  for(const {probe,points} of tracks.values()){
    const floors=probe.foot?points.map(p=>{
      const h=ground(p[0],p[2]);
      return Number.isFinite(h)?h:NaN;
    }):[];
    const track=I.inspect(points.map(point),times,floors,height,!!probe.foot,loop,gap);
    if(track.seam){largest=probe;gap=numberValue(track.gap);}
    for(const issue of track.issues)emit(probe,issue);
  }
  if(largest)emit(largest,{kind:3,first:seam,last:times.length-1,frame:times.length-1,distance:gap});
  const order=I.order(found.map(f=>f.time),found.map(f=>f.distance));
  return Object.freeze(order.map(i=>found[i]));
}

export function motionReview(I,A){
  return function create({clip,puppet,probes,height,fps=24,loop=clip?.loop,ground=()=>0,loopSource,applyFixes}={}){
    const duration=clip?.dur;
    const schedule=Number.isFinite(duration)&&Number.isFinite(fps)&&I.schedule(duration,fps);
    if(!schedule.valid||typeof clip?.sample!=='function'||typeof clip.time!=='function'||
      typeof puppet?.solve!=='function'||typeof puppet.point!=='function'||!Array.isArray(probes)||!probes.length||
      probes.length>32||!Number.isFinite(height)||height<=0||typeof loop!=='boolean'||typeof ground!=='function'||
      loopSource!==undefined&&typeof loopSource!=='function'||applyFixes!==undefined&&typeof applyFixes!=='function')
      throw new TypeError('Motion review needs a clip, puppet, reference height and valid sample rate');
    const ids=new Set();
    probes=Array.from(probes,probe=>{
      if(typeof probe?.id!=='string'||!probe.id||ids.has(probe.id)||!Object.hasOwn(puppet.parts,probe.part)||
        !vector(probe.point)||probe.foot!==undefined&&typeof probe.foot!=='boolean')
        throw new TypeError('Each probe needs a unique ID, puppet part and rest-space XYZ point');
      ids.add(probe.id);
      return {...probe,point:probe.point.slice()};
    });
    const source=t=>clip.sample(t,{},{sourceTime:true}),{times,band}=schedule;
    const tracks=collect(puppet,probes,source,times),layers=new Map();
    const findings=findingsFor(I,tracks,schedule,ground,height,loop,duration);
    const byId=new Map(findings.map(f=>[f.id,f]));
    function get(id){
      if(!byId.has(id))throw new Error('Unknown motion finding: '+id);
      return byId.get(id);
    }
    function focus(id,{before=true}={}){
      const {kind,first,last,frame,probe}=get(id);
      const section=I.focus(times,band,first,last,kind==='loop-pop',duration);
      let evidence;
      if(section.wraps)evidence={type:'ghosts',times:[duration,0]};
      else{
        const track=tracks.get(probe),local=times.slice(first,last+1);
        const points=before||!layers.size?track.points.slice(first,last+1):
          collect(puppet,[track.probe],t=>sample(t,{},{sourceTime:true}),local).get(probe).points;
        evidence={type:'path',points:points.map((p,i)=>({time:local[i],point:p.slice(),current:first+i===frame}))};
      }
      return {...section,evidence,timeAt(elapsed){
        if(!Number.isFinite(elapsed))throw new TypeError('Focus time must be finite');
        return numberValue(I.time_at(section,elapsed,duration));
      }};
    }
    function accept(id){
      if(layers.has(id))return {...layers.get(id)};
      const finding=get(id);
      const fix=finding.kind==='loop-pop'?loopFix(I,loopSource??source,times,finding.first):
        positionFix(I,finding,tracks.get(finding.probe),times,band);
      if(!fix?.tracks.length)return null;
      const layer={id,name:finding.label+' · '+finding.name,enabled:true,phase:'corrective',
        start:fix.start,end:fix.end,offset:fix.start,loop:false,source:A.clip({dur:duration,fps,tracks:fix.tracks})};
      layers.set(id,layer);
      return {...layer};
    }
    function setEnabled(id,enabled){
      if(!layers.has(id))get(id);
      const layer=layers.get(id);
      if(!layer)return false;
      layer.enabled=!!enabled;
      return true;
    }
    function sample(time,out,{sourceTime=false,before=false}={}){
      if(!Number.isFinite(time))throw new TypeError('Sample time must be finite');
      const t=sourceTime?I.sample_time(time,duration):clip.time(time);
      if(!before&&layers.size&&applyFixes)return applyFixes(t,[...layers.values()].filter(l=>l.enabled),out);
      const pose=clip.sample(t,out,{sourceTime:true});
      return before||!layers.size?pose:A.layers(pose,[...layers.values()],t,duration,'corrective');
    }
    return Object.freeze({duration,findings,focus,accept,setEnabled,sample,
      layers:()=>[...layers.values()].map(layer=>({...layer})),remove:id=>layers.delete(id)});
  };
}
