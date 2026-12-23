import {component} from './portgraph-vectors.mjs';

const descriptions={rgb8:'display RGB(A) in byte levels [0,255]',srgb:'display sRGB(A) in [0,1]',
  'srgb-linear':'linear sRGB(A)',pixels:'top-left pixel coordinates',uv:'normalized top-left UV coordinates',
  worldPosition:'world XYZ position',pixelCount:'positive integer pixel count',cameraGrid:'camera grid with view and viewport',
  axialDepth:'positive axial camera depth',displayRaster:'display RGB(A) raster in byte levels',
  linearRaster:'linear RGB(A) raster with unit alpha'};
function check(type,ok){
  if(!ok)throw new TypeError('Expected '+descriptions[type]);
}
const count=x=>Number.isSafeInteger(x)&&x>0;
const positive=x=>Number.isFinite(x)&&x>0;
const dimensions=o=>count(o?.width)&&count(o.height)&&count(o.width*o.height);
const list=a=>Array.isArray(a)||ArrayBuffer.isView(a)&&typeof a.length==='number';
function all(a,fn){
  for(let i=0;i<a.length;i++)if(!fn(a[i]))return false;
  return true;
}
function policy(mode){
  if(mode!=='clamp'&&mode!=='error')throw new RangeError('Display RGB needs clamp or error for out-of-range values');
}
function rasterChannels(source,linear){
  const type=linear?'displayRaster':'linearRaster';
  check(type,dimensions(source)&&list(source.data));
  const {width,height,data,colorSpace}=source,n=source.channels??data.length/(width*height);
  const bytes=data instanceof Uint8Array||data instanceof Uint8ClampedArray;
  check(type,count(n)&&n<=4&&data.length===width*height*n);
  if(linear){
    check(type,colorSpace!=='srgb-linear'&&(bytes||all(data,v=>Number.isFinite(v)&&v>=0&&v<=255)));
  }else{
    check(type,!bytes&&colorSpace!=='srgb'&&(n===3||n===4)&&all(data,Number.isFinite));
    if(n===4)for(let i=3;i<data.length;i+=4)check(type,data[i]>=0&&data[i]<=1);
  }
  if(n!==3&&n!==4)throw new TypeError('Colour conversion needs RGB or RGBA raster channels');
  if(width>8192||height>8192||width*height>16777216)throw new RangeError('Colour conversion exceeds the raster dimensions budget');
  return n;
}
export function conversions(K,{typed,choose,need,valid,binary,colors}){
  function point(type,a){
    check(type,valid(type==='worldPosition'?'vec3':'vec2',a));
    return a;
  }
  function display(v,n,mode){
    const value=K.add(0,K.multiply(n,K.encode(v)));
    if(!Number.isFinite(value))throw new RangeError('Color conversion needs finite RGB components');
    if(mode==='error'&&K.outside(value,n))throw new RangeError('RGB component '+value+' is outside [0, '+n+']');
    return K.clamp(value,0,n);
  }
  function tuple(source,type,fn,alpha){
    check(type,valid(type,source));
    const result=[fn(source[0]),fn(source[1]),fn(source[2])];
    if(source.length===4)result.push(alpha(source[3]));
    return result;
  }
  const linear=a=>tuple(a,'srgb',v=>K.add(0,K.decode(v)),K.exact);
  function encoded(a,mode='clamp'){
    policy(mode);
    return tuple(a,'srgb-linear',v=>display(v,1,mode),K.exact);
  }
  function raster({source,outOfRange='clamp'},toLinear){
    const channels=rasterChannels(source,toLinear),{width,height,data,pivot}=source;
    if(!toLinear)policy(outOfRange);
    const result=toLinear?new Float32Array(data.length):new Uint8Array(data.length);
    for(let i=0;i<data.length;i+=channels){
      for(let j=i;j<i+3;j++)result[j]=toLinear?K.add(0,K.decode(K.fromByte(data[j]))):K.round(display(data[j],255,outOfRange));
      if(channels===4)result[i+3]=toLinear?K.fromByte(data[i+3]):K.toByte(data[i+3]);
    }
    return {value:{width,height,channels,data:result,colorSpace:toLinear?'srgb-linear':'srgb',
      ...(pivot!==undefined&&{pivot:point('pixels',pivot).slice()})}};
  }
  function color(node){
    const type=node.type;
    need(type,colors,'fn.color');
    const srgb=type==='srgb',other=srgb?'srgb-linear':'srgb';
    const intoLinear=a=>srgb?linear(a):a;
    return choose(node,'fn.color',{
      compose:typed(type,{r:'number',g:'number',b:'number',alpha:{type:'unitScalar',default:1}},
        ({r,g,b,alpha})=>[r,g,b,alpha]),
      convert:typed(type,{a:other},({a})=>srgb?encoded(a):linear(a)),
      component:typed('number',{a:type,index:'integer'},component),
      luminance:typed('number',{a:type},({a})=>K.luminance(...intoLinear(a).slice(0,3))),
      mix:typed(type,{...binary(type),t:'unitScalar'},({a,b,t})=>{
        if(t===0)return a;
        if(t===1)return b;
        const ar=intoLinear(a),br=intoLinear(b),[alpha,right]=K.alpha(a[3]??1,b[3]??1,t);
        const rgb=[0,1,2].map(i=>alpha?K.lerp(ar[i],br[i],K.divide(right,alpha)):0);
        if(a.length!==3||b.length!==3)rgb.push(alpha);
        return srgb?encoded(rgb):rgb;
      })
    },'mix');
  }
  function gridPoint({point:a,width,height},uv){
    check('pixelCount',count(width)&&count(height));
    const [x,y]=point(uv?'pixels':'uv',a);
    return uv?[K.divide(x,width),K.divide(y,height)]:point('pixels',[K.multiply(x,width),K.multiply(y,height)]);
  }
  function pose(g){
    check('cameraGrid',dimensions(g)&&list(g.view)&&g.view.length===16&&all(g.view,Number.isFinite)&&
      positive(g.tangent)&&typeof g.ortho==='boolean'&&positive(g.clipNear)&&positive(g.clipFar)&&g.clipFar>g.clipNear);
    const v=g.view,axis=i=>[v[i],v[i+4],v[i+8]],right=axis(0),up=axis(1),back=axis(2);
    const eye=[0,4,8].map(i=>K.eye(v[i],v[i+1],v[i+2],v[12],v[13],v[14]));
    if(!eye.every(Number.isFinite))throw new RangeError('Camera lens: pose requires a finite eye and camera axes');
    if(![right,up,back].every(a=>K.orthogonal(K.dot(a,a),1))||!K.orthogonal(K.dot(right,up),0)||
      !K.orthogonal(K.dot(right,back),0)||!K.orthogonal(K.dot(up,back),0)||K.dot(K.cross(right,up),back)<=.9999)
      throw new RangeError('Camera lens: pose axes must be right-handed and orthonormal');
    return {eye,right,up,back};
  }
  function project({point:a,grid}){
    const {eye,right,up,back}=pose(grid),{width,height,tangent,ortho,clipNear,clipFar}=grid;
    const relative=point('worldPosition',a).map((v,i)=>K.subtract(v,eye[i]));
    const depth=K.negate(K.dot(relative,back));
    if(!positive(depth))throw new RangeError('Point is at or behind the camera plane');
    const f=K.focal(height,tangent,ortho?1:depth);
    const x=K.project(width,K.dot(relative,right),f),y=K.project(height,K.negate(K.dot(relative,up)),f);
    const value=point('pixels',[x,y]);
    return {value,uv:gridPoint({point:value,width,height},true),depth,
      visible:K.visible(depth,clipNear,clipFar,x,y,width,height)};
  }
  function unproject({point:a,depth,grid}){
    const [x,y]=point('pixels',a),{eye,right,up,back}=pose(grid),{width,height,tangent,ortho}=grid;
    const f=K.focal(height,tangent,1),u=K.ray(x,width,f),v=K.ray(K.subtract(height,y),height,f);
    const axial=ortho?1:K.axial(u,v);
    check('axialDepth',positive(depth));
    return {value:point('worldPosition',eye.map((e,i)=>K.world(e,u,v,right[i],up[i],back[i],axial,depth,ortho)))};
  }
  return {color,runs:{
    'coord.pixelToUV':args=>({value:gridPoint(args,true)}),
    'coord.uvToPixel':args=>({value:gridPoint(args,false)}),
    'coord.project':project,'coord.unproject':unproject,
    'color.toLinear':({source})=>({value:linear(source)}),
    'color.toDisplay':({source,outOfRange})=>({value:encoded(source,outOfRange)}),
    'color.fromRGB8':({source})=>({value:tuple(source,'rgb8',v=>K.add(0,K.fromByte(v)),K.fromAlpha)}),
    'color.toRGB8':({source})=>({value:tuple(source,'srgb',v=>K.add(0,K.toByte(v)),K.toByte)}),
    'color.rasterToLinear':args=>raster(args,true),
    'color.rasterToDisplay':args=>raster(args,false)
  }};
}
