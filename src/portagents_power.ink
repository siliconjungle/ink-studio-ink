module StudioPowerRouting;
import "js_math.ink" as m;

record Line {from:u32,to:u32,closed:Bool,}
record Arc {bus:u32,line:u32,sign:f64,}
record Hop {line:u32,sign:f64,}
record Route {seen:Bool,path:List<Hop>,}
record Battery {bus:u32,capacity:f64,energy:f64,dischargeWatts:f64,dischargeEfficiency:f64,chargeWatts:f64,chargeEfficiency:f64,}
record Endpoint {kind:String,index:u32,}
record Allocation {from:Endpoint,to:Endpoint,watts:f64,path:List<Hop>,}
record Dispatch {flows:List<f64>,generated:List<f64>,delivered:List<f64>,charge:List<f64>,discharge:List<f64>,allocations:List<Allocation>,}
record Ledger {available:Buffer<f64>,used:Buffer<f64>,accepted:Buffer<f64>,flows:Buffer<f64>,allocations:Buffer<Allocation>,}
record Grid {buses:u32,lines:List<Line>,generators:List<u32>,loads:List<u32>,batteries:List<Battery>,order:List<u32>,}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
fn adjacent(n:u32,lines:List<Line>)->List<List<Arc>> {
    var graph:Buffer<List<Arc>>=buffer_fill(n,[]);
    var i:u32=0;
    for edge in lines {
        if edge.closed {
            let a=Arc{bus:edge.to,line:i,sign:-1f64};
            let b=Arc{bus:edge.from,line:i,sign:1f64};
            let left=graph.at_or(edge.from,[]).concat([a]);
            graph=graph.set(edge.from,left);
            let right=graph.at_or(edge.to,[]).concat([b]);
            graph=graph.set(edge.to,right);
        }
        i=i+1;
    }
    return graph.freeze();
}
fn missing()->Route {return Route{seen:false,path:[]};}
// Walk outward from the sink in declaration order. Prepending the reversed
// edge records the directed source-to-sink path without a second traversal.
fn routes(graph:List<List<Arc>>,sink:u32)->List<Route> {
    let n=length(graph);
    var result:Buffer<Route>=buffer_fill(n,missing()).set(sink,Route{seen:true,path:[]});
    var queue:Buffer<u32>=buffer_fill(n,n).set(0,sink);
    var end:u32=1;
    for i in indices(n) {
        if i<end {
            let bus=queue.at_or(i,n);
            let path=result.at_or(bus,missing()).path;
            for edge in graph.at_or(bus,[]) {
                if !result.at_or(edge.bus,missing()).seen {
                    let step=Hop{line:edge.line,sign:edge.sign};
                    result=result.set(edge.bus,Route{seen:true,path:[step].concat(path)});
                    queue=queue.set(end,edge.bus);
                    end=end+1;
                }
            }
        }
    }
    return result.freeze();
}
fn transfer(state:Ledger,src:u32,dst:u32,from:Endpoint,to:Endpoint,path:List<Hop>,power:f64)->Ledger {
    var flows:Buffer<f64>=state.flows;
    for hop in path {
        let next=flows.at_or(hop.line,0f64)+power*hop.sign;
        flows=flows.set(hop.line,next);
    }
    let entry=Allocation{from:from,to:to,watts:power,path:path};
    let remaining=state.available.at_or(src,0f64)-power;
    let sent=state.used.at_or(src,0f64)+power;
    let received=state.accepted.at_or(dst,0f64)+power;
    return Ledger{available:state.available.set(src,remaining),
        used:state.used.set(src,sent),
        accepted:state.accepted.set(dst,received),
        flows:flows,allocations:state.allocations.push(entry)};
}
record Delivery {state:Ledger,need:f64,}
// Stable distance buckets keep layout order for ties.
fn deliver(start:Delivery,paths:List<Route>,providers:List<u32>,base:u32,dst:u32,kind:String,to:Endpoint)->Delivery {
    var buckets:Buffer<List<u32>>=buffer_fill(length(paths),[]);
    var i:u32=0;
    for bus in providers {
        let route=paths.at_or(bus,missing());
        if route.seen&&start.state.available.at_or(base+i,0f64)>0f64 {
            let distance=length(route.path);
            let bucket=buckets.at_or(distance,[]).concat([i]);
            buckets=buckets.set(distance,bucket);
        }
        i=i+1;
    }
    var state:Ledger=start.state;
    var need:f64=start.need;
    for group in buckets.freeze() {
        for index in group {
            if need>0f64 {
                let amount=m.min(need,state.available.at_or(base+index,0f64));
                let path=paths.at_or(providers.at_or(index,0),missing()).path;
                state=transfer(state,base+index,dst,Endpoint{kind:kind,index:index},to,path,amount);
                need=need-amount;
            }
        }
    }
    return Delivery{state:state,need:need};
}
fn initial(grid:Grid,supply:List<f64>,dt:f64)->Ledger {
    var available:Buffer<f64>=Buffer.empty();
    for watts in supply {available=available.push(watts);}
    for b in grid.batteries {
        available=available.push(m.min(b.dischargeWatts,b.energy*b.dischargeEfficiency/dt));
    }
    return Ledger{available:available,used:buffer_fill(length(grid.generators)+length(grid.batteries),0f64),
        accepted:buffer_fill(length(grid.loads)+length(grid.batteries),0f64),
        flows:buffer_fill(length(grid.lines),0f64),allocations:Buffer.empty()};
}
fn supplyLoads(grid:Grid,graph:List<List<Arc>>,start:Ledger,demand:List<f64>)->Ledger {
    var state:Ledger=start;
    let batteries=grid.batteries.map(fn(b)=>b.bus);
    for index in grid.order {
        let paths=routes(graph,grid.loads.at_or(index,0));
        let to=Endpoint{kind:"load",index:index};
        let request=Delivery{state:state,need:demand.at_or(index,0f64)};
        let generated=deliver(request,paths,grid.generators,0,index,"generator",to);
        state=deliver(generated,paths,batteries,length(grid.generators),index,"battery",to).state;
    }
    return state;
}
fn recharge(grid:Grid,graph:List<List<Arc>>,start:Ledger,dt:f64)->Ledger {
    var state:Ledger=start;
    var index:u32=0;
    for b in grid.batteries {
        if state.used.at_or(length(grid.generators)+index,0f64)<=0f64 {
            let room=(b.capacity-b.energy)/(b.chargeEfficiency*dt);
            let to=Endpoint{kind:"battery",index:index};
            let request=Delivery{state:state,need:m.min(b.chargeWatts,room)};
            state=deliver(request,routes(graph,b.bus),grid.generators,0,length(grid.loads)+index,"generator",to).state;
        }
        index=index+1;
    }
    return state;
}
fn section(values:List<f64>,offset:u32,size:u32)->List<f64> {
    return indices(size).map(fn(i)=>values.at_or(offset+i,0f64));
}
pub fn dispatch(grid:Grid,supply:List<f64>,demand:List<f64>,dt:f64)->Dispatch {
    let graph=adjacent(grid.buses,grid.lines);
    let loaded=supplyLoads(grid,graph,initial(grid,supply,dt),demand);
    let state=recharge(grid,graph,loaded,dt);
    let used=state.used.freeze();
    let accepted=state.accepted.freeze();
    let g=length(grid.generators);
    let l=length(grid.loads);
    let b=length(grid.batteries);
    return Dispatch{flows:state.flows.freeze(),generated:section(used,0,g),delivered:section(accepted,0,l),
        charge:section(accepted,l,b),discharge:section(used,g,b),allocations:state.allocations.freeze()};
}
