import {host} from './portlens-headless.mjs';

const chunk=4096;
const indices=(p,count)=>Array.from({length:Math.min(chunk,count-p)},(_,i)=>i+p);
function pixels(count,read){
  const bytes=new Uint8Array(count*4);
  for(let p=0;p<count;p+=chunk) bytes.set(read(indices(p,count)),p*4);
  return bytes;
}

export function lightingRoom(I,load){
  return async (...args)=>{
    const Geometry=host('material-preview-geometry');
    const HDR=host('../src/hdr-environment'),Rig=host('../src/lighting-room-rig');
    const builtin=name=>globalThis.process.getBuiltinModule(name);
    const path=builtin('path'),fs=builtin('fs'),{createHash}=builtin('crypto'),{Buffer}=builtin('buffer');
    const format = 'ink-studio/lighting-room';
    const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
    const fields = (value, keys) => record(value) && Object.keys(value).every(key => keys.includes(key));
    const integer = (n, lo, hi) => Number.isSafeInteger(n) && lo <= n && n <= hi;
    const hash = value => createHash('sha256').update(value).digest('hex');
    const bytes = data => Buffer.from(data.buffer, data.byteOffset, data.byteLength);
    const dataWire = data => bytes(data).toString('base64');
    function readRig(row, directory, onFile) {
      let rig = row, base = directory;
      if (typeof row === 'string') {
        const file = path.resolve(directory,row);
        onFile(file);
        base = path.dirname(file);
        rig = JSON.parse(fs.readFileSync(file,'utf8'));
      }
      const environment = rig?.environment;
      if (environment?.file !== undefined) {
        if (!fields(environment,['file','name','rotation','exposureEV','background']) ||
            typeof environment.file !== 'string' || !environment.file.trim() ||
            environment.name !== undefined && !Rig.name(environment.name))
          throw new TypeError('Room environment file needs a path and an optional display name');
        const { file, name, ...controls } = environment;
        const location = path.resolve(base,file);
        onFile(location);
        rig = { ...rig, environment: { ...controls,
          source:HDR.embedded(name ?? path.basename(file),load('studio.readRoomEnvironment')(location)) } };
      }
      return Rig.prepare(rig,HDR.unembed);
    }

    function configuration(plan) {
      if (!fields(plan,['format','version','label','source','maps','rigs','selected','carriers','view']) ||
          plan.format !== format || plan.version !== 1 || !Rig.name(plan.label) ||
          (plan.source === undefined) === (plan.maps === undefined))
        throw new TypeError('Supply a version 1 lighting room plan with a material graph source or maps');
      const watches = plan.source === undefined ? plan.maps : { source:plan.source };
      if (plan.maps !== undefined && (!fields(watches,['baseColor','normal','roughness','metalness','emission','opacity']) ||
          !Object.keys(watches).length) || !Object.values(watches).every(watch =>
            fields(watch,['output','map']) && Object.keys(watch).length === 1 && Rig.id(watch.output ?? watch.map)))
        throw new TypeError('Lighting room maps need a graph output or usage');
      const { width = 576, height = 416, textureSize = 512 } = plan.view ?? {};
      if (!fields(plan.view ?? {},['width','height','textureSize']) ||
          !integer(width,160,960) || !integer(height,120,720) || !integer(textureSize,32,1024) || width*height > 600000)
        throw new RangeError('Lighting room exceeds its native grid or texture budget');
      const carriers = plan.carriers ?? ['sphere','plane','cube'];
      if (!Array.isArray(carriers) || !integer(carriers.length,1,3) ||
          !Array.from(carriers).every(name=>['sphere','plane','cube'].includes(name)) ||
          new Set(carriers).size !== carriers.length)
        throw new TypeError('Choose distinct sphere, plane and cube room carriers');
      if (plan.rigs !== undefined && (!Array.isArray(plan.rigs) || plan.rigs.length > 8) ||
          plan.selected !== undefined && !Rig.id(plan.selected))
        throw new TypeError('Lighting room supports up to eight authored rigs and a selected rig ID');
      return { label:plan.label, watches, view:{width,height,textureSize}, carriers };
    }

    function mapData(P, evaluated, limit) {
      const source = evaluated.source;
      const packet = source === undefined ? evaluated : P.materialChannels.valid(source) ?
        Object.fromEntries(Object.entries(source.channels).map(([name, row])=>[name,row.raster])) : { baseColor:source };
      const names = ['baseColor','normal','roughness','metalness','emission','opacity'];
      const selected = Object.fromEntries(Object.entries(packet).filter(([name])=>names.includes(name)));
      if (!Object.keys(selected).length) throw new TypeError('Room material needs one or more lighting channels');
      for (const [name,image] of Object.entries(selected)) {
        if (!P.graphImages.valid(image) || !P.materialChannels.validMap(name,image))
          throw new TypeError('The room needs a matching typed graph image for ' + name);
      }
      const {width,height}=I.dimensions(Object.values(selected).map(({raster:{width,height}})=>({width,height})),limit);
      const count = width*height;
      const resize = image => P.graphImages.resize(image,width,height);
      function rgba(name, fallback) {
        const raster = selected[name] && P.graphImages.toDisplay(resize(selected[name]));
        return pixels(count,indices=>I.rgba(raster?.data??[],raster?.channels??0,indices,fallback));
      }
      const shade = rgba('baseColor',[190,196,199,255]);
      const [rough,metal,opacity] = ['roughness','metalness','opacity'].map(name=>{
        if (!selected[name]) return [];
        const {raster,descriptor} = resize(selected[name]);
        const peak = ({ unorm8:255,unorm16:65535 })[descriptor.precision] ?? 1;
        const out=new Uint8Array(count);
        for(let p=0;p<count;p+=chunk) out.set(I.scalar(raster.data.subarray(p,p+chunk),peak),p);
        return out;
      });
      const values=pixels(count,indices=>I.finish(rough,metal,indices));
      if(opacity.length) for(let p=0;p<count;p+=chunk)
        shade.set(I.shade(shade.subarray(p*4,(p+chunk)*4),opacity.subarray(p,p+chunk)),p*4);
      const maps = { baseColor:shade, finish:values };
      if (selected.emission) maps.emission = rgba('emission',[0,0,0,255]);
      if (selected.normal) {
        const image=resize(selected.normal);
        if (image.descriptor.normalSpace==='world') throw new TypeError('Lighting room needs a tangent-space normal map');
        const normal=P.graphImages.normals.normalOrientation(image,{orientation:'opengl',precision:'float32'});
        const {raster:{data,channels},descriptor} = normal;
        maps.normal=pixels(count,indices=>I.normals(data,channels,indices,descriptor.alpha==='premultiplied'));
      }
      return { width,height,maps:Object.fromEntries(Object.entries(maps).map(([name,data])=>[name,dataWire(data)])),
        hashes:Object.fromEntries(Object.entries(maps).map(([name,data])=>[name,hash(data)])) };
    }

    function carrier(kind,K,toolkit) {
      const { geometry } = Geometry.split(Geometry.load({kind,slot:'material',uvGrid:[1,1]},toolkit,()=>{}),K);
      const { positions, normals, uvs } = geometry, count = positions.length/3, data = Buffer.alloc(count*32);
      for(let p=0;p<count;p+=chunk) {
        const values=I.vertices(positions,normals,uvs,indices(p,count));
        values.forEach((value,c)=>data.writeFloatLE(value,p*32+c*4));
      }
      return { kind,count,data:data.toString('base64') };
    }

    async function createLightingRoom(project, plan, {toolkit = load('studio.load')(),run = {},baseDir = globalThis.process.cwd(),
      onFile = () => {}} = {}) {
      const { KIT: K } = toolkit, config = configuration(plan);
      const rigs = [...Object.keys(Rig.presets).map(Rig.builtin),
        ...Array.from(plan.rigs ?? [],row=>readRig(row,baseDir,onFile))];
      if (new Set(rigs.map(row=>row.id.toLowerCase())).size !== rigs.length)
        throw new RangeError('Lighting room rig IDs need to be distinct');
      const selected = plan.selected ?? rigs[0].id;
      if (!rigs.some(row=>row.id===selected)) throw new RangeError('Unknown selected room rig');
      const evaluated = await project.previewFrame(config.watches,run,{encodeArtifacts:false});
      if (!evaluated.report.passed) throw new RangeError('Material graph assertions failed in the lighting room');
      const material = mapData(K.procedural,evaluated.values,config.view.textureSize);
      return { format,version:1,label:config.label,view:config.view,rigs,selected,material,
        carriers:config.carriers.map(kind=>carrier(kind,K,toolkit)) };
    }

    return createLightingRoom(...args);
  };
}
