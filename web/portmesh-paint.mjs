export function painting(I,{read,create,pose,unit,bytes,name}){
  const scanPaints=new WeakMap();
  function scanFrame(daylight=true, appearance=0) {
    if (typeof daylight!=='boolean' || !unit(appearance))
      throw new RangeError('Scan shading needs a daylight switch and an appearance weight from 0 to 1');
    return I.scanSettings(daylight,appearance);
  }

  function scanMaterial(mesh,material) {
    const data=read(mesh), raw=data.scanSources?.find(row=>row.id===material && row.scan && row.texture?.pixels);
    if (!raw) throw new RangeError('Unknown registered scan material '+material+' on '+mesh.id);
    if (!data.scanInfo.has(material)) {
      const {width,height,pixels}=raw.texture, {scan}=raw;
      // Bind edits to the registered source, including its captured image and UV geometry.
      let hash=2166136261;
      const update=value=>{
        const input=ArrayBuffer.isView(value) ? new Uint8Array(value.buffer,value.byteOffset,value.byteLength) :
          JSON.stringify(value);
        const string=typeof input==='string';
        for(let offset=0;offset<input.length;offset+=2048){
          const chunk=string?Array.from({length:Math.min(2048,input.length-offset)},(_,i)=>input.charCodeAt(offset+i)):
            Array.from(input.subarray(offset,offset+2048));
          hash=I.registration(chunk,hash);
        }
      };
      for (const value of [[width,height,material,raw.color,raw.alphaCutoff,raw.mipmaps,scan.sourceView,scan.angles],
        data.rest,data.uvs,data.indices,data.faceMaterials,pixels,raw.normal,raw.roughness,raw.emission,scan.pixels])
        if (value!==undefined) update(value);
      data.scanInfo.set(material,Object.freeze({width,height,captured:!!scan.pixels,registration:(hash>>>0).toString(16).padStart(8,'0'),
        ...(scan.pixels&&{sourceView:Object.freeze(scan.sourceView.slice()),
          angles:Object.freeze((scan.angles??[.75,.99]).slice())})}));
    }
    return data.scanInfo.get(material);
  }

  function applyScanPaint(mesh,records) {
    const data=read(mesh), materials=data.scanSources?.slice();
    const seen=new Set();
    for (const row of records) {
      const {material,registration,texels}=row;
      const source=scanMaterial(mesh,material);
      if (registration!==source.registration || seen.has(material) || !Array.isArray(texels) || !texels.length ||
          texels.length>source.width*source.height)
        throw new RangeError('Scan paint needs a unique registered material and bounded texel edits');
      seen.add(material);
      const slot=data.materials.indexOf(material), raw=materials[slot], {width,height}=source;
      let pixels, roughness, normal;
      const touched=new Set();
      for (const {at,pigment,roughness:finish,normal:direction,...extra} of texels) {
        if (!Array.isArray(at) || at.length!==2 || !Array.from(at).every((n,i)=>Number.isInteger(n) && I.withinRange(n,[width,height][i])) ||
            Object.keys(extra).length || pigment===undefined && finish===undefined && direction===undefined ||
            pigment!==undefined && (!Number.isInteger(pigment) || pigment<0 || pigment>0xffffff) ||
            finish!==undefined && !unit(finish) || direction!==undefined && (!Array.isArray(direction) || direction.length!==3 ||
              !Array.from(direction).every(Number.isFinite) || !(Math.hypot(...direction)>1e-8) ||
              !Number.isFinite(Math.hypot(...direction))))
          throw new RangeError('Invalid registered scan texel edit');
        const index=at[1]*width+at[0], offset=index*4;
        if (touched.has(index)) throw new RangeError('Duplicate scan texel edit');
        touched.add(index);
        if (pigment!==undefined) {
          if (!pixels) {
            pixels=raw.texture.pixels.slice();
            const tint=raw.color??0xffffff;
            for (let i=0;i<pixels.length;i+=4) for (let c=0;c<3;c++)
              pixels[i+c]=I.colorProduct(pixels[i+c],tint>>(16-c*8)&255);
          }
          pixels.set([pigment>>16,pigment>>8&255,pigment&255],offset);
        }
        if (finish!==undefined) {
          roughness??=bytes(raw.roughness) ? raw.roughness.slice() :
            new Uint8Array(width*height).fill(I.finishByte(raw.roughness??.65));
          roughness[index]=I.finishByte(finish);
        }
        if (direction!==undefined) {
          normal??=raw.normal?.slice()??new Uint8Array(width*height*4);
          const length=Math.hypot(...direction);
          normal.set([...direction.map(n=>I.normalByte(n,length)),255],offset);
        }
      }
      materials[slot]={...raw,...(pixels&&{color:0xffffff,texture:{...raw.texture,pixels}}),
        ...(roughness&&{roughness}),...(normal&&{normal})};
    }
    const edited=create({id:mesh.id,objectId:mesh.objectId,partId:mesh.partId,positions:data.rest,uvs:data.uvs,
      indices:data.indices,faceMaterials:data.faceMaterials,materials,normals:data.authoredNormals,cornerTints:data.cornerTints,tintBlend:data.tintBlend});
    return data.positions===data.rest ? edited : pose(edited,data.positions);
  }

  function paintMeshes(meshes,asset) {
    if (asset===undefined || asset===false) return meshes;
    if (asset?.format!=='ink-studio/scan-paint' || asset.version!==1 || !Array.isArray(asset.edits) || asset.edits.length>2048)
      throw new TypeError('Expected a version 1 scan paint asset');
    let cache=scanPaints.get(asset);
    if (!cache) scanPaints.set(asset,cache=new WeakMap());
    const groups=new Map();
    for (const row of asset.edits) {
      if (!name(row?.mesh) || !name(row.material) || !meshes.some(mesh=>mesh.id===row.mesh))
        throw new RangeError('Scan paint refers to a missing mesh or material');
      if (!groups.has(row.mesh)) groups.set(row.mesh,[]);
      groups.get(row.mesh).push(row);
    }
    return meshes.map(mesh=>{
      const records=groups.get(mesh.id);
      if (!records) return mesh;
      const revision=read(mesh).revision, previous=cache.get(mesh);
      if (previous?.revision===revision) return previous.edited;
      const edited=applyScanPaint(mesh,records);
      cache.set(mesh,{revision,edited});
      return edited;
    });
  }

  function tileWrapRegion(rect,rule){
    const codes={clamp:0,repeat:2,mirror:3};
    const axes=[I.tile(rect.x,rect.width,rule.repeats[0],rule.offset[0]),
      I.tile(rect.y,rect.height,rule.repeats[1],rule.offset[1])];
    const columns=key=>axes.map(axis=>axis[key]);
    return {start:columns('start'),size:columns('size'),scale:columns('scale'),phase:columns('phase'),
      modes:[codes[rule.u],codes[rule.v]]};
  }

  function bindTileWraps(mesh, byFace) {
    const data=read(mesh), {layer,drawTriangles}=data;
    const ranges=[], byTriangle=new Map();
    for (const {first,end,region} of layer.surfaceCharts) {
      let previous, mapping;
      for (let vertex=first;vertex<end;vertex+=3) {
        const face=layer.featureFaces[vertex/3], candidate=byFace.get(face), rect=candidate?.rect;
        const wrap=rect && I.wrapFits({x:rect.x,y:rect.y,width:rect.width,height:rect.height},region.width,region.height) && candidate;
        if (wrap && wrap!==previous) {
          const {rule}=wrap;
          mapping=tileWrapRegion({...rect,x:rect.x+region.x,y:rect.y+region.y},rule);
        }
        if (wrap) {
          const prior=ranges.at(-1);
          if (wrap===previous && prior.end===vertex) prior.end+=3;
          else ranges.push({first:vertex,end:vertex+3,mapping});
          byTriangle.set(drawTriangles[vertex/3],mapping);
        }
        previous=wrap;
      }
    }
    if (ranges.length) {
      layer.tileWraps=ranges;
      data.tileWraps=byTriangle;
    }
  }

  return {scanFrame,scanMaterial,paintMeshes,bindTileWraps};
}
