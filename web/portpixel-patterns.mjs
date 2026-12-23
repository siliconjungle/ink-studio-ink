import {numberValue as num} from './numeric-values.mjs';

export function installPatterns({ink,provide,load,original}){
  const I=ink('portpixel_patterns'),pixel=original('KIT.pixel'),{CELL,VIEW}=pixel;
  const prefix='KIT.pixel.';
  function pattern(kind,o,seed,read){
    const pat={kind,o:JSON.parse(JSON.stringify(o,(k,v)=>typeof v==='function'||k==='px'||k==='fl'?undefined:v))};
    const sample=(x,y,z,ny,t,nx,nz,AA,fp)=>read(I.surface(+x,+y,+z,+nx,+ny,+nz,+(o.px||pixel.px||.08),+fp,+t,o.r.length,+seed));
    function tex(x,y,z,ny,t,nx,nz,AA,fp){
      return o.r[num(sample(x,y,z,ny,t,nx,nz,AA,fp).tex)];
    }
    function cellAt(x,y,z,ny,t,nx,nz,AA,fp){
      const hit=sample(x,y,z,ny,t,nx,nz,AA,fp);
      CELL.body=o.r[num(hit.body)];
      CELL.below=o.r[num(hit.below)];
      CELL.left=o.r[num(hit.left)];
      CELL.above=o.r[num(hit.above)];
      CELL.kc=hit.cell.map(num);
      return num(hit.key);
    }
    return Object.assign({},o,{pat,r:o.r,tex,cellAt});
  }
  function masonry(o){
    const {joint=2,vary=.25}=o;
    return pattern('masonry',o,o.seed||7,s=>I.masonry(s,o.stone?+o.stone[0]:9,o.stone?+o.stone[1]:5,+joint,+vary));
  }
  function planks(o){
    const axis=o.along||'x';
    return pattern('planks',o,o.seed||11,s=>I.planks(s,+(o.width||5),axis));
  }
  function tiles(o){
    return pattern('tiles',o,o.seed||13,s=>I.tiles(s,o.tile?+o.tile[0]:5,o.tile?+o.tile[1]:4,o.notch===undefined?.5:+o.notch));
  }
  function thatch(o){
    const {droop=2}=o;
    return pattern('thatch',o,o.seed||31,s=>I.thatch(s,+(o.course||5),+(o.bundle||2),+droop));
  }
  function evaluators(world){
    return (world.pats||[]).map(({kind,o})=>{
      const px=num(I.pitch(+(world.detail||12)));
      const fn=load(prefix+kind),material=fn(Object.assign({},o,{px}));
      const pinned=(read,cell)=>(x,y,z,ny,t,nx,nz,AA,fp,ramp,form)=>{
        VIEW.fp=fp;
        CELL.kc=null;
        const value=read(x,y,z,ny,t,nx,nz,AA,px,ramp,form);
        return cell&&CELL.kc?num(I.pinned(kind,CELL.kc,+fp,px,value)):value;
      };
      return {tex:pinned(material.tex,false),cell:typeof material.cellAt==='function'?pinned(material.cellAt,true):null};
    });
  }
  for(const [key,fn] of Object.entries({masonry,planks,tiles,thatch,evaluators}))
    provide(prefix+key,fn,{partial:key==='evaluators'});
}
