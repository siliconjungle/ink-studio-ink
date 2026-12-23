export function meshes({ink,load},{view,output,tuple,bounded,raster,rgba:asRgba,field,sample,createSampler,paint}){
  const M=ink('portpixel_mesh');
  const int=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
  const fraction=n=>Number.isFinite(n)&&n>=0&&n<=1;
  const coordinates=(rows,n)=>Array.isArray(rows) && int(rows.length,n,16384) && Array.from(rows).every(p=>tuple(p,2,bounded));

  function controlIndices(from,to,triangles) {
    if (!coordinates(from,3) || !coordinates(to,3) || from.length!==to.length ||
        !(Array.isArray(triangles) || ArrayBuffer.isView(triangles)))
      throw new TypeError('Mesh warp needs matching 2D landmarks and indexed triangles');
    const indices=Array.isArray(triangles[0]) ? triangles.flatMap(t=>{
      if (!tuple(t,3,Number.isSafeInteger)) throw new TypeError('Warp faces must be triangles');
      return t;
    }) : triangles;
    if (!int(indices.length,3,98304) || indices.length%3 ||
        !Array.from(indices).every(i=>int(i,0,to.length-1)))
      throw new RangeError('Mesh warp needs valid bounded triangle indices');
    for (let i=0;i<indices.length;i+=3) {
      const a=indices[i],b=indices[i+1],c=indices[i+2];
      if (a===b || b===c || a===c) throw new RangeError('Warp triangles need distinct vertices');
    }
    return indices;
  }

  function triangular(from,to,indices,{width,height}) {
    const data=new Float32Array(width*height*3);
    let work=0;
    const point=([x,y])=>({x,y,z:0});
    const input=from.map(point),target=to.map(point);
    for(let i=0;i<indices.length;i+=3){
      const a=indices[i],b=indices[i+1],c=indices[i+2];
      const face=M.face(target[a],target[b],target[c],width,height);
      if(!face.work)continue;
      work+=face.work;
      if(work>64e6)throw new RangeError('Mesh warp exceeds its triangle visit budget');
      for(let y=face.y.lo;y<=face.y.hi;y++)for(let x=face.x.lo;x<=face.x.hi;x++){
        const hit=M.sample(face,x,y,input[a],input[b],input[c]);
        if(hit.z)data.set([hit.x,hit.y,1],(y*width+x)*3);
      }
    }
    return raster(width,height,3,data);
  }

  function mesh(source,{from,to,triangles}={},settings={}) {
    view(source);
    const field=triangular(from,to,controlIndices(from,to,triangles),output(source,settings));
    return {value:sample(source,field,settings),field};
  }

  function grid(source,{columns,rows,points}={},settings={}) {
    if (!int(columns,2,128) || !int(rows,2,128) || !coordinates(points,4) || points.length!==columns*rows)
      throw new RangeError('Grid warp needs a row-major lattice of 2D landmarks');
    const layout=load('TexturedSurface.grid')({segments:[columns-1,rows-1],point:(u,v)=>[u,v,0]});
    const from=Array.from({length:points.length},(_,i)=>[layout.uvs[i*2],layout.uvs[i*2+1]]);
    return mesh(source,{from,to:points,triangles:layout.triangles},settings);
  }

  function morph(a,b,{from,to,triangles}={},amount=.5,settings={}) {
    view(a); view(b);
    if (!fraction(amount)) throw new RangeError('Morph amount must be from zero to one');
    const indices=controlIndices(from,to,triangles);
    const {width,height}=output(a,settings);
    if (amount===0 || amount===1) {
      const endpoint=amount===0 ? a : b;
      return endpoint.width===width && endpoint.height===height ? asRgba(endpoint) :
        sample(endpoint,field({width,height}),settings);
    }
    const rgba=new Uint8Array(width*height*4);
    const atA=createSampler(a,settings),atB=createSampler(b,settings), x=new Float64Array(4),y=new Float64Array(4),z=new Float64Array(4);
    const blended=from.map((p,i)=>p.map((n,k)=>M.mix(n,to[i][k],amount)));
    const aData=triangular(from,blended,indices,{width,height}).data;
    const bData=triangular(to,blended,indices,{width,height}).data;
    for (let p=0;p<width*height;p++) {
      const i=p*3;
      if (!aData[i+2]) continue;
      atA(aData[i],aData[i+1],x); atB(bData[i],bData[i+1],y);
      for(let c=0;c<4;c++)z[c]=M.mix(x[c],y[c],amount);
      paint(rgba,p*4,z);
    }
    return raster(width,height,4,rgba);
  }

  return {mesh,grid,morph};
}
