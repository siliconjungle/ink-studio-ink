import {point,xyz} from './geometry-values.mjs';

export function navigation(I,load){
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const id=value=>typeof value==='string'&&/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$/.test(value)&&
    !['constructor','prototype','__proto__'].includes(value);
  const integer=(v,min,max)=>Number.isSafeInteger(v)&&v>=min&&v<=max;
  const overlap=(a,b)=>load('KIT.procedural.spatialDependencies.overlaps')(a,b);
  const eps=1e-8;
  const horizontal=(a,b)=>I.horizontal(point(a),point(b));

  function createFlow(options){
    check(record(options)&&Object.keys(options).every(key=>['maxFields','maxCells'].includes(key)),
      'Invalid navigation flow field settings');
    const {maxFields=8,maxCells=50000}=options;
    check(Number.isSafeInteger(maxFields)&&maxFields>=1&&maxFields<=64&&
      Number.isSafeInteger(maxCells)&&maxCells>=1&&maxCells<=250000,'Invalid navigation flow cache budget');
    const caches=new WeakMap(), work={builds:0,hits:0,invalidated:0};
    let revision=0;

    function include(area,p,pad){
      Object.assign(area,I.include({min:area.min,max:area.max},p[0],p[2],pad));
    }
    function links(map,p,visit){
      const edges=[];
      for(const index of map.near(p)){
        const node=map.node(index);
        visit?.(node.p);
        const weight=map.sampler.edge(node.p,p);
        if(Number.isFinite(weight))edges.push([index,weight]);
      }
      return edges;
    }
    function destination(map,end){
      const {profile,pad}=map;
      let cache=caches.get(profile);
      if(!cache)caches.set(profile,cache=new Map());
      const key=end[0]+','+end[2], found=cache.get(key);
      if(found){
        work.hits++;
        cache.delete(key);
        cache.set(key,found);
        return {entry:found,cached:true};
      }
      const area={axes:'xz',min:[Infinity,Infinity],max:[-Infinity,-Infinity]};
      include(area,end,pad);
      const passable=Number.isFinite(map.sampler.pin(end));
      const seeds=passable?links(map,end,p=>include(area,p,pad)):[];
      const entry={end,area,passable,revision,field:load('KIT.procedural.routes.travelCosts')(seeds,maxCells)};
      cache.set(key,entry);
      work.builds++;
      if(cache.size>maxFields)cache.delete(cache.keys().next().value);
      return {entry,cached:false};
    }
    function invalidate(profiles,areas){
      revision++;
      for(const profile of profiles){
        const cache=caches.get(profile);
        if(!cache)continue;
        for(const [key,entry] of cache){
          if(!areas||areas.some(area=>overlap(area,entry.area))){
            cache.delete(key);
            work.invalidated++;
          }else entry.revision=revision;
        }
      }
    }
    function report(profiles){
      let cached=0;
      for(const profile of profiles)cached+=caches.get(profile)?.size??0;
      return {revision,cached,...work};
    }
    function sample(map,start,end,{direct,trace}){
      if(!Number.isFinite(map.sampler.pin(start)))return {status:'blocked-pin'};
      const {entry,cached}=destination(map,end), {field}=entry, settled=field.settled;
      const outcome=(status,detail={})=>({status,...detail,
        flow:{revision:entry.revision,cached,settled:field.settled,expanded:field.settled-settled}});
      if(!entry.passable)return outcome('blocked-pin');
      if(horizontal(start,end)<=eps)
        return outcome('ok',{cost:0,next:null,direction:[0,0,0],...(trace&&{path:[start]})});
      const origins=new Map(links(map,start));
      let cost=direct?map.sampler.edge(start,entry.end):Infinity, first=null;
      function candidate(row){
        if(!row||!origins.has(row.i))return;
        const result=I.candidate(row.value,origins.get(row.i),cost,row.i,first??0,first!==null);
        if(result.a){cost=result.b;first=row.i;}
      }
      for(const i of origins.keys())candidate(field.at(i));
      if(!origins.size&&!Number.isFinite(cost))return outcome('unreachable');
      const status=field.advance((i,visit)=>map.neighbors(i,(node,weight)=>{
        include(entry.area,node.p,map.pad);
        visit(node.index,weight);
      }),bound=>bound>cost,candidate);
      if(status==='budget')return outcome('budget',{reason:'cells'});
      if(!Number.isFinite(cost))return outcome('unreachable');
      const waypoint=i=>i===null?entry.end:map.node(i).p;
      let next=waypoint(first);
      if(first!==null&&horizontal(start,next)<=eps)next=waypoint(field.at(first).next);
      const direction=xyz(I.direction(point(start),point(next)));
      if(!trace)return outcome('ok',{cost,next,direction});
      const path=[start];
      for(let i=first;i!==null;i=field.at(i).next){
        const p=waypoint(i);
        if(horizontal(path.at(-1),p)>eps)path.push(p);
        if(path.length>4096)return outcome('budget',{reason:'points'});
      }
      if(horizontal(path.at(-1),entry.end)>eps)path.push(entry.end);
      return outcome('ok',{cost,path});
    }
    return Object.freeze({sample,invalidate,report});
  }

  // The queue retains mutable JS storage between terrain callbacks.
  // Ink decides which entry moves on each sift.
  function queue(){
    const items=[];
    return {
      get size(){return items.length;},
      push(value){
        let i=items.length;
        while(i>0){
          const above=I.parent(i);
          if(!I.rise(value,items[above]))break;
          items[i]=items[above];i=above;
        }
        items[i]=value;
      },
      pop(){
        const first=items[0],last=items.pop();
        if(items.length){
          let i=0;
          for(;;){
            const left=I.left(i);
            if(left>=items.length)break;
            const move=I.sink(last,items[left],items[left+1]??items[left]);
            if(!move)break;
            const child=left+move-1;
            items[i]=items[child];i=child;
          }
          items[i]=last;
        }
        return first;
      }
    };
  }

  function appended(before,after,area){
    const matches=Array.from({length:Math.min(before.length,after.length)},(_,i)=>before[i]===after[i]);
    const values=I.appended(matches,before.length,after.length).map(i=>i<before.length?before[i]:after[i-before.length]);
    return values.map(area).filter(Boolean);
  }

  function create(config,optionsFor){
    const {bounds,cell=.25,tiles}=config;
    const {size=16,maxTiles=512,maxProfiles=16,maxVisits=100000,flowFields}=tiles;
    check(record(tiles)&&Object.keys(tiles).every(key=>['size','maxTiles','maxProfiles','maxVisits','flowFields'].includes(key))&&
      integer(size,4,64)&&integer(maxTiles,4,4096)&&integer(maxProfiles,1,64)&&integer(maxVisits,1,500000),
    'Invalid navigation tile settings');
    const flow=flowFields===undefined?null:createFlow(flowFields);
    const [x0,,z0]=bounds.min,[x1,,z1]=bounds.max;
    const grid=I.grid(x0,z0,x1,z1,cell,size),{nearLimit}=grid;
    check(grid.valid&&[...bounds.min,...bounds.max].every(n=>Math.abs(n)<=1e6),'Invalid tiled navigation lattice');
    const sourceNames=[...new Set(['bed','support','clearance','water','wear'].map(key=>config[key]).filter(name=>typeof name==='string'))];
    const profiles=new Map(),proofs=new WeakMap();
    const inDomain=p=>load('KIT.world.fields.zone')(p,bounds);
    const owner=p=>{const {a,b}=I.owner(grid,point(p));return a+','+b;};
    let current,sources,invalidated=[],serial=0,frame;

    function bind(query){
      if(query===current)return frame;
      const resolved=sourceNames.map(name=>query.navigationSource(name));
      const dirty=[];
      let global=false;
      if(sources)for(let i=0;i<resolved.length;i++){
        const source=resolved[i], old=sources[i];
        if(source.key===old.key)continue;
        const changes=source.changes?.(old.key);
        if(!changes){global=true;break;}
        dirty.push(...changes);
      }
      if(global||dirty.length){
        invalidated=[];
        for(const [key,profile] of profiles)for(const [name,tile] of profile.tiles)
          if(global||dirty.some(area=>overlap(area,tile.area))){
            profile.tiles.delete(name);
            invalidated.push({tile:name,profile:key});
          }
        flow?.invalidate(profiles.values(),global?null:dirty);
      }
      current=query;
      sources=resolved;
      frame=Object.freeze({route:(from,to,spec)=>route(query,from,to,spec),
        ...(flow&&{flow:(from,to,spec)=>flowSample(query,from,to,spec)}),
        valid:(from,points,cursor,goal,spec)=>valid(query,from,points,cursor,goal,spec),
        safeEnd:(from,points,cursor,spec)=>safeEnd(query,from,points,cursor,spec),
        remainingCost:(from,points,cursor,spec)=>remainingCost(query,from,points,cursor,spec),
        report:()=>{
          bind(query);
          return {tileCells:size,cached:[...profiles.values()].reduce((n,row)=>n+row.tiles.size,0),invalidated,
            ...(flow&&{flowFields:flow.report(profiles.values())})};
        }});
      return frame;
    }
    function profileFor({radius=.13,maxWade=.16,maxSlope=.9,exclude}={}){
      check(Number.isFinite(radius)&&radius>0&&radius<=1e4&&Number.isFinite(maxWade)&&maxWade>=0&&
        (maxSlope===Infinity||Number.isFinite(maxSlope)&&maxSlope>=0)&&(exclude===undefined||id(exclude)),
      'Invalid tiled navigation profile');
      const key=JSON.stringify([radius,maxWade,maxSlope,exclude]);
      let profile=profiles.get(key);
      profiles.delete(key);
      if(!profile)profile={id:++serial,spec:{radius,maxWade,maxSlope,exclude},tiles:new Map()};
      profiles.set(key,profile);
      if(profiles.size>maxProfiles)profiles.delete(profiles.keys().next().value);
      return profile;
    }
    function access(query,spec){
      bind(query);
      const profile=profileFor(spec), options=optionsFor(query,profile.spec);
      const sampler=load('KIT.procedural.routes.terrainSampler')({...options,sampleStep:grid.sampleStep,
        keepOut:(x,z,y)=>y<bounds.min[1]||y>bounds.max[1]});
      const touched=new Set(),built=new Set();
      function node(index){
        const {col:i,row:j,u,w:v,px:x,pz:z}=I.tile(grid,index),name=u+','+v;
        const saved=profile.tiles.get(name);
        let tile=saved;
        profile.tiles.delete(name);
        if(!tile){
          const pad=I.pad(grid,profile.spec.radius);
          tile={name,revision:++serial,points:new Map(),edges:new Map(),
            area:{axes:'xz',...I.bounds(grid,u,v,pad)}};
          built.add(name);
        }
        profile.tiles.set(name,tile);
        touched.add(name);
        if(profile.tiles.size>maxTiles)profile.tiles.delete(profile.tiles.keys().next().value);
        if(!tile.points.has(index)){
          tile.points.set(index,{index,i,j,p:[x,options.height(x,z),z],tile});
        }
        return tile.points.get(index);
      }
      function edge(a,b){
        if(a.index>b.index)[a,b]=[b,a];
        const key=a.index+'/'+b.index, memo=a.tile.edges.get(key);
        if(memo?.revision===b.tile.revision)return memo.cost;
        const cost=sampler.edge(a.p,b.p);
        a.tile.edges.set(key,{revision:b.tile.revision,cost});
        return cost;
      }
      function near(p){return I.near(grid,p[0],p[2]);}
      function lattice(p){
        const index=I.lattice(grid,p[0],p[2]);
        return index<0?null:node(index);
      }
      function neighbors(index,visit){
        const row=node(index);
        for(const id of I.neighbors(grid,row.i,row.j)){
          const next=node(id);
          visit(next,edge(row,next));
        }
      }
      const pin=p=>[p[0],options.height(p[0],p[2]),p[2]];
      return {node,edge,near,lattice,neighbors,pin,sampler,options,touched,built,profile,
        pad:I.pad(grid,profile.spec.radius)};
    }
    function segment(map,a,b){
      if(!inDomain(a)||!inDomain(b)||horizontal(a,b)>nearLimit+eps)return 0;
      const grid=map.lattice(a), next=map.lattice(b);
      if(I.off(grid?.p[1]??map.options.height(a[0],a[2]),a[1])||
        I.off(next?.p[1]??map.options.height(b[0],b[2]),b[1]))return 0;
      if(grid&&next&&I.adjacent(grid.i,grid.j,next.i,next.j))
        return Number.isFinite(map.edge(grid,next))?1:0;
      return Number.isFinite(map.sampler.edge(a,b))?2:0;
    }
    function safeEnd(query,from,points,cursor,spec){
      if(!points[cursor]||!inDomain(from))return cursor;
      if(valid(query,from,points,cursor,points.at(-1),spec))return points.length;
      const map=access(query,spec);
      let a=map.pin(from), end=cursor;
      if(!Number.isFinite(map.sampler.pin(a)))return end;
      while(end<points.length&&segment(map,a,points[end]))a=points[end++];
      return end;
    }
    function remainingCost(query,from,points,cursor,spec){
      const map=access(query,spec);
      let a=map.pin(from), total=0;
      for(let i=cursor;i<points.length;i++){
        const b=points[i], start=map.lattice(a), end=map.lattice(b);
        total=I.total(total,start&&end?map.edge(start,end):map.sampler.edge(a,b));
        a=b;
      }
      return total;
    }
    function valid(query,from,points,cursor,goal,spec){
      if(!points[cursor]||horizontal(points.at(-1),goal)>eps||!inDomain(from))return false;
      const map=access(query,spec), start=map.pin(from), last=points.length-1;
      if(!Number.isFinite(map.sampler.pin(start))||!segment(map,start,points[cursor]))return false;
      if(cursor===last)return true;
      if(!segment(map,points[last-1],points[last]))return false;
      const proof=proofs.get(points), cache=map.profile.tiles;
      if(proof?.profile===map.profile.id&&cursor>=proof.cursor&&
        proof.tiles.every(([name,version])=>cache.get(name)?.revision===version))return true;
      let latticeOnly=true;
      for(let i=cursor+1;i<last;i++){
        const result=segment(map,points[i-1],points[i]);
        if(!result)return false;
        if(result!==1)latticeOnly=false;
      }
      const tiles=[...map.touched].map(name=>[name,cache.get(name)?.revision]);
      if(latticeOnly&&tiles.every(([,version])=>version!==undefined))
        proofs.set(points,{profile:map.profile.id,cursor,tiles});
      return true;
    }
    function routeData(path,cost){
      const data=I.path(grid,path.map(point)),tiles=data.tiles.map(i=>owner(path[i]));
      const crossings=data.tiles.slice(1).map((i,j)=>({from:tiles[j],to:tiles[j+1],points:[path[i-1],path[i]]}));
      return {points:data.points.map(i=>path[i]),cost,length:data.length,tiles,crossings};
    }
    function reportWork(map,visits){
      return {visits,built:[...map.built].sort(),reused:[...map.touched].filter(name=>!map.built.has(name)).sort(),
        invalidated:[...new Set(invalidated.map(row=>row.tile))].sort()};
    }
    function flowRequest(map,start,end,trace){
      const direct=I.direct(grid,point(start),point(end));
      return flow.sample(map,start,end,{direct,trace});
    }
    function flowSample(query,from,to,spec){
      if(!inDomain(from)||!inDomain(to))return {status:'outside'};
      const map=access(query,spec);
      return flowRequest(map,map.pin(from),map.pin(to),false);
    }
    function route(query,from,to,spec={}){
      const {strategy=flow?'flow':'astar'}=spec;
      check(strategy==='astar'||strategy==='flow'&&flow,'Unknown or disabled navigation strategy');
      if(!inDomain(from)||!inDomain(to))return {status:'outside',points:[]};
      const map=access(query,spec), start=map.pin(from), end=map.pin(to), source=-1, target=-2;
      let shared;
      if(strategy==='flow'){
        const result=flowRequest(map,start,end,true);
        if(result.status!=='budget'||spec.strategy==='flow'){
          const {path,cost,flow:stats,status}=result;
          return {status,points:[],...(path&&routeData(path,cost)),...(stats&&{flow:stats}),
            ...(result.reason&&{reason:result.reason}),work:reportWork(map,stats?.expanded??0)};
        }
        shared=result.flow;
      }
      const best=new Map(), parent=new Map(), positions=new Map([[source,start],[target,end]]);
      let visits=0;
      const outcome=(status,extra={})=>({status,points:[],...extra,
        ...(shared&&{flow:{...shared,fallback:'astar'}}),work:reportWork(map,visits)});
      if(![start,end].every(p=>Number.isFinite(map.sampler.pin(p))))return outcome('blocked-pin');
      if(horizontal(start,end)<=eps)return outcome('ok',{points:[start],cost:0,length:0,tiles:[owner(start)],crossings:[]});
      const endNodes=new Map(map.near(end).map(index=>[index,map.sampler.edge(map.node(index).p,end)]));
      const open=queue();
      function push(index,p,prev,cost){
        const offer=I.offer(index,cost,best.get(index)??Infinity,point(p),point(end));
        if(offer.priority<0)return;
        best.set(index,cost); parent.set(index,prev); positions.set(index,p);
        open.push(offer);
      }
      push(source,start,null,0);
      while(open.size){
        const {index,cost}=open.pop();
        if(best.get(index)!==cost)continue;
        if(index===target){
          const path=[];
          for(let i=index;i!==null;i=parent.get(i))path.push(i);
          if(path.length>4097)return outcome('budget',{reason:'points'});
          path.reverse();
          return outcome('ok',routeData(path.map(key=>positions.get(key)),cost));
        }
        if(visits>=maxVisits)return outcome('budget',{reason:'visits'});
        visits++;
        if(index===source){
          if(I.direct(grid,point(start),point(end)))
            push(target,end,index,map.sampler.edge(start,end));
          for(const next of map.near(start)){
            const row=map.node(next);
            push(next,row.p,index,map.sampler.edge(start,row.p));
          }
          continue;
        }
        if(endNodes.has(index))push(target,end,index,I.total(cost,endNodes.get(index)));
        map.neighbors(index,(next,weight)=>push(next.index,next.p,index,I.total(cost,weight)));
      }
      return outcome('unreachable');
    }
    return Object.freeze({bind});
  }
  return {navigationTiles:{create,appended},navigationFlow:{create:createFlow}};
}
