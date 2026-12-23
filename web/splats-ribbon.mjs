import {point,xyz} from './geometry-values.mjs';
export function bakedRibbon(I,load){
  return function ribbon(atlas,options={}){
    const {metadata,images}=load('KIT.sprite.atlas')(atlas).snapshot();
    const bake=metadata.curveBake;
    if(bake?.format!=='ink-studio/curve-bake'||bake.version!==1||!images.depth)
      throw new TypeError('A curve ribbon needs a version 1 curve-bake atlas with depth');
    const {view=0,axis='auto',alphaCutoff=.5,depthTolerance=.02,at=metadata.pivot,
      object=bake.object,part=bake.part,material=bake.material,id=[object,part,'ribbon'].filter(Boolean).join('/')}={...bake.ribbon,...options};
    if(!Number.isSafeInteger(view)||!metadata.frames[view]||!['auto','x','y'].includes(axis)||
      !Number.isFinite(alphaCutoff)||alphaCutoff<0||alphaCutoff>1||!Number.isFinite(depthTolerance)||depthTolerance<0)
      throw new RangeError('Curve ribbons need a baked view, an axis, a coverage cutoff in [0, 1], and nonnegative depth tolerance');
    if(!Array.isArray(at)||at.length!==3||!Array.from(at).every(Number.isFinite))
      throw new TypeError('Curve ribbon anchor needs a finite XYZ position');
    const {rect:tile,pivot,unitsPerPixel:units,depthOrigin,yaw,pitch}=metadata.frames[view];
    const {width,height}=tile,[lo,hi]=metadata.encodings.depth.range;
    const frame={anchor:point(at),basis:I.basis(yaw,pitch),units,width,height,x:pivot.x,y:pivot.y};
    const decode={lo,hi,origin:depthOrigin,gray:metadata.depthFormat==='gray',cutoff:alphaCutoff};
    const color=new Uint8Array(width*height*4),normals=images.normal&&new Uint8Array(color.length);
    const values=new Float32Array(width*height).fill(Infinity);
    const src=(x,y)=>((tile.y+y)*metadata.width+tile.x+x)*4;
    let covered=0,left=width,right=-1,top=height,bottom=-1;
    for(let y=0;y<height;y++){
      const base=src(0,y),bytes=images.depth;
      color.set(images.color.subarray(base,base+4*width),y*4*width);
      const pixels=Array.from({length:width},(_,x)=>{
        const i=base+4*x;
        return {alpha:images.color[i+3],red:bytes[i],green:bytes[i+1],blue:bytes[i+2],coverage:bytes[i+3]};
      });
      const row=I.depths(pixels,decode);
      for(let x=0;x<width;x++)if(row[x].valid){
        values[y*width+x]=row[x].value;
        covered++;
        left=Math.min(left,x);right=Math.max(right,x);
        top=Math.min(top,y);bottom=Math.max(bottom,y);
      }
    }
    if(!covered)throw new RangeError('The selected curve ribbon view has no texels at its coverage cutoff');
    const horizontal=axis==='auto'?right-left>=bottom-top:axis==='x';
    const positions=[],uvs=[],indices=[];
    let maxDepthError=0;
    for(let lane=0;lane<(horizontal?height:width);lane++){
      const line=Array.from({length:horizontal?width:height},(_,i)=>{
        const value=values[horizontal?lane*width+i:i*width+lane];
        return {value:Number.isFinite(value)?value:0,valid:Number.isFinite(value)};
      });
      for(const strip of I.split(line,depthTolerance,units)){
        if(indices.length>=750000)throw new RangeError('Curve ribbon exceeds the indexed mesh triangle budget');
        maxDepthError=Math.max(maxDepthError,strip.error);
        const start=positions.length/3;
        for(const {p,u,v} of I.vertices(frame,strip,lane,horizontal)){
          positions.push(...xyz(p));uvs.push(u,v);
        }
        indices.push(start,start+2,start+1,start+2,start+3,start+1);
        if(normals)for(let i=strip.first;i<=strip.last;i++){
          const x=horizontal?i:lane,y=horizontal?lane:i,n=src(x,y);
          if(!images.normal[n+3])continue;
          const rgb=point(images.normal.subarray(n,n+3));
          const encoded=I.normal(frame,strip.slope,horizontal,metadata.normalSpace==='asset',rgb);
          normals.set([...xyz(encoded),255],(y*width+x)*4);
        }
      }
    }
    const mesh=load('SceneMeshes.create')({id,objectId:object,partId:part,positions,uvs,indices,
      materials:[{id:material,texture:{width,height,pixels:color},normal:normals,alphaCutoff:Math.max(1/255,alphaCutoff)}]});
    return {mesh,strips:indices.length/6,covered,maxDepthError,view,axis:horizontal?'x':'y'};
  };
}
