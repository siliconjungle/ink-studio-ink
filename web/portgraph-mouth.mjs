import {all,integer} from './portgraph-abi.mjs';
import {timeServices} from './portgraph-exact.mjs';

const fields=(v,keys)=>v&&[Object.prototype,null].includes(Object.getPrototypeOf(v))&&
  Object.keys(v).every(key=>keys.includes(key));
const id=v=>typeof v==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(v)&&
  !['constructor','prototype','__proto__'].includes(v);
const tuple=(v,lo,hi)=>Array.isArray(v)&&v.length===2&&all(v,n=>integer(n,lo,hi));
function check(ok,message){if(!ok)throw new RangeError(message);}

export function mouthCels(K,load){
  const T=timeServices(load);
  function open(sheet,approvedOnly=false){
    check(fields(sheet,['format','version','id','fps','frames','rig','audio','holds','phones','warnings'])&&
      sheet.format==='ink-studio/mouth-cels'&&sheet.version===1&&id(sheet.id)&&integer(sheet.frames,1,14400)&&
      fields(sheet.rig,['grid','origin','size','rest','poses'])&&Array.isArray(sheet.holds)&&
      integer(sheet.holds.length,1,sheet.frames)&&typeof approvedOnly==='boolean','Expected a version 1 editable mouth cel sheet');
    const {rest,poses,grid,origin,size}=sheet.rig,rate=T.read(sheet.fps),fps=T.seconds(rate);
    check(Number.isFinite(fps)&&fps>=1&&fps<=120,'Mouth cels need a rate from 1 to 120 fps');
    check(tuple(grid,1,4096)&&tuple(origin,0,4095)&&tuple(size,1,256)&&K.mouthLayout(...grid,...origin,...size),
      'Mouth patch must fit the native character grid');
    const [width,height]=grid,[x,y]=origin,[w,h]=size;
    check(Array.isArray(poses)&&integer(poses.length,1,48)&&all(poses,id)&&new Set(poses).size===poses.length&&poses.includes(rest),
      'Mouth rig needs unique named cels and a rest cel');
    const bank=new Set(poses),used=new Set();
    let next=0;
    const holds=Array.from(sheet.holds,row=>{
      check(fields(row,['id','from','to','pose','approval','phones'])&&id(row.id)&&!used.has(row.id)&&
        typeof row.from==='number'&&typeof row.to==='number'&&K.exposure(row.from,row.to,next,sheet.frames)&&
        bank.has(row.pose)&&['proposed','approved'].includes(row.approval)&&Array.isArray(row.phones)&&
        row.phones.length<=1024&&all(row.phones,id),'Mouth holds need contiguous frame bounds, valid cels and approval states');
      check(!approvedOnly||row.approval==='approved','Mouth hold '+row.id+' needs animator approval');
      used.add(row.id);
      next=row.to;
      return Object.freeze({...row,phones:Object.freeze(row.phones.slice())});
    });
    check(next===sheet.frames,'Mouth holds must cover the entire take');
    const ends=holds.map(row=>row.to);
    return {
      sample(time){
        const frame=T.index(T.roundDown(T.mul(T.read(time),rate)));
        return holds[K.exposureAt(ends,frame)]??{pose:rest,approval:'outside'};
      },
      draw(face,cel){
        check(face?.width===width&&face?.height===height&&cel?.width===w&&cel?.height===h,
          'Face and mouth cel rasters must match the authored native pixel dimensions');
        return load('KIT.procedural.raster.blend')(face,cel,{x,y});
      }
    };
  }
  return ()=>{
    let adapter,source,requireApproval;
    return ({sheet,face,cels,approvedOnly},{time,take})=>{
      if(K.newSheet({source:sheet!==source,approval:approvedOnly!==requireApproval})){
        adapter=open(sheet,approvedOnly);
        source=sheet;
        requireApproval=approvedOnly;
      }
      const hold=adapter.sample(take===undefined?time:load('KIT.procedural.takeTime.pack')(T.requireFrame(take).start));
      check(Object.hasOwn(cels,hold.pose),'Missing native mouth cel '+hold.pose);
      return {value:adapter.draw(face,cels[hold.pose]),hold};
    };
  };
}
