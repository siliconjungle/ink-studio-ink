// Adapted from Studio kit/p02-curve-bundles and p02-curve-growth.
// Guide, attachment, pose and sampling callbacks use the native KIT contracts.
import {point as pack,xyz} from './geometry-values.mjs';
export function bundles(I,K,Randomness){
  const { procedural } = K;
  const defaults = {
    braid: { count: 3, separation: .31, radius: .32 },
    'twisted-cable': { count: 4, separation: .22, radius: .37 },
    'clumped-hair': { count: 18, separation: .115, radius: .22 },
    'frayed-hem': { count: 21, radius: .17 }
  };
  const number = (value, lo, hi) => Number.isFinite(value) && value >= lo && value <= hi;
  const integer = (value, lo, hi) => Number.isSafeInteger(value) && value >= lo && value <= hi;
  const name = value => typeof value === 'string' && value.length > 0 && value.length <= 120;
  function expect(ok, message) {
    if (!ok) throw new RangeError('Strand bundle: ' + message);
  }

  function frames(guide, samples, count, limit) {
    const stations=I.stations(guide.points.map(pack),samples,guide.length);
    expect((stations.length-1)*count<=limit,'guide samples exceed the segment budget');
    return stations.map(({at,u})=>({...guide.frame(at),u}));
  }

  const frameData=f=>({p:pack(f.p),n:pack(f.N),b:pack(f.B),u:f.u??0});
  function braided(spec, guide, members, separation, random, limit) {
    const count = members.length;
    const handedness = random.sample('braid-hand');
    const { word = I.braidWord(count,handedness),
      repeats = guide.closed ? count : 3, samplesPerCrossing = 12, clearance = 0 } = spec;
    expect(Array.isArray(word) && integer(word.length, 1, 256) && integer(repeats, 1, 128) &&
      integer(samplesPerCrossing, 4, 48) && number(clearance, 0, 100),
      'invalid braid word, repeats, resolution or clearance');
    const braid = procedural.interlace.braid({
      spine: guide, strands: members, word, repeats, spacing: separation, samplesPerCrossing, clearance
    });
    expect(braid.strands.reduce((segments, strand) => segments + strand.path.points.length - 1, 0) <= limit,
      'braid samples exceed the segment budget');
    return braid;
  }

  function twisted(spec, guide, members, separation, phase, limit) {
    const turns = spec.turns ?? (guide.closed ? 3 : 2.5), count = members.length;
    expect(number(turns, -64, 64), 'cable turns must be from -64 to 64');
    expect(!guide.closed || Number.isInteger(turns), 'a closed cable needs a whole number of turns');
    const samples = spec.samples ?? Math.max(40, Math.ceil(Math.abs(turns) * 24));
    expect(integer(samples, Math.max(4, Math.ceil(Math.abs(turns) * 8)), 2048), 'insufficient cable resolution for the requested turns');
    const stations=frames(guide,samples,count,limit).map(frameData);
    return members.map((_,i)=>I.cable(stations,i,count,turns,phase,separation).map(xyz));
  }

  function hair(spec, guide, members, separation, phase, random, limit) {
    const count = members.length;
    const { clumps = Math.min(4, count), tightness = .76, frizz = .27, samples = 48 } = spec;
    expect(integer(clumps, 1, Math.min(24, count)) && number(tightness, 0, 1) &&
      number(frizz, 0, 10) && integer(samples, 8, 512), 'invalid hair clumping, frizz or resolution');
    const stations = frames(guide, samples, count, limit);
    const basis=stations.map(frameData);
    return members.map(member=>{
      const {id,index}=member;
      member.clump=index%clumps;
      return I.hair(basis,index,count,clumps,phase,separation,!!guide.closed,tightness,frizz,
        random.sample([id,'fiber-angle']),random.sample([id,'drift'])).map(xyz);
    });
  }

  function fringe(spec, guide, members, separation, random, limit) {
    const { length = .42, frizz = .72, samples = 16 } = spec, count = members.length;
    const run = separation * (count - 1);
    expect(number(length, 1e-5, 1e4) && number(frizz, 0, 10) && integer(samples, 4, 512),
      'invalid fringe length, frizz or resolution');
    expect(run + (guide.closed ? separation : 0) <= guide.length * (1 + 1e-10), 'fringe root spacing exceeds the guide length');
    expect(samples * count <= limit, 'fringe samples exceed the segment budget');
    return members.map(({ id, index }) => {
      const frame = guide.frame(I.fringeRoot(guide.length,separation,count,index));
      return I.fringe(frameData(frame),pack(frame.T),samples,length,separation,frizz,
        random.sample([id,'curl']),random.sample([id,'tilt']),random.sample([id,'fanning'])).map(xyz);
    });
  }

  function build(spec, guide, limit) {
    const { style = 'braid', id = style, seed = 1, lengthVariation = 0 } = spec;
    expect(Object.hasOwn(defaults, style), 'choose braid, twisted-cable, clumped-hair or frayed-hem');
    const template = defaults[style];
    const { count = template.count,
      separation = template.separation ?? guide.length / (guide.closed ? count : Math.max(1, count - 1)),
      radius = Math.min(100, separation * template.radius) } = spec;
    const cable = style === 'braid' || style === 'twisted-cable';
    expect(name(id) && Number.isSafeInteger(seed) && integer(count, cable ? 2 : 1, style === 'braid' ? 24 : 128) &&
      number(separation, 1e-5, 1e4) && number(radius, style === 'braid' ? 1e-5 : 1e-6, 100) &&
      number(lengthVariation, 0, .9), 'invalid ID, seed, count, separation, radius or length variation');
    const random = Randomness.create(seed).stream('strand-bundle', style);
    const phase = I.phase(random.sample('phase'));
    const members = Array.from({ length: count }, (_, index) => ({ id: id + ':' + index, family: style, index, radius }));
    const braid = style === 'braid' ? braided(spec, guide, members, separation, random, limit) : null;
    const lines = braid ? braid.strands.map(strand => strand.path.points) :
      style === 'twisted-cable' ? twisted(spec, guide, members, separation, phase, limit) :
        style === 'clumped-hair' ? hair(spec, guide, members, separation, phase, random, limit) :
          fringe(spec, guide, members, separation, random, limit);
    const shouldClose = guide.closed && style !== 'frayed-hem';
    const up = guide.frame(0).N, lengths = new Map();
    const strands = members.map((member, index) => {
      const line = lines[index].map(p => p.slice());
      if (shouldClose) line[line.length - 1] = line[0].slice();
      expect(line.every(p => p.every(value => number(value, -1e5, 1e5))), 'strand exceeds world coordinate bounds');
      const {actual,shortened,closed}=I.strand(line.map(pack),lengthVariation,random.sample([member.id,'length']),!!shouldClose);
      expect(actual > 1e-7, 'strand has no usable length');
      lengths.set(member.id, actual);
      return { ...member, length: actual,
        path: { points: shortened ? I.trim(line.map(pack),actual).map(xyz) : line, closed, up: up.slice() } };
    });
    return procedural.data.freeze({ kind: 'bundle-plan', version: 1, style, id, seed, separation, lengthVariation,
      closed: strands.every(strand => strand.path.closed), strands, ...(braid && {
        crossings: braid.crossings.filter(row => row.overDistance <= lengths.get(row.over) && row.underDistance <= lengths.get(row.under)),
        ...(lengthVariation === 0 && { endOrder: braid.endOrder })
      }) });
  }


  return {build};
}
export function growth(I,K,Randomness){
  const {V}=K;
  const limit = 4096, axes = [0,1,2], tau = Math.PI*2;
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const bounded = (n,lo,hi) => Number.isFinite(n) && n>=lo && n<=hi;
  const integer = (n,lo,hi) => Number.isSafeInteger(n) && bounded(n,lo,hi);
  const vector = (value,size,test=Number.isFinite) => Array.isArray(value) && value.length===size && Array.from(value).every(test);
  const unitUV = value => vector(value,2,n=>bounded(n,0,1));
  const point = value => (Array.isArray(value) || ArrayBuffer.isView(value)) &&
    value.length===3 && Array.from(value).every(n=>bounded(n,-1e5,1e5));
  const label = value => typeof value==='string' && value.length>0 && value.length<=128;
  function need(ok,message) {
    if (!ok) throw new RangeError('Surface strand growth: '+message);
  }
  const keys = (value,names) => record(value) && Object.keys(value).every(key=>names.includes(key));

  function frame(sample, fallback) {
    if (!sample) return null;
    const {p,n,bitangent}=sample;
    need(point(p) && point(n) && V.len(n)>1e-9,'a surface sample needs a finite position and nonzero normal');
    const normal=V.norm(n), along=sample.tangent ?? fallback ?? V.perp(normal);
    need(point(along) && (bitangent===undefined || point(bitangent)),'a surface frame needs finite tangent vectors');
    const tangent=V.norm(V.mad(along,normal,-V.dot(along,normal)),V.perp(normal));
    const across=V.cross(normal,tangent);
    return {p:Array.from(p),n:normal,tangent,bitangent:bitangent && V.dot(across,bitangent)<0 ? V.mul(across,-1) : across,
      ...(sample.triangle!==undefined && {triangle:sample.triangle,weights:sample.weights})};
  }

  function uvSurface({mesh,chart,intact}) {
    need((mesh!==undefined)!==(chart!==undefined),'a UV surface needs one mesh or chart');
    need(intact===undefined || typeof intact==='function','intact must be a UV mask function');
    const indexed=mesh===undefined ? undefined : K.sceneMeshes.uvAnchors(mesh,K);
    return {
      anchor(value) {
        const {uv,triangle}=Array.isArray(value) ? {uv:value} : value ?? {};
        need(unitUV(uv) && (triangle===undefined || indexed),'UV roots need normalized coordinates and an optional mesh triangle');
        return {uv:uv.slice(),binding:indexed?.bind(uv,triangle)};
      },
      context(context) {
        if (indexed) return {revision:indexed.revision(),context};
        const carrier=typeof chart==='function' ? chart(context) : chart;
        if (carrier==null) return {context};
        const sample=carrier.sample ?? carrier.samplePointNormal;
        need(typeof sample==='function','a UV chart needs a sampling method');
        return {carrier,sample:uv=>sample.call(carrier,uv),context};
      },
      changed(previous, next) { return !indexed || !!intact || previous.revision!==next.revision; },
      read(anchor,{carrier,sample,context}) {
        const {uv,binding}=anchor;
        if ((intact && !intact(uv,context)) || (carrier?.intact && !carrier.intact(uv))) return null;
        if (indexed) return binding ? frame(indexed.sample(binding)) : null;
        const value=sample?.(uv);
        if (!value || value.tangent!==undefined) return frame(value);
        // For charts that only publish position and normal, estimate the U direction.
        const u=uv[0], probe=[u<.9999 ? u+.0001 : u-.0001,uv[1]];
        const neighbor=sample(probe);
        return frame(value,point(neighbor?.p) && V.len(V.sub(neighbor.p,value.p))>1e-9 ?
          V.mul(V.sub(neighbor.p,value.p),Math.sign(probe[0]-u)) : undefined);
      }
    };
  }

  function meshSurface({binding}) {
    need(binding?.mesh && typeof binding.root==='function' && typeof binding.revision==='function',
      'a mesh root needs a retained attachment binding');
    return {
      anchor({attachment}={}) {
        need(label(attachment),'a mesh root needs an attachment ID');
        return {attachment};
      },
      context() { return binding.revision(); },
      changed(previous,next) { return previous!==next; },
      read(anchor) { return frame(binding.root(anchor.attachment)); }
    };
  }

  function sdfSurface({field,reach=.35,steps=32,minFacing=.35}) {
    const sparse=K.procedural.sparseBricks, spatial=K.procedural.spatial;
    need(field && bounded(reach,.001,100) && integer(steps,4,128) && bounded(minFacing,0,1),
      'an SDF surface needs a field, a bounded reach, and 4 to 128 search steps');
    return {
      anchor(value) {
        const {point:p,normal,tangent}=value ?? {};
        need(point(p) && point(normal) && V.len(normal)>1e-9 && (tangent===undefined || point(tangent)),
          'SDF roots need an XYZ seed point and nonzero outward normal');
        const axis=V.norm(normal);
        return {point:Array.from(p),normal:axis,tangent:tangent ? Array.from(tangent) : V.perp(axis),
          bounds:spatial.boxOf([V.mad(p,axis,-reach),V.mad(p,axis,reach)])};
      },
      context(context,previous) {
        const source=typeof field==='function' ? field(context) : field;
        const current=typeof source?.current==='function' ? source.current() : source;
        const bricks=current?.bricks ?? (sparse.isSnapshot(current) ? current : undefined);
        const surface=bricks ?? current?.trace ?? current;
        need(surface==null || typeof surface.distance==='function','an SDF field needs distance(x,y,z)');
        const dirty=bricks && current?.bounds===previous?.bounds && sparse.sharesBase(bricks,previous?.bricks) ?
          bricks.changesFrom(previous.bricks,{channel:'offset'}) : undefined;
        return {bricks,dirty,bounds:current?.bounds,read:surface && (p=>surface.distance(...p)),
          delta:Math.max(1e-5,Math.min(reach*.1,(bricks?.cell ?? .025)*.12))};
      },
      changed(previous,next,anchor) {
        return !next.dirty || next.dirty.some(box=>spatial.overlap(box,spatial.expand(anchor.bounds,next.delta)));
      },
      read(anchor,{read,bounds,delta}) {
        if (!read) return null;
        const {point:p,normal:axis,tangent}=anchor;
        const at=t=>V.mad(p,axis,t);
        function distance(point) {
          const value=read(point);
          need(Number.isFinite(value),'an SDF query must return a finite distance');
          return value;
        }
        let closest=Infinity, result, before=-reach, lowValue=distance(at(before));
        for (let i=1;i<=steps;i++) {
          const after=reach*(2*i/steps-1), highValue=distance(at(after));
          if (lowValue<=0 && highValue>=0 && (lowValue<0 || highValue>0)) {
            let low=before, high=after;
            for (let j=0;j<18;j++) {
              const mid=(low+high)*.5;
              if (distance(at(mid))<0) low=mid;
              else high=mid;
            }
            const t=lowValue===0 ? before : highValue===0 ? after : (low+high)*.5;
            const root=at(t);
            if (Math.abs(t)<closest && (!bounds || spatial.contains(bounds,root))) {
              const gradient=axes.map(k=>{
                const a=root.slice(), b=root.slice();
                a[k]+=delta;
                b[k]-=delta;
                return (distance(a)-distance(b))/(2*delta);
              });
              if (V.len(gradient)>1e-8 && V.dot(V.norm(gradient),axis)+1e-8>=minFacing) {
                closest=Math.abs(t);
                result=frame({p:root,n:gradient,tangent});
              }
            }
          }
          before=after;
          lowValue=highValue;
        }
        return result ?? null;
      }
    };
  }

  function scatterRoots(scatter, random) {
    if (scatter===undefined) return [];
    need(keys(scatter,['cells','min','max','jitter']),'scatter needs a UV grid');
    const {cells,min=[0,0],max=[1,1],jitter=.85}=scatter;
    need(vector(cells,2,n=>integer(n,1,limit)) && cells[0]*cells[1]<=limit &&
      unitUV(min) && unitUV(max) && min.every((n,i)=>n<max[i]) && bounded(jitter,0,1),'invalid scatter grid bounds or jitter');
    return Array.from({length:cells[0]*cells[1]},(_,i)=>{
      const grid=[i%cells[0],Math.floor(i/cells[0])], id='cell-'+grid.join('-');
      const uv=grid.map((n,k)=>I.scatter(min[k],max[k],n,cells[k],jitter,random.sample([id,k])));
      return {id,uv};
    });
  }

  function grow(builder,host,growth={},appearance={},initialContext={}) {
    if (host?.kind==='mesh') need(keys(host,['kind','binding']),'expected a mesh attachment binding');
    else need(keys(host,['kind','mesh','chart','intact','field','reach','steps','minFacing']) && ['uv','sdf'].includes(host.kind) &&
      (host.kind==='uv' ? host.field===undefined && host.reach===undefined && host.steps===undefined && host.minFacing===undefined :
        host.mesh===undefined && host.chart===undefined && host.intact===undefined),'expected a UV or SDF surface');
    need(keys(growth,['seed','roots','scatter','stitches','segments','length','lean','bend','offset']),'invalid growth settings');
    const {seed=0,roots=[],scatter,stitches=[],segments=7,length=.3,lean=.45,bend=.55,offset=0}=growth;
    const lengths=Array.isArray(length) ? length : [length,length];
    need((Number.isSafeInteger(seed) || label(seed)) && Array.isArray(roots) && Array.isArray(stitches) &&
      roots.length+stitches.length<=limit && (scatter===undefined || host.kind==='uv') &&
      integer(segments,2,32) && vector(lengths,2,n=>bounded(n,.0001,100)) && lengths[0]<=lengths[1] &&
      bounded(lean,-4,4) && bounded(bend,-4,4) && bounded(offset,-100,100),'invalid seed, size, or strand budget');
    const random=Randomness.create(seed).stream('surface-growth');
    const generated=scatterRoots(scatter,random);
    need(roots.length+stitches.length+generated.length<=limit &&
      (roots.length+stitches.length+generated.length)*segments<=K.curveSplats.segmentLimit,'surface growth exceeds the curve budget');
    const adapter={uv:uvSurface,sdf:sdfSurface,mesh:meshSurface}[host.kind](host);
    let source=adapter.context(initialContext), updates;
    const specs=[], ids=new Set();
    let skipped=0;
    function append(id,attachments,{height,lift,heading=0,optional=false}) {
      need(label(id) && !ids.has(id),'strands need distinct IDs');
      ids.add(id);
      const anchors=attachments.map(value=>{
        const anchor=adapter.anchor(value);
        return {...anchor,live:adapter.read(anchor,source)};
      });
      if (anchors.some(anchor=>!anchor.live) && optional) { skipped++; return; }
      need(anchors.every(anchor=>anchor.live),'a strand root is outside its authored surface: '+id);
      if (anchors.length===2 && lift===0) need(V.dist(anchors[0].live.p,anchors[1].live.p)>1e-7,
        'a flat stitch needs distinct endpoints: '+id);
      specs.push({id,anchors,height,lift,heading});
    }
    for (const [index,value] of [...roots,...generated].entries()) {
      const root=Array.isArray(value) ? {uv:value} : value;
      const address={uv:['uv','triangle'],sdf:['point','normal','tangent'],mesh:['attachment']};
      need(keys(root,['id','heading','length',...address[host.kind]]),'invalid root coordinate or appearance');
      const id=root.id ?? 'root-'+index;
      need(label(id),'a root needs a stable ID');
      const height=root.length ?? lengths[0]+(lengths[1]-lengths[0])*random.sample([id,'length']);
      const heading=root.heading ?? tau*random.sample([id,'heading']);
      need(bounded(height,.0001,100) && bounded(heading,-1e6,1e6),'invalid root length or heading');
      append(id,[root],{height,heading,optional:index>=roots.length});
    }
    for (const [index,row] of stitches.entries()) {
      need(keys(row,['id','from','to','lift']),'a stitch needs two surface anchors and an optional lift');
      const {id='stitch-'+index,from,to,lift=.045}=row;
      need(bounded(lift,0,100),'invalid stitch lift');
      append(id,[from,to],{lift});
    }
    need(specs.length,'no growth roots land on the surface');
    const byId=new Map(specs.map(spec=>[spec.id,spec]));
    function strandPose(spec, sites) {
      const [a,b]=sites;
      const frame=s=>({p:pack(s.p),n:pack(s.n),b:pack(s.bitangent),u:0});
      const config={offset,lean,bend,height:spec.height??0,heading:spec.heading??0,lift:spec.lift??0,bridge:!!b};
      const points=I.grow(frame(a),pack(a.tangent),frame(b??a),config,segments).map(xyz);
      return {points,up:a.tangent};
    }
    const threads=specs.map(spec=>({id:spec.id,path:strandPose(spec,spec.anchors.map(anchor=>anchor.live))}));
    const binding=K.curveSplats.bind(builder,{kind:'textile',plan:{threads}},(rest,{samples,map})=>{
      const sites=samples.get(rest.id), spec=byId.get(rest.id);
      if (!sites.every(Boolean)) return {points:rest.points,active:Array(segments).fill(false)};
      const target=strandPose(spec,sites);
      if (!map) return target;
      const mapped=rest.points.map(map);
      const from=V.sub(target.points[0],mapped[0]);
      const to=sites.length===2 ? V.sub(target.points.at(-1),mapped.at(-1)) : from;
      return {up:target.up,points:I.remap(mapped.map(pack),pack(from),pack(to),segments).map(xyz)};
    },appearance);
    const rootCount=specs.reduce((count,row)=>count+row.anchors.length,0);
    updates={sampled:rootCount,reused:0,detached:0,reattached:0};
    function pose(world,context={}) {
      const sampled=adapter.context({world,...context},source), report={sampled:0,reused:0,detached:0,reattached:0};
      const samples=new Map(specs.map(spec=>[spec.id,spec.anchors.map(anchor=>{
        if (!adapter.changed(source,sampled,anchor)) { report.reused++; return anchor.live; }
        report.sampled++;
        const live=adapter.read(anchor,sampled);
        if (anchor.live && !live) report.detached++;
        if (!anchor.live && live) report.reattached++;
        return live;
      })]));
      const result=binding.pose(world,{...context,samples});
      for (const spec of specs) spec.anchors.forEach((anchor,i)=>{anchor.live=samples.get(spec.id)[i];});
      source=sampled;
      updates=report;
      return result;
    }
    function describe(samples,counts) {
      return {kind:host.kind,seed,skipped,updates:{...counts},strands:specs.map(({id,anchors})=>{
        const sites=samples?.get(id) ?? anchors.map(anchor=>anchor.live);
        return {id,attached:sites.every(Boolean),roots:anchors.map(({uv,point,normal,attachment},i)=>{
          const live=sites[i];
          return {...(attachment ? {attachment} : uv ? {uv:uv.slice()} : {seedPoint:point.slice(),seedNormal:normal.slice()}),
            ...(samples && !live && anchors[i].live && {restPoint:anchors[i].live.p.slice()}),
            ...(live && {point:live.p.slice(),normal:live.n.slice(),
              ...(live.triangle!==undefined && {triangle:live.triangle,weights:live.weights.slice()})})};
        })};
      })};
    }

    function poseOnMesh(world,mesh,map) {
      // The destination is a geometry-only pose of the same indexed mesh.
      const target=uvSurface({...host,mesh}), context=target.context({world});
      const counts={sampled:rootCount,reused:0,detached:0,reattached:0};
      const samples=new Map(specs.map(({id,anchors})=>[id,anchors.map(anchor=>{
        const live=target.read(anchor,context);
        if (anchor.live && !live) counts.detached++;
        if (!anchor.live && live) counts.reattached++;
        return live;
      })]));
      binding.pose(world,{world,samples,map},{isolated:true});
      return describe(samples,counts);
    }
    return {...binding,pose,snapshot:()=>describe(undefined,updates),mesh:host.mesh,
      ...(host.mesh && {poseOnMesh}),post:(dt,time,stage,clock)=>pose(stage.W,{dt,time,stage,clock})};

  }


  return grow;
}
