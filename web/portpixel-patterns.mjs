import {numberValue as num} from './numeric-values.mjs';

export function installPatterns({ink,provide,load,original}){
  const I=ink('portpixel_patterns'),pixel=original('KIT.pixel'),{CELL,VIEW}=pixel;
  const prefix='KIT.pixel.';
  const M=ink('portpixel_marks');
  const spec=(kind,o)=>({kind,o:JSON.parse(JSON.stringify(o,(k,v)=>typeof v==='function'||k==='px'||k==='fl'?undefined:v))});
  function view(){
    const {on,fp,ortho,oh,t,x,y,R,e,tp,asp,W,H}=VIEW;
    return {on:!!on,fp:+fp,ortho:!!ortho,oh,t,x,y,axes:Array.from(R),eye:Array.from(e),tp,asp,w:W,h:H};
  }
  function marked(kind,o,seed,density,masks,flowers=[]){
    const pat=spec(kind,o),yaw=+(o.yaw||0),glint=+(o.glint===undefined?.05:o.glint);
    const style={kind,density:+density,masks,large:pixel.CLUMPS,clumps:+(o.clumps||0),
      wind:o.wind===undefined||!!o.wind,base:kind==='turf'?+(o.base||0):0,flowers,
      tier:0,patch:1.6,size:1,speed:0};
    function read(x,y,z,ny,t,nx,nz,AA,fp,ramp){
      const px=+(o.px||pixel.px||.08);
      const r=(kind==='water'||kind==='lawn')?o.r:ramp||o.r;
      const s=I.surface(+x,+y,+z,+nx,+ny,+nz,px,+fp,+t,r.length,+seed);
      style.size=+(kind==='water'?o.ripple||7:kind==='lawn'?o.cell||6:kind==='turf'?o.clump||6:o.mark||(kind==='rock'?5:4));
      style.speed=+(o.twinkle||.6);style.patch=+(o.patch||1.6);style.tier=+(o.tier||0);
      if(kind==='water'){
        const shore=o.shore?+o.shore(x,z):NaN;
        const index=M.water(s,view(),style,px,shore,+(o.shallow||5),yaw,glint);
        return index<0?(o.foam===undefined?r[M.step(s,3)]:o.foam):r[index];
      }
      const hit=kind==='lawn'?M.lawn(s,style):M.marks(s,view(),style);
      const body=hit.direct>=0?hit.direct:r[hit.index];
      if(kind==='lawn'){CELL.sel=num(hit.key);return body;}
      CELL.body=CELL.left=CELL.below=body;
      CELL.above=hit.direct>=0?body:r[hit.above];
      return num(hit.key);
    }
    return Object.assign({},o,{pat,r:o.r},kind==='water'||kind==='lawn'?{tex:read}:
      {cellAt:read,tex(...args){read(...args);return CELL.body;}});
  }
  const rock=o=>marked('rock',o,o.seed||41,o.marks===undefined?.3:o.marks,pixel.CRACKS);
  const needles=o=>marked('needles',o,o.seed||37,o.marks===undefined?.45:o.marks,pixel.NEEDLES);
  const water=o=>marked('water',o,o.seed||19,o.ripples===undefined?.35:o.ripples,pixel.RIPPLES);
  const turf=o=>marked('turf',o,o.seed||23,o.tufts===undefined?.7:o.tufts,pixel.TUFTS,(o.flowers||[]).slice(0,2));
  const lawn=o=>marked('lawn',o,o.seed||17,o.tufts===undefined?.22:o.tufts,[],o.flowers||[]);
  function pattern(kind,o,seed,read){
    const pat=spec(kind,o);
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
  for(const [key,fn] of Object.entries({masonry,planks,tiles,thatch,rock,needles,turf,lawn,water,evaluators}))
    provide(prefix+key,fn,{partial:false});
}
