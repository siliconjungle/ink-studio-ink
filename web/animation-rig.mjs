import {axes,point,rows,xyz} from './geometry-values.mjs';

// Splats stay in their stage's public typed arrays. Send just the dirty,
// still-owned rows to Ink. Released splats retain their physics transforms.
function update(I,t,indices,stage,free,frames,rest) {
  const {base,D,rows:changed,physicsOwned}=stage,packed=[],live=[],slots=[];
  for(const i of indices) {
    if(free[i]||physicsOwned?.[i])continue;
    const k=i*16;
    slots.push(live.length);
    live.push(i);
    packed.push(base[k],base[k+1],base[k+2],base[k+4],base[k+5],base[k+6],base[k+8],base[k+9],base[k+10]);
    if(frames){
      const j=i*6;
      if(j+6<=frames.length)packed.push(rest[j],rest[j+1],rest[j+2],rest[j+3],rest[j+4],rest[j+5]);
      else packed.push(0,0,0,0,0,0);
    }
  }
  if(!live.length)return;
  const out=I.carry(t,packed,slots,!!frames);
  let p=0;
  for(const i of live) {
    const k=i*16;
    D[k]=out[p++]; D[k+1]=out[p++]; D[k+2]=out[p++];
    D[k+4]=out[p++]; D[k+5]=out[p++]; D[k+6]=out[p++];
    D[k+8]=out[p++]; D[k+9]=out[p++]; D[k+10]=out[p++];
    changed[i>>9]=1;
    if(frames){
      if(i*6+6<=frames.length)for(let j=0;j<6;j++)frames[i*6+j]=out[p+j];
      p+=6;
    }
  }
}

function check(name,indices,names,size) {
  if(!Array.isArray(indices)&&!ArrayBuffer.isView(indices))throw new TypeError('Rig ownership needs splat indices');
  const selected=Array.from(indices);
  if(!selected.every(i=>Number.isSafeInteger(i)&&i>=0&&i<size))throw new RangeError('Invalid rig splat index');
  if(typeof name!=='string'&&!(Number.isSafeInteger(name)&&name>=0&&name<names.length))throw new TypeError('Invalid rig part');
  return selected;
}

export function skeleton(I,setFrames) {
  function create(builder,surface) {
    const ids=Object.create(null),names=['still'],owner=[],rig={names,resolve:null};
    rig.part=name=>ids[name]||(ids[name]=names.push(name)-1);
    rig.has=name=>!!ids[name];
    const id=name=>typeof name==='string'?ids[name]:name;
    const register=name=>typeof name==='number'?name:rig.part(name);
    const emit=surface.emit;
    surface.emit=(solid,start,end)=>{
      if(emit)emit(solid,start,end);
      if(!solid||end<=start)return;
      const override=rig.resolve?rig.resolve(solid):undefined;
      const b=override===undefined?(solid.tag?rig.part(solid.tag):0):override;
      if(b)for(let i=start;i<end;i++)owner[i]=b;
    };
    rig.own=(name,make)=>{
      const start=builder.count(),b=register(name);
      make();
      for(let i=start;i<builder.count();i++)owner[i]=b;
    };
    rig.assign=(name,indices)=>{
      const selected=check(name,indices,names,Infinity);
      if(builder?.count&&!selected.every(i=>i<builder.count()))throw new RangeError('Invalid rig splat index');
      const b=register(name);
      for(const i of selected)owner[i]=b;
      return rig;
    };
    rig.bind=stage=>{
      const n=stage.N,bid=rig.bid=new Uint16Array(n),list=rig.list=[];
      let matrix,dirty;
      function resize(){
        const parts=names.length,old=list.length;
        if(old===parts)return;
        const m=new Float32Array(parts*12),flags=new Uint8Array(parts);
        if(old){m.set(matrix);flags.set(dirty);}
        for(let b=old;b<parts;b++){
          m[b*12]=m[b*12+4]=m[b*12+8]=1;
          list.push(new Int32Array(0));
        }
        matrix=rig.M=m;
        dirty=rig.dirty=flags;
      }
      function rebuild(parts){
        const count=new Int32Array(list.length);
        for(const b of bid)if(b&&(!parts||parts.has(b)))count[b]++;
        for(const b of parts??list.keys())if(b)list[b]=new Int32Array(count[b]);
        count.fill(0);
        for(let i=0;i<n;i++){
          const b=bid[i];
          if(b&&(!parts||parts.has(b)))list[b][count[b]++]=i;
        }
      }
      for(let i=0;i<n;i++)bid[i]=owner[i]>0?owner[i]:0;
      resize();
      rebuild();
      rig.assign=(name,indices)=>{
        const selected=check(name,indices,names,n),b=register(name);
        if(!Number.isSafeInteger(b)||b<0||b>=names.length)throw new RangeError('Invalid rig part');
        if(names.length>65535)throw new RangeError('Rig part budget exceeded');
        resize();
        const affected=new Set([b]);
        for(const i of selected){affected.add(bid[i]);bid[i]=b;}
        rebuild(affected);
        dirty[b]=1;
        return rig;
      };
      stage.rig=rig;
      stage.parts=names;
      rig.st=stage;
      const read=name=>{
        const k=id(name)*12;
        return {axes:axes(matrix.subarray(k,k+9)),offset:{x:matrix[k+9],y:matrix[k+10],z:matrix[k+11]}};
      };
      rig.set=(name,A,o,p)=>{
        const b=id(name);
        if(!b)return;
        const t=I.joint(axes(A),point(o),point(p)),k=b*12;
        for(let i=0;i<9;i++)matrix[k+i]=A[i];
        matrix[k+9]=t.offset.x; matrix[k+10]=t.offset.y; matrix[k+11]=t.offset.z;
        dirty[b]=1;
      };
      rig.child=(name,parent,A,o,local=o)=>{
        const t=I.child(read(parent),axes(A),point(local));
        rig.set(name,rows(t.axes),o,xyz(t.offset));
      };
      rig.at=(name,v)=>xyz(I.at(read(name),point(v)));
      rig.free=new Uint8Array(n);
      const rest=stage.W.splatFootprints?.frames?.slice();
      rig.apply=()=>{
        const frames=rest&&dirty.some(Boolean)?stage.W.splatFootprints.frames.slice():undefined;
        for(let b=1;b<list.length;b++)if(dirty[b]){
          dirty[b]=0;
          update(I,read(b),list[b],stage,rig.free,frames,rest);
        }
        if(frames)setFrames(stage.W,frames);
      };
      rig.box=(name,include)=>{
        const selected=[],base=stage.base;
        for(const i of list[id(name)])if(!include||include(i))selected.push({x:base[i*16],y:base[i*16+1],z:base[i*16+2]});
        const b=I.extent(selected);
        return {lo:xyz(b.lo),hi:xyz(b.hi),c:xyz(b.c),n:b.n};
      };
      return rig;
    };
    return rig;
  }
  create.fromGroups=(stage,groups)=>{
    if(stage.rig)throw new Error('Stage already has a rig; assign groups on the existing rig');
    const rig=create({count:()=>stage.N},{});
    for(const [name,indices] of Object.entries(groups)){
      if(!Array.from(indices).every(i=>Number.isSafeInteger(i)&&i>=0&&i<stage.N))throw new RangeError('Invalid rig splat index');
      rig.assign(name,indices);
    }
    return rig.bind(stage);
  };
  return create;
}
