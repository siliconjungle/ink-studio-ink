import {point,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';

// The media callback is observable. Populate the shared Map/Set caches only
// as each room is reached, preserving the caller's section object identities.
export function acousticRoutes(I,{check,bounded,finite}){
  return function propagation(layout,extra,readMedium,tuning){
    const {geometry,levels,fractions}=layout,topology=tuning.compile(geometry);
    const {cells,nodes,portals}=topology;
    check(Array.isArray(fractions)&&fractions.length===portals.length&&fractions.every(x=>bounded(x,0,1))&&
      (levels===undefined||Array.isArray(levels)&&levels.length===topology.rooms&&levels.every(finite)),
      'Invalid current acoustic layout');
    const liquids=extra.flatMap(({geometry,levels})=>geometry.rooms.flatMap(({bounds},i)=>{
      const height=levels[i];
      return height<=bounds.min[1]?[]:[{lo:point(bounds.min),hi:{...point(bounds.max),y:height}}];
    }));
    const {metersPerWorld:scale,mediaProfiles,mediumStep,routeDistanceDb:penalty}=tuning;
    const dry=!levels&&!liquids.length&&!readMedium&&!mediaProfiles.get('air').blocked&&mediaProfiles.get('air');
    const height=room=>levels?.[room]??-Infinity;
    function medium(node){
      const sampled=readMedium?.(node.point);
      if(sampled)return sampled;
      return I.submerged(point(node.point),height(node.room),liquids)?'water':'air';
    }
    function transfer(parts){
      const profiles=[];
      let previous;
      for(const part of parts){
        const profile=mediaProfiles.get(part.medium);
        if(profile.blocked)return null;
        profiles.push({meters:part.meters,speed:profile.speed,loss:point(profile.loss),
          boundary:point(profile.interfaceLoss),change:!!previous&&previous!==profile});
        previous=profile;
      }
      const {meters,seconds,loss}=I.transfer(profiles);
      return {meters:num(meters),seconds:num(seconds),loss:xyz(loss).map(num),parts};
    }
    function segment(a,b,room){
      if(!liquids.length&&!readMedium)return transfer(I.direct_parts(point(a),point(b),height(room),scale));
      const rows=I.pieces(point(a),point(b),height(room),scale,liquids,!!readMedium,mediumStep??1);
      return transfer(I.combine(rows.map(({meters,at,water})=>({
        meters,medium:readMedium?.(xyz(at))||(water?'water':'air')
      }))));
    }
    const mediaGraph=tuning.reuse??{edges:nodes.map(()=>[]),initialized:new Set(),portalMedia:new Map()};
    const {edges,initialized,portalMedia}=mediaGraph,across=new Map(),trees=new Map();
    function portal(index){
      if(across.has(index))return across.get(index);
      const {style,id}=portals[index],fraction=fractions[index],a=nodes[index*2],b=nodes[index*2+1];
      if(fraction===0&&style.sealed){across.set(index,null);return null}
      if(!portalMedia.has(index)){
        const first=medium(a),second=medium(b),meters=I.distance(point(a.point),point(b.point),scale);
        portalMedia.set(index,transfer(I.portal_parts(first,second,meters)));
      }
      const path=portalMedia.get(index);
      const lossDb=style.openGain.map((value,k)=>num(I.aperture(value,style.closedGain[k],
        style.openLossDb[k],style.closedLossDb[k],fraction)));
      const section=path&&{...path,loss:xyz(I.losses(point(path.loss),point(lossDb))).map(num),opening:{id,fraction,lossDb}};
      across.set(index,section);
      return section;
    }
    function roomEdges(room){
      if(initialized.has(room))return;
      initialized.add(room);
      const group=cells[room].nodes;
      for(let i=0;i<group.length;i++)for(let j=i+1;j<group.length;j++){
        const a=group[i],b=group[j],section=segment(nodes[a].point,nodes[b].point,room);
        if(section){
          edges[a].push({index:b,section,reverse:false});
          edges[b].push({index:a,section,reverse:true});
        }
      }
    }
    const score=(total,section,band)=>num(I.score(total,section.loss[band],section.meters,penalty));
    function search(listener,room,band){
      const key=[room,band,...listener].join('/');
      if(trees.has(key))return trees.get(key);
      const scores=nodes.map(()=>Infinity),done=nodes.map(()=>false),links=new Array(nodes.length);
      const totals=new Float64Array(nodes.length*6);
      function visit(index,total,link){
        if(total>=scores[index])return;
        scores[index]=total;
        links[index]=link;
      }
      for(const index of cells[room].nodes){
        const section=segment(nodes[index].point,listener,room);
        if(section)visit(index,score(0,section,band),{index:-1,section,reverse:false});
      }
      for(let i=0;i<nodes.length;i++){
        const index=I.nearest(scores,done);
        if(index===nodes.length)break;
        done[index]=true;
        const node=nodes[index],total=scores[index],{section,index:next}=links[index];
        const tail=next<0?[]:Array.from(totals.subarray(next*6,next*6+6));
        totals.set(I.totals(section.meters,section.seconds,point(section.loss),index,tail).map(num),index*6);
        const opening=portal(node.portal);
        if(opening)visit(index^1,score(total,opening,band),{index,section:opening,reverse:Boolean((index^1)&1)});
        roomEdges(node.room);
        for(const edge of edges[index])
          visit(edge.index,score(total,edge.section,band),{index,section:edge.section,reverse:!edge.reverse});
      }
      if(trees.size>=24)trees.delete(trees.keys().next().value);
      const tree={scores,links,totals};
      trees.set(key,tree);
      return tree;
    }
    function route(from,to,sourceRoom,listenerRoom,band){
      const direct=sourceRoom===listenerRoom?segment(from,to,sourceRoom):null;
      if(direct&&direct.parts.length===1)return {first:{index:-1,section:direct,reverse:false}};
      const tree=search(to,listenerRoom,band);
      let best=direct?score(0,direct,band):Infinity;
      let first=direct?{index:-1,section:direct,reverse:false}:null,selected=-1;
      for(const index of cells[sourceRoom].nodes){
        if(!finite(tree.scores[index]))continue;
        const at=nodes[index].point,piece=dry?null:segment(from,at,sourceRoom);
        const total=dry?num(I.dry_score(tree.scores[index],point(from),point(at),scale,dry.loss[band],penalty)):
          piece?score(tree.scores[index],piece,band):Infinity;
        if(total<best){
          best=total;
          selected=index;
          if(piece)first={index,section:piece,reverse:false};
        }
      }
      if(dry&&selected>=0)first={index:selected,section:segment(from,nodes[selected].point,sourceRoom),reverse:false};
      return {first,links:tree.links,totals:tree.totals};
    }
    function blockedOpenings(links){
      const found=[];
      for(let i=0;i<portals.length;i++){
        const a=i*2,b=a+1;
        if(Boolean(links[a])===Boolean(links[b])||portal(i))continue;
        const {id,style}=portals[i],fraction=fractions[i];
        found.push({id,fraction,from:cells[nodes[a].room].name,to:cells[nodes[b].room].name,
          reason:fraction===0&&style.sealed?'sealed':'medium'});
      }
      return found;
    }
    return {topology,route,blockedOpenings,mediaGraph};
  };
}
