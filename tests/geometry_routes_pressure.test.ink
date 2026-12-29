module Studio.GeometryRoutesPressureTests;
import "../src/geometry_routes_adaptive.ink" as t;
import "../src/geometry_routes_transport.ink" as spec;
import "../src/geometry_routes_pressure.ink" as solver;
import "../src/geometry_routes.ink" as route;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;
import "std:binary64_decimal" as digits;

fn empty()->t.Frame {
    let stats=solver.Stats{iterations:0,residualHead:1f64,imbalance:1f64,supplied:0f64,delivered:0f64};
    return t.Frame{tick:0,time:0f64,nodes:[],edges:[],stats:stats};
}
fn frame(sim:Result<t.Simulation,String>)->t.Frame {return sim.fold(fn(x)=>t.frame(x),fn(err)=>empty());}
fn error(value:Result<t.Simulation,String>)->String {return value.fold(fn(x)=>"",fn(e)=>e);}
fn id(prefix:String,i:u32)->String {
    return string_concat(prefix,digits.finite(f64_from_u32(i)).fold(fn(x)=>x,fn(u)=>""));
}
fn station(i:u32,n:u32)->spec.Node {
    if i==0 {return spec.node("n0",Some(1f64));}
    return spec.node(id("n",i),if i+1==n {Some(0f64)} else {None});
}
fn link(i:u32)->spec.Edge {
    let base=spec.edge(id("e",i),id("n",i),id("n",i+1));
    let capacity=0.1f64+f64_from_u32(rem_or(i,13,0))*0.063f64;
    return spec.Edge{..base,capacity:Some(capacity),resistance:Some(f64_from_u32(rem_or(i,5,0)))};
}
fn resistance(edge:t.Edge)->f64 {return (1f64+edge.resistance)/edge.capacity;}
fn test_sparse_chain()->Bool {
    let nodes=p.indices(440).map(fn(i)=>station(i,440));
    let edges=p.indices(439).map(fn(i)=>link(i));
    let data=frame(t.adaptiveTransport(5,nodes,edges,spec.defaults()));
    let total=foldl(data.edges,0f64,fn(e)=>fn(sum)=>sum+resistance(e));
    let reference=1f64/total;
    let all=foldl(data.edges,true,fn(e)=>fn(ok)=>ok && m.abs(e.flow-reference)<4e-8f64);
    return m.abs(data.stats.delivered-reference)<4e-8f64 && data.stats.imbalance<1e-8f64 && all &&
        length(data.edges)==439 && data.stats.iterations==451 && m.abs(reference-0.00024530351634056497f64)<1e-14f64;
}
fn test_convergence_and_work()->Bool {
    let nodes=p.indices(8).map(fn(i)=>station(i,8));
    let edges=p.indices(7).map(fn(i)=>link(i));
    let stalled=t.adaptiveTransport(6,nodes,edges,spec.Options{..spec.defaults(),maxIterations:1});
    let line=[spec.edge("a","n0","n1"),spec.edge("b","n1","n2")];
    let row=p.indices(3).map(fn(i)=>station(i,3));
    let low=t.adaptiveTransport(7,row,line,spec.Options{..spec.defaults(),maxWork:29});
    let exact=t.adaptiveTransport(7,row,line,spec.Options{..spec.defaults(),maxWork:30});
    return error(stalled)=="Adaptive transport: pressure solve did not converge" &&
        error(low)=="Adaptive transport: step exceeds its work budget" && frame(exact).stats.delivered==0.09f64;
}
