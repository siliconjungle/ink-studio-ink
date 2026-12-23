module StudioMaterialPhases;
import "portagents_phasemath.ink" as f;
import "js_math.ink" as m;

record Zone {min:List<f64>,max:List<f64>,temperature:f64,rate:f64,}
record Grid {width:u32,height:u32,layer:u32,cell:f64,ox:f64,oz:f64,waterline:f64,spread:f64,}
record Spec {mass:f64,capacity:f64,latent:f64,degrees:f64,fusion:f64,zero:f64,maximum:f64,maxHeat:f64,
    maxLiquid:f64,dt:f64,leveling:f64,dx:f64,dz:f64,}
record Face {a:u32,b:u32,drift:f64,}
record Layout {grid:Grid,spec:Spec,sites:List<u32>,blocked:List<Bool>,faces:List<Face>,zones:List<Zone>,}
record Field {liquid:List<f64>,ice:List<f64>,heat:List<f64>,exchange:f64,}
record Cell {liquid:f64,ice:f64,heat:f64,}
record Row {at:List<u32>,point:List<f64>,liquid:f64,ice:f64,temperature:f64,energy:f64,}
record Totals {liquidMass:f64,fieldIceMass:f64,fieldSensibleEnergy:f64,liquidLatentEnergy:f64,}
fn bounded(x:f64,limit:f64)->f64 {return m.max(0f64,m.min(limit,x));}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
pub fn spec(mass:f64,capacity:f64,latentHeat:f64,meltingPoint:f64,zero:f64,maximum:f64,
    liquid:f64,dt:f64,leveling:f64,dx:f64,dz:f64)->Spec {
    let latent=latentHeat*mass;
    return Spec{mass:mass,capacity:capacity,latent:latent,degrees:latent/capacity,fusion:meltingPoint-zero,zero:zero,
        maximum:maximum,maxHeat:(liquid+1f64)*(maximum-zero),maxLiquid:liquid,dt:m.max(0.00001f64,m.min(1f64,dt)),
        leveling:leveling,dx:dx,dz:dz};
}
pub fn meltEnergy(s:Spec)->f64 {return (s.fusion+s.degrees)*s.capacity;}
pub fn initialHeat(s:Spec,temperature:f64,liquid:f64,ice:f64)->f64 {return (temperature-s.zero)*(liquid+ice);}
pub fn lattice(g:Grid,i:u32)->List<u32> {return [rem_or(i,g.width,0),g.layer,quot_or(i,g.width,0)];}
fn xAt(g:Grid,i:u32)->f64 {return g.ox+(f64_from_u32(rem_or(i,g.width,0))+0.5f64)*g.cell;}
fn zAt(g:Grid,i:u32)->f64 {return g.oz+(f64_from_u32(quot_or(i,g.width,0))+0.5f64)*g.cell;}
fn noZone()->Zone {return Zone{min:[],max:[],temperature:0f64,rate:0f64};}
fn climate(zones:List<Zone>,x:f64,z:f64)->Zone {
    var zone:Zone=noZone();
    for item in zones {
        if x>=item.min.at_or(0,0f64)&&x<item.max.at_or(0,0f64)&&z>=item.min.at_or(1,0f64)&&z<item.max.at_or(1,0f64) {
            zone=item;
        }
    }
    return zone;
}
fn exchange(zone:Zone,temp:f64,dt:f64)->f64 {
    if length(zone.min)==0 {return 0f64;}
    return f.exchange(zone.temperature,temp,zone.rate,dt);
}
pub fn warm(zones:List<Zone>,x:f64,z:f64,temp:f64,dt:f64,capacity:f64)->f64 {
    return exchange(climate(zones,x,z),temp,dt)*capacity;
}
pub fn layout(g:Grid,s:Spec,closed:List<u32>,zones:List<Zone>)->Layout {
    let n=g.width*g.height;
    var mask:Buffer<Bool>=buffer_fill(n,false);
    for i in closed {mask=mask.set(i,true);}
    let blocked=mask.freeze();
    let sites=indices(n).filter(fn(i)=>!blocked.at_or(i,true));
    var faces:Buffer<Face>=Buffer.empty();
    for i in sites {
        if rem_or(i,g.width,0)+1<g.width&&!blocked.at_or(i+1,true) {faces=faces.push(Face{a:i,b:i+1,drift:s.dx});}
        if !blocked.at_or(i+g.width,true) {faces=faces.push(Face{a:i,b:i+g.width,drift:s.dz});}
    }
    return Layout{grid:g,spec:s,sites:sites,blocked:blocked,faces:faces.freeze(),
        zones:sites.map(fn(i)=>climate(zones,xAt(g,i),zAt(g,i)))};
}
fn cell(state:Field,i:u32)->Cell {
    return Cell{liquid:state.liquid.at_or(i,0f64),ice:state.ice.at_or(i,0f64),heat:state.heat.at_or(i,0f64)};
}
pub fn totals(layout:Layout,state:Field)->Totals {
    var water:f64=0f64;
    var frost:f64=0f64;
    var heat:f64=0f64;
    for i in layout.sites {
        let a=cell(state,i);
        water=water+a.liquid;
        frost=frost+a.ice;
        heat=heat+a.heat;
    }
    let s=layout.spec;
    return Totals{liquidMass:water*s.mass,fieldIceMass:frost*s.mass,fieldSensibleEnergy:heat*s.capacity,liquidLatentEnergy:water*s.latent};
}
pub fn rows(layout:Layout,state:Field)->List<Row> {
    let g=layout.grid;
    let s=layout.spec;
    var result:Buffer<Row>=Buffer.empty();
    for i in layout.sites {
        let a=cell(state,i);
        if a.liquid+a.ice!=0f64 {
            result=result.push(Row{at:lattice(g,i),point:[xAt(g,i),g.waterline,zAt(g,i)],liquid:a.liquid*s.mass,ice:a.ice*s.mass,
                temperature:s.zero+a.heat/(a.liquid+a.ice),energy:a.heat*s.capacity+a.liquid*s.latent});
        }
    }
    return result.freeze();
}
pub fn invalid(layout:Layout,state:Field)->u32 {
    let s=layout.spec;
    var error:u32=0;
    for i in indices(length(layout.blocked)) {
        let a=cell(state,i);
        let amount=a.liquid+a.ice;
        let valid=a.liquid>=0f64&&a.liquid<=s.maxLiquid&&a.ice>=0f64&&a.ice<=1f64&&
            a.heat>=0f64&&a.heat<=(s.maximum-s.zero)*amount+1e-9f64&&
            (!layout.blocked.at_or(i,true)||amount==0f64)&&(amount>0f64||a.heat==0f64);
        if !valid&&error==0 {error=i+1;}
    }
    return error;
}
record Transfer {from:u32,to:u32,amount:f64,}
record Flows {outgoing:List<f64>,incoming:List<f64>,moves:List<Transfer>,}
fn flows(layout:Layout,state:Field,dt:f64)->Flows {
    let n=length(layout.blocked);
    let s=layout.spec;
    var outgoing:Buffer<f64>=buffer_fill(n,0f64);
    var incoming:Buffer<f64>=buffer_fill(n,0f64);
    var moves:Buffer<Transfer>=Buffer.empty();
    for face in layout.faces {
        let a=state.liquid.at_or(face.a,0f64);
        let b=state.liquid.at_or(face.b,0f64);
        let flow=f.flow(dt,s.leveling,a,b,face.drift,layout.grid.cell);
        let from=if flow>0f64 {face.a} else {face.b};
        let to=if flow>0f64 {face.b} else {face.a};
        if flow!=0f64&&state.liquid.at_or(from,0f64)>0f64&&state.liquid.at_or(to,0f64)<s.maxLiquid {
            let amount=m.abs(flow);
            let debit=outgoing.at_or(from,0f64)+amount;
            let credit=incoming.at_or(to,0f64)+amount;
            outgoing=outgoing.set(from,debit);
            incoming=incoming.set(to,credit);
            moves=moves.push(Transfer{from:from,to:to,amount:amount});
        }
    }
    return Flows{outgoing:outgoing.freeze(),incoming:incoming.freeze(),moves:moves.freeze()};
}
fn move(layout:Layout,state:Field,dt:f64)->Field {
    let plan=flows(layout,state,dt);
    var liquid:Buffer<f64>=buffer(state.liquid);
    var heat:Buffer<f64>=buffer(state.heat);
    for t in plan.moves {
        let donor=cell(state,t.from);
        let moved=f.moved(t.amount,donor.liquid,plan.outgoing.at_or(t.from,0f64),layout.spec.maxLiquid,
            state.liquid.at_or(t.to,0f64),plan.incoming.at_or(t.to,0f64));
        let energy=f.energy(moved,donor.heat,donor.liquid,donor.ice);
        let left=liquid.at_or(t.from,0f64)-moved;
        let right=liquid.at_or(t.to,0f64)+moved;
        let low=heat.at_or(t.from,0f64)-energy;
        let high=heat.at_or(t.to,0f64)+energy;
        liquid=liquid.set(t.from,left).set(t.to,right);
        heat=heat.set(t.from,low).set(t.to,high);
    }
    return Field{liquid:liquid.freeze(),heat:heat.freeze(),ice:state.ice,exchange:state.exchange};
}

