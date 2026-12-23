import {painting} from './portmesh-paint.mjs';
import {point,xyz} from './geometry-values.mjs';

export function creation(I,{Sprite,Mips,simulation:Simulation,pose,read,state,array,every,name,unit,positionsOf,bounds,resolve,layout,channel}){
  const maxEdge=2048,maxTriangles=250000;
  const bytes=value=>value instanceof Uint8Array||value instanceof Uint8ClampedArray;
  const record=row=>row&&Object.getPrototypeOf(row)===Object.prototype;
  const isKey=value=>/^uv\/[1-9]\d*$/.test(value)&&layout(+value.slice(3));
  function readBindings(value) {
    if (value===undefined) return;
    if (!record(value) || Object.entries(value).some(([id,set])=>!channel(id)||!layout(set)))
      throw new TypeError('Material UV bindings need named channels and UV sets from 0 to 31');
    return Object.freeze(Object.fromEntries(Object.entries(value).sort(([a],[b])=>a<b?-1:1)));
  }

  function materialOf({ id, color = 0xffffff, texture: input, normal, roughness, metalness, emission, emissionStrength,
      alphaCutoff = .5, sampling, engraving, mipmaps, simulationLayers, scan, tilesetMaterial } = {}) {
    const texture=Mips.texture(input);
    const { width = 1, height = 1, pixels, indices, palette } = texture ?? {};
    const simulation=simulationLayers===undefined ? undefined :
      Simulation.create(simulationLayers);
    const rules=Mips.settings(mipmaps ?? (simulation||indices||roughness!==undefined||metalness!==undefined||emission||scan ? true : undefined));
    if(simulation&&!rules)throw new TypeError('Simulation layers need semantic material channels');
    if(rules && sampling)throw new TypeError('Choose one texture filter per material');
    if (!name(id) || !Number.isInteger(color) || color < 0 || color > 0xffffff || !unit(alphaCutoff))
      throw new RangeError('Mesh materials need an ID, RGB24 tint, and alpha cutoff in [0,1]');
    if (!Number.isInteger(width)||!Number.isInteger(height)||!I.validSize({width,height}) ||
        texture !== undefined && (!bytes(pixels) || pixels.length !== width * height * 4))
      throw new RangeError('Mesh textures need top-down RGBA8 pixels and dimensions up to 2048');
    if (normal !== undefined && (!bytes(normal) || normal.length !== width * height * 4))
      throw new RangeError('Mesh normal maps need matching top-down RGBA8 pixels');
    const settings = Sprite.tilesetMaterial(tilesetMaterial);
    const tint = [color >> 16, color >> 8 & 255, color & 255];
    const blockTexture = input?.blockTexture;
    if (blockTexture && (rules || sampling || indices || !pixels || blockTexture.width !== width ||
        blockTexture.height !== height || width % 4 || height % 4 ||
        !(blockTexture.blocks instanceof Uint8Array) || blockTexture.blocks.length !== width * height / 2))
      throw new RangeError('BC1 blocks need a matching opaque base-color texture');
    function paint(x, y) {
      if (!pixels) return color;
      const at = (y * width + x) * 4;
      const mode = settings?.alphaMode ?? 'mask';
      if (I.invisible(I.byte(pixels[at+3]),mode==='blend',mode!=='mask',settings?.alphaCutoff??alphaCutoff)) return;
      let ink = 0;
      for (let c = 0; c < 3; c++) ink = ink * 256 + I.colorProduct(pixels[at+c],tint[c]);
      return ink;
    }
    const rgba = settings && pixels && new Uint8Array(pixels.length);
    if (rgba) for (let i=0;i<pixels.length;i+=4) {
      for (let k=0;k<3;k++) rgba[i+k]=I.colorProduct(pixels[i+k],tint[k]);
      rgba[i+3]=pixels[i+3];
    }
    function chain() {
      const pigment=new Uint8Array(width*height*4);
      for(let y=0;y<height;y++)for(let x=0;x<width;x++){
        const ink=paint(x,y);
        if(ink!==undefined)pigment.set([ink>>16,ink>>8&255,ink&255,255],(y*width+x)*4);
      }
      const tintColor=ink=>tint.reduce((value,n,c)=>value*256+I.colorProduct(ink>>((2-c)*8)&255,n),0);
      return Mips.build({width,height,pigment,indices,palette:palette?.map(tintColor),normal,roughness,metalness,emission,emissionStrength,scan},
        {...rules,protect:rules.protect.map(tintColor)});
    }
    return { id, width, height, paint, normal, sampling, engraving, simulation, blockTexture, tint, settings, rgba, ...(rules&&{chain}) };
  }

  function create({ id, objectId = id, partId, positions: authored, uvs: uvInput, uvSets, uvBindings, normals: normalInput, cornerTints, tintBlend, indices, materials, faceMaterials } = {}) {
    if (!name(id) || !name(objectId) || partId !== undefined && !name(partId))
      throw new TypeError('An indexed scene mesh needs nonempty mesh, object and optional part IDs');
    const positions = positionsOf(authored), vertices = positions.length / 3;
    if (!array(uvInput) || uvInput.length !== vertices * 2 || !every(uvInput,unit) ||
        !array(indices) || !indices.length || indices.length % 3 || indices.length / 3 > maxTriangles ||
        !every(indices,n => Number.isSafeInteger(n) && I.withinRange(n,vertices)))
      throw new RangeError('A mesh needs normalized UV pairs and valid indexed triangles');
    if (tintBlend!==undefined && !['multiply','replace','alpha-blend','midpoint'].includes(tintBlend))
      throw new TypeError('Use multiply, replace, alpha-blend, or midpoint tint');
    const tintStride = tintBlend===undefined || tintBlend==='multiply' ? 3 : 4;
    if (cornerTints !== undefined && (!array(cornerTints) || cornerTints.length!==indices.length*tintStride || !every(cornerTints,unit)))
      throw new RangeError('Mesh corner tints need one normalized '+(tintStride===3 ? 'RGB' : 'RGBA')+' row per triangle corner');
    let authoredNormals;
    if (normalInput !== undefined) {
      if (!array(normalInput) || normalInput.length !== positions.length || !every(normalInput, Number.isFinite))
        throw new RangeError('Mesh normals need one finite XYZ triple per indexed vertex');
      authoredNormals = new Float32Array(positions.length);
      for (let i = 0; i < positions.length; i += 3) {
        const row = Array.from(normalInput.slice(i, i + 3));
        if (!Number.isFinite(Math.hypot(...row))) throw new RangeError('Mesh normals exceed the direction budget');
        authoredNormals.set(xyz(I.unitNormal(point(row))), i);
      }
    }
    const bindings=readBindings(uvBindings), layouts=new Map([[0,Float32Array.from(uvInput)]]);
    for (const [key,rows] of Object.entries(uvSets ?? {})) {
      const set=+key;
      if (!isKey('uv/'+key) || !array(rows) || rows.length!==vertices*2 || !every(rows,unit))
        throw new RangeError('Alternate scene UV sets need one normalized pair per vertex');
      layouts.set(set,Float32Array.from(rows));
    }
    if (Object.values(bindings ?? {}).some(set=>!layouts.has(set)))
      throw new RangeError('A scene material channel references a missing UV set');
    const triangles = indices.length / 3;
    if (!Array.isArray(materials) || !materials.length || materials.length > 64 ||
        faceMaterials === undefined && materials.length !== 1 ||
        faceMaterials !== undefined && (!array(faceMaterials) || faceMaterials.length !== triangles ||
          !every(faceMaterials,n => Number.isInteger(n) && I.withinRange(n,materials.length))))
      throw new RangeError('A mesh needs 1 to 64 materials and a material index for each face when using multiple materials');
    const scanSources=materials.some(row=>row?.scan && row.texture?.pixels) && materials.map(row=>{
      if (!row?.scan || !row.texture?.pixels) return row;
      const {roughness,metalness,normal,emission,scan}=row;
      return {...row,texture:{...row.texture,pixels:row.texture.pixels.slice()},
        ...(normal&&{normal:normal.slice()}),...(bytes(roughness)&&{roughness:roughness.slice()}),
        ...(bytes(metalness)&&{metalness:metalness.slice()}),
        ...(emission&&{emission:emission.slice()}),scan:{...scan,
          ...(scan.pixels&&{pixels:scan.pixels.slice(),sourceView:scan.sourceView?.slice()}),
          ...(scan.angles&&{angles:scan.angles.slice()})}};
    });
    const rows = Array.from(scanSources||materials,materialOf);
    if (new Set(rows.map(row => row.id)).size !== rows.length)
      throw new RangeError('Mesh material IDs must be distinct');
    const grouped = rows.map(() => []), used = rows.map((row,index) => ({ ...row,index }));
    for (let triangle = 0; triangle < triangles; triangle++) grouped[faceMaterials?.[triangle] ?? 0].push(triangle);
    const tiles = used.filter(row => grouped[row.index].length).sort((a,b) => b.height-a.height || a.index-b.index);
    const sizes=tiles.map(tile=>I.budget(tile.width,tile.height,!!tile.chain));
    if (I.weightTotal(sizes.map(row=>row.area))>maxEdge**2)
      throw new RangeError('Mesh textures exceed the 2048 × 2048 atlas budget');
    const atlas = Sprite.make(I.atlasWidth(tiles.map(({width:x,height:y})=>({x,y}))),maxEdge), regions = [];
    for (const tile of tiles) regions[tile.index] = atlas.reserve(tile.width,tile.height,tile.paint,{normal:tile.normal,rgba:tile.rgba});
    const uvs = layouts.get(resolve(bindings,'pigment')), source = Uint32Array.from(indices);
    const drawIndices = new Uint32Array(source.length), drawTriangles = new Uint32Array(triangles), semantic=[], blocks=[], tilesetMaterials=[];
    if(I.weightTotal(sizes.map(row=>row.mips))>2**20)
      throw new RangeError('Mesh semantic mipmaps exceed the texel budget');
    let cursor = 0;
    for (const [index,faces] of grouped.entries()) {
      if (!faces.length) continue;
      const offset = cursor;
      for (const face of faces) {
        drawTriangles[cursor / 3] = face;
        drawIndices.set(source.subarray(face*3,face*3+3),cursor);
        cursor += 3;
      }
      const material = rows[index];
      atlas.meshRegion({ points:positions, restPoints:positions, uvs, triangles:drawIndices.subarray(offset,cursor) },
        regions[index], {id:material.id, objectId, partId, materialId:material.id, sampling:material.sampling,
          engraving:material.engraving});
      if (material.settings) tilesetMaterials.push({first:offset,end:cursor,region:regions[index],settings:material.settings});
      if (material.blockTexture) blocks.push({ first:offset, end:cursor, region:regions[index],
        texture:material.blockTexture, tint:material.tint });
      if(material.chain)semantic.push({first:offset,end:cursor,region:regions[index],chain:material.chain(),
        ...(material.simulation&&{simulation:material.simulation,materialId:material.id})});
    }
    const layer = atlas.finish();
    if (cornerTints) {
      const drawTints = new Float32Array(cornerTints.length);
      const span = tintStride*3;
      drawTriangles.forEach((face,i)=>{
        for (let k=0;k<span;k++) drawTints[i*span+k] = cornerTints[face*span+k];
      });
      layer.cornerTints = drawTints;
    }
    if (tintStride===4) layer.tintBlend=tintBlend;
    if(semantic.length)layer.semanticMipmaps=semantic;
    if(tilesetMaterials.length)layer.tilesetMaterials=tilesetMaterials;
    if (blocks.length) layer.blockTextures = { revision:layer.revision, ranges:blocks,
      complete:blocks.reduce((sum,row)=>sum+row.end-row.first,0)===source.length };
    let sourceToDraw;
    if (authoredNormals) {
      layer.cornerNormals=new Float32Array(drawIndices.length*3);
      for(let i=0;i<drawIndices.length;i+=3){
        const ids=drawIndices.subarray(i,i+3);
        if(ids.some(id=>authoredNormals.subarray(id*3,id*3+3).some(Boolean)))
          ids.forEach((id,j)=>layer.cornerNormals.set(authoredNormals.subarray(id*3,id*3+3),(i+j)*3));
      }
      sourceToDraw = new Uint32Array(triangles);
      drawTriangles.forEach((triangle, i) => { sourceToDraw[triangle] = i; });
    }
    layer.sceneMeshId = id;
    const restBounds=bounds(positions);
    const data = { positions, rest:positions, restBounds, uvs, layouts, bindings, indices:source, drawIndices, drawTriangles, layer, regions, revision:0,
      materials:rows.map(row => row.id), ...(tilesetMaterials.length && {tilesetSettings:rows.map(row=>row.settings)}), faceMaterials:faceMaterials && Uint8Array.from(faceMaterials), bounds:restBounds,
      ...(authoredNormals && { authoredNormals, sourceToDraw }),
      ...(cornerTints && {cornerTints:Float32Array.from(cornerTints)}),tintBlend,
      ...(scanSources && {scanSources,scanInfo:new Map()}) };
    return Object.freeze({ id, objectId, partId, vertices, triangles,
      materials:Object.freeze(tiles.map(tile=>tile.id).sort()), [state]:data });
  }

  function depthProxy({id,objectId=id,positions,indices} = {}) {
    const points = positionsOf(positions);
    return create({id,objectId,positions:points,indices,uvs:new Float32Array(points.length / 3 * 2),
      materials:[{id:'proxy'}]});
  }

  function fromObjectTexels(bake, {id,objectId,partId,materialId=id,emissionStrength=1,
      lighting={}} = {}) {
    if (!bake?.cells || !bake.normal || !bake.roughness || !bake.emission)
      throw new TypeError('Use a relightable object texel bake');
    const {width,height,rgba,normal,roughness,metalness,emission,points,uvs,triangles}=bake;
    const mipmaps={ambient:.25,specular:.42,...lighting};
    const mesh=create({id,objectId,partId,positions:points,uvs,indices:triangles,
      materials:[{id:materialId,texture:{width,height,pixels:rgba},normal,roughness,metalness,emission,emissionStrength,mipmaps}]});
    const data=read(mesh), layer=data.layer;
    layer.semanticMipmaps=[{ ...layer.semanticMipmaps[0],objectTexels:true }];
    data.objectTexels={bake,emissionStrength,mipmaps:layer.semanticMipmaps[0].chain.rule};
    return mesh;
  }

  function objectTexelFrame(mesh, frame, expected) {
    const binding=read(mesh).objectTexels, bake=binding?.bake, {w,h,passes}=frame ?? {};
    const {sourceSurface,sourceTriangle:triangles,surfaceSources}=passes ?? {};
    if (!bake || expected && (bake.cells!==expected.cells || bake.triangles!==expected.triangles))
      throw new TypeError('Watch a mesh bound to the same object texel bake');
    if (![w,h].every(Number.isSafeInteger) || !I.validView(w,h) ||
        sourceSurface?.length!==w*h || triangles?.length!==w*h || !Array.isArray(surfaceSources))
      throw new TypeError('Object texel watching needs native-grid source surface passes');
    const ranges=surfaceSources.map(row=>row?.kind==='mesh' && row.asset===mesh.id && row.object===mesh.objectId &&
      (row.part ?? undefined)===mesh.partId ? row.primitive/3 : undefined);
    const drawTriangles=read(mesh).drawTriangles;
    const cellAt=new Int32Array(w*h).fill(-1);
    for (let p=0;p<cellAt.length;p++) {
      const start=ranges[sourceSurface[p]];
      if (!Number.isSafeInteger(start) || !Number.isSafeInteger(triangles[p]) || triangles[p]<0) continue;
      const triangle=drawTriangles[start+triangles[p]];
      if (triangle===undefined) continue;
      let cell=bake.triangleCells?.[triangle];
      if (cell===undefined) {
        const i=bake.triangles[triangle*3]*2;
        cell=I.cellIndex(bake.uvs[i],bake.uvs[i+1],bake.width,bake.height);
      }
      if (bake.cells[cell]) cellAt[p]=cell;
    }
    return {w,h,cellAt};
  }

  function list(world, enabled, additional=[]) {
    if (enabled===false) return [];
    const authored=world.meshes;
    if (authored!==undefined && !Array.isArray(authored))
      throw new RangeError('A scene needs an array of indexed meshes');
    const meshes=additional.length ? (authored??[]).concat(additional) : authored??[];
    if (meshes.length > 32)
      throw new RangeError('A scene supports up to 32 indexed meshes');
    const ids = new Set();
    const sizes=[];
    for (const mesh of meshes) {
      const {layer} = read(mesh);
      sizes.push({x:mesh.triangles,y:layer.width,z:layer.height});
      if (ids.has(mesh.id) || !I.sceneSize(sizes))
        throw new RangeError('Scene meshes need distinct IDs and must fit the scene triangle and texture budgets');
      ids.add(mesh.id);
    }
    return meshes;
  }

  function proxyPlan(world, enabled, toleranceOverride, derived=[]) {
    const definition = world.splatDepthProxies;
    if (enabled === false || definition === false) return null;
    const retained=world.brickSnapshot?.assets?.depthProxies ?? [];
    if (definition===undefined && !derived.length && !retained.length) return null;
    if (definition!==undefined && (!definition || !Array.isArray(definition.meshes)))
      throw new TypeError('Splat depth proxies need an object with a mesh list');
    const tolerance = toleranceOverride ?? definition?.tolerance ?? .03;
    if (!Number.isFinite(tolerance) || tolerance < 0)
      throw new RangeError('Splat proxy depth tolerance must be a finite nonnegative distance');
    const meshes = [...new Set([...list(definition ?? {}),...derived,...retained])];
    return meshes.length ? {meshes:meshes.map(read), tolerance} : null;
  }

  const paint=painting(I,{read,create,pose,unit,bytes,name});
  function layers(world,enabled,additional,scanPaint=world.look?.scanPaint){
    const meshes=list(world,enabled,additional);
    return (enabled===false?meshes:paint.paintMeshes(meshes,scanPaint)).map(mesh=>read(mesh).layer);
  }
  return {...paint,layers,create,depthProxy,fromObjectTexels,objectTexelFrame,list,proxyPlan};
}
