import {numberValue as num} from './numeric-values.mjs';

const numbers=row=>Object.fromEntries(Object.entries(row).map(([k,v])=>[k,num(v)]));
export function flowMethods(I){
  const level=(r,w)=>num(I.level(+r.ceiling,+r.floor,+r.area,+w));
  const empty=(r,w)=>num(I.empty(+r.capacity,+w));
  const airSpace=(r,w)=>num(I.space(+r.capacity,+w));
  const dryVent=(r,h,s)=>I.dry(+r.ceiling,+h,+s);
  const add=(a,b)=>num(I.add(a,b));
  function hydraulic({rooms,ambient,specificWeight},index,water,ratios,vented,port){
    const {ceiling,floor:base,area,capacity}=rooms[index];
    return numbers(I.hydraulic({ceiling,base,area,capacity},water[index],ratios[index],!!vented[index],
      port.sill,port.crown,ambient,specificWeight));
  }
  function air({rooms,doors,vents},water,gas,opening,vent){
    const levels=rooms.map((r,i)=>level(r,water[i])),parent=rooms.map((_,i)=>i);
    function root(i){
      while(i!==parent[i]){
        parent[i]=parent[parent[i]];
        i=parent[i];
      }
      return i;
    }
    doors.forEach(({from,to,inlet,outlet},i)=>{
      if(opening[i]>0&&I.connected(opening[i],levels[from],levels[to],inlet.crown,outlet.crown))
        parent[root(to)]=root(from);
    });
    const groups=rooms.map(()=>({gas:0,volume:0,vented:false}));
    vents.forEach(({room,height},i)=>{
      if(vent[i]&&dryVent(rooms[room],height,levels[room]))groups[root(room)].vented=true;
    });
    rooms.forEach((r,i)=>{
      const group=groups[root(i)];
      group.gas=add(group.gas,gas[i]);
      group.volume=add(group.volume,empty(r,water[i]));
    });
    const ratios=[],vented=[];
    const contents=rooms.map((r,i)=>{
      const group=groups[root(i)];
      const mixed=I.mix(group.vented,group.gas,group.volume,gas[i],r.capacity,water[i]);
      ratios.push(num(mixed.ratio));
      vented.push(group.vented);
      return num(mixed.gas);
    });
    let exchanged=0;
    for(const group of groups)if(group.vented)exchanged=add(exchanged,num(I.difference(group.gas,group.volume)));
    return {gas:contents,ratios,vented,exchanged};
  }
  function exchange(layout,state,opening,vent,dt){
    const {rooms,doors}=layout,water=state.water.slice(),flow=doors.map(()=>0);
    const steps=num(I.steps(dt)),h=num(I.divide(dt,steps));
    let {gas,airExchange}=state;
    for(let step=0;step<steps;step++){
      const mixed=air(layout,water,gas,opening,vent);
      gas=mixed.gas;
      airExchange=add(airExchange,mixed.exchanged);
      const incoming=rooms.map(()=>0),outgoing=rooms.map(()=>[]),conductance=rooms.map(()=>0),rows=[];
      doors.forEach(({from,to,inlet,outlet,k,maxFlow},i)=>{
        if(opening[i]===0||k===0||maxFlow===0)return;
        const a=hydraulic(layout,from,water,mixed.ratios,mixed.vented,inlet);
        const b=hydraulic(layout,to,water,mixed.ratios,mixed.vented,outlet);
        const c=numbers(I.candidate(a,b,k,opening[i]));
        if(c.sign===0||c.strength===0||c.stock===0)return;
        const [source,target]=c.sign>0?[from,to]:[to,from];
        conductance[source]=add(conductance[source],c.strength);
        conductance[target]=add(conductance[target],c.strength);
        rows.push({i,source,target,c,maxFlow});
      });
      for(const row of rows){
        const {source,target,c,maxFlow}=row;
        row.request=num(I.request(c,h,conductance[source],conductance[target],maxFlow));
        outgoing[source].push(row);
      }
      // Equal sill heights share the remaining stock at their elevation.
      for(const group of outgoing){
        group.sort((a,b)=>a.c.stock-b.c.stock);
        let used=0;
        for(let first=0;first<group.length;){
          let end=first+1,total=group[first].request;
          while(end<group.length&&group[end].c.stock===group[first].c.stock)total=add(total,group[end++].request);
          const scale=num(I.share(group[first].c.stock,used,total));
          for(let j=first;j<end;j++){
            const row=group[j];
            row.amount=num(I.amount(row.request,scale));
            used=add(used,row.amount);
            incoming[row.target]=add(incoming[row.target],row.amount);
          }
          first=end;
        }
      }
      const change=rooms.map(()=>0);
      for(const {i,source,target,c,amount} of rows){
        if(!amount)continue;
        const accepted=num(I.accepted(amount,rooms[target].capacity,water[target],incoming[target]));
        change[source]=num(I.difference(accepted,change[source]));
        change[target]=add(change[target],accepted);
        flow[i]=add(flow[i],num(I.amount(accepted,c.sign)));
      }
      rooms.forEach((r,i)=>{water[i]=num(I.fill(water[i],change[i],r.capacity))});
    }
    const mixed=air(layout,water,gas,opening,vent);
    return {water,gas:mixed.gas,vented:mixed.vented,flow:flow.map(v=>num(I.divide(v,dt))),
      airExchange:add(airExchange,mixed.exchanged)};
  }
  return {level,empty,airSpace,dryVent,hydraulic,air,exchange};
}