// The material lattice has exactly two opposed recipes and no diffusion.
// Both rates see the same input. Only one can be positive at a site.
fn react(s:Spec,a:Cell)->Cell {
    let delta=s.fusion*(a.liquid+a.ice)-a.heat;
    let amount=bounded(m.abs(delta)/(s.degrees*s.dt),1e8f64)*s.dt;
    if delta>0f64 {
        let made=m.min(m.min(m.min(amount,a.liquid),1f64-a.ice),(s.maxHeat-a.heat)/s.degrees);
        if made>0f64 {
            return Cell{liquid:bounded(a.liquid-made,s.maxLiquid),ice:bounded(a.ice+made,1f64),
                heat:bounded(a.heat+made*s.degrees,s.maxHeat)};
        }
    } else {
        let made=m.min(m.min(m.min(amount,a.ice),a.heat/s.degrees),s.maxLiquid-a.liquid);
        if made>0f64 {
            return Cell{liquid:bounded(a.liquid+made,s.maxLiquid),ice:bounded(a.ice-made,1f64),
                heat:bounded(a.heat-made*s.degrees,s.maxHeat)};
        }
    }
    return a;
}
pub fn advance(layout:Layout,state:Field,dt:f64)->Field {
    let moved=move(layout,state,dt);
    let s=layout.spec;
    var heat:Buffer<f64>=buffer(moved.heat);
    var ice:Buffer<f64>=buffer(moved.ice);
    var liquid:Buffer<f64>=buffer(moved.liquid);
    var net:f64=state.exchange;
    var slot:u32=0;
    for i in layout.sites {
        let a=cell(moved,i);
        let amount=a.liquid+a.ice;
        let q=if amount==0f64 {0f64} else {exchange(layout.zones.at_or(slot,noZone()),s.zero+a.heat/amount,dt)*amount};
        net=net+q*s.capacity;
        let water=bounded(a.liquid,s.maxLiquid);
        let sensible=if a.ice+water==0f64 {0f64} else {bounded(a.heat+q,s.maxHeat)};
        let next=react(s,Cell{liquid:water,ice:a.ice,heat:sensible});
        heat=heat.set(i,next.heat);
        ice=ice.set(i,next.ice);
        liquid=liquid.set(i,next.liquid);
        slot=slot+1;
    }
    return Field{heat:heat.freeze(),ice:ice.freeze(),liquid:liquid.freeze(),exchange:net};
}
record Parcel {ice:f64,heat:f64,energy:f64,nextId:f64,}
pub fn extract(s:Spec,liquid:f64,ice:f64,heat:f64,id:f64)->Parcel {
    let amount=heat/(liquid+ice);
    return Parcel{ice:ice-1f64,heat:heat-amount,energy:amount*s.capacity,nextId:id+1f64};
}
fn uint(value:f64)->u32 {return u32_from_f64(value).fold(fn(n)=>n,fn(u)=>0);}
fn neighborhood(center:f64,spread:f64,limit:u32)->List<u32> {
    let low=m.max(0f64,center-spread);
    let high=m.min(f64_from_u32(limit)-1f64,center+spread);
    if !(high>=low) {return [];}
    let start=uint(low);
    return indices(uint(high-low+1f64)).map(fn(i)=>start+i);
}
record Deposit {index:u32,at:List<u32>,liquid:f64,heat:f64,}
pub fn deposit(layout:Layout,state:Field,x:f64,z:f64,energy:f64)->Deposit {
    let g=layout.grid;
    let s=layout.spec;
    let cx=floor((x-g.ox)/g.cell);
    let cz=floor((z-g.oz)/g.cell);
    var distance:f64=f64_from_bits(9218868437227405312);
    var closest:u32=length(layout.blocked);
    let columns=neighborhood(cx,g.spread,g.width);
    for row in neighborhood(cz,g.spread,g.height) {
        for col in columns {
            let i=col+row*g.width;
            if !layout.blocked.at_or(i,true)&&state.liquid.at_or(i,0f64)<=s.maxLiquid-1f64 {
                let dx=x-xAt(g,i);
                let dz=z-zAt(g,i);
                let d=dx*dx+dz*dz;
                if d<distance {closest=i;distance=d;}
            }
        }
    }
    let a=cell(state,closest);
    return Deposit{index:closest,at:if closest==length(layout.blocked) {[]} else {lattice(g,closest)},
        liquid:a.liquid+1f64,heat:a.heat+(energy-s.latent)/s.capacity};
}
