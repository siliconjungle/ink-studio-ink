module Studio.GeometryRoutesPressure;
import "geometry_routes_conductance.ink" as c;
import "portcurve_transport.ink" as kernel;
import "geometry_math.ink" as m;
import "js_math.ink" as js;

record Stats {iterations:u32,residualHead:f64,imbalance:f64,supplied:f64,delivered:f64,}
record Solution {pressure:List<f64>,driven:List<Bool>,conductance:List<f64>,net:List<f64>,flow:List<f64>,stats:Stats,spent:u32,}
record Problem {active:List<kernel.Conductance>,free:List<u32>,size:u32,unit:u32,limit0:u32,tolerance:f64,}
record Iteration {pressure:Buffer<f64>,diagonal:Buffer<f64>,residual:Buffer<f64>,direction:Buffer<f64>,
    norm:f64,error:f64,iterations:u32,work:u32,stalled:Bool,}
fn prior(s:Solution)->c.Prior {return c.Prior{pressure:s.pressure,driven:s.driven};}
fn initial(values:List<f64>,diagonal:List<f64>,work:u32)->Iteration {
    return Iteration{pressure:c.vector(values),diagonal:c.vector(diagonal),residual:Buffer.empty(),direction:Buffer.empty(),
        norm:0f64,error:0f64,iterations:0,work:work,stalled:false};
}
record Product {input:Buffer<f64>,values:Buffer<f64>,}
// The inner iteration reuses its input vector. Reading two indexed values
// per edge from buffers keeps the sparse multiplication linear.
fn product(problem:Problem,input:Buffer<f64>)->Product {
    var out:Buffer<f64>=buffer_fill(problem.size,0f64);
    for edge in problem.active {
        let flow=edge.value*(input.at_or(edge.a,0f64)-input.at_or(edge.b,0f64));
        let a=out.at_or(edge.a,0f64)+flow;
        let b=out.at_or(edge.b,0f64)-flow;
        out=out.set(edge.a,a).set(edge.b,b);
    }
    return Product{input:input,values:out};
}
fn restart(problem:Problem,state:Iteration)->Iteration {
    let work=state.work+problem.unit;
    if work>problem.limit0 {return Iteration{..state,work:work};}
    let net=product(problem,state.pressure);
    var residual:Buffer<f64>=buffer_fill(problem.size,0f64);
    var direction:Buffer<f64>=buffer_fill(problem.size,0f64);
    var norm:f64=0f64;
    var error:f64=0f64;
    for i in problem.free {
        let value= -net.values.at_or(i,0f64);
        let change=value/state.diagonal.at_or(i,0f64);
        residual=residual.set(i,value);
        direction=direction.set(i,change);
        norm=norm+value*change;
        error=js.max(error,m.abs(change));
    }
    return Iteration{..state,work:work,pressure:net.input,residual:residual,direction:direction,norm:norm,error:error};
}
fn update(problem:Problem,alpha:f64,prod:Product,state:Iteration)->Iteration {
    var pressure:Buffer<f64>=state.pressure;
    var residual:Buffer<f64>=state.residual;
    var norm:f64=0f64;
    var error:f64=0f64;
    for i in problem.free {
        let p=pressure.at_or(i,0f64)+alpha*prod.input.at_or(i,0f64);
        let r=residual.at_or(i,0f64)-alpha*prod.values.at_or(i,0f64);
        pressure=pressure.set(i,p);
        residual=residual.set(i,r);
        let z=r/state.diagonal.at_or(i,0f64);
        norm=norm+r*z;
        error=js.max(error,m.abs(z));
    }
    var direction:Buffer<f64>=prod.input;
    if error>problem.tolerance {
        let beta=norm/state.norm;
        for i in problem.free {
            let v=residual.at_or(i,0f64)/state.diagonal.at_or(i,0f64)+beta*direction.at_or(i,0f64);
            direction=direction.set(i,v);
        }
    }
    let next=Iteration{..state,pressure:pressure,residual:residual,direction:direction,norm:norm,error:error,iterations:state.iterations+1};
    return if error<=problem.tolerance {restart(problem,next)} else {next};
}
fn iterate(problem:Problem,state:Iteration)->Iteration {
    let work=state.work+problem.unit;
    if work>problem.limit0 {return Iteration{..state,work:work};}
    let prod=product(problem,state.direction);
    var curvature:f64=0f64;
    for i in problem.free {
        curvature=curvature+prod.input.at_or(i,0f64)*prod.values.at_or(i,0f64);
    }
    let next=Iteration{..state,direction:Buffer.empty(),work:work};
    if curvature<=0f64 || next.norm<=0f64 {return Iteration{..next,stalled:true};}
    let alpha=next.norm/curvature;
    return update(problem,alpha,prod,next);
}
fn stats(net:List<f64>,boundary:List<Option<f64>>,diag:List<f64>,iterations:u32)->Stats {
    var head:f64=0f64;
    var imbalance:f64=0f64;
    var supplied:f64=0f64;
    var delivered:f64=0f64;
    var i:u32=0;
    for value in net {
        if boundary.at_or(i,None)==None {
            imbalance=js.max(imbalance,m.abs(value));
            let d=diag.at_or(i,0f64);
            if d!=0f64 {head=js.max(head,m.abs(value)/d);}
        } else {
            supplied=supplied+js.max(0f64,value);
            delivered=delivered+js.max(0f64,-value);
        }
        i=i+1;
    }
    return Stats{iterations:iterations,residualHead:head,imbalance:imbalance,supplied:supplied,delivered:delivered};
}
fn currents(edges:List<c.Edge>,conductance:List<f64>,pressure:List<f64>)->List<f64> {
    let values=c.vector(conductance);
    let p=c.vector(pressure);
    var flow:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for edge in edges {
        flow=flow.push(values.at_or(i,0f64)*(p.at_or(edge.a,0f64)-p.at_or(edge.b,0f64)));
        i=i+1;
    }
    return flow.freeze();
}
fn clamp(values:Buffer<f64>,system:c.System)->List<f64> {
    var pressure:Buffer<f64>=values;
    for i in system.free {
        let value=c.clamp(pressure.at_or(i,0f64),system.bounds.at_or(i,c.outside()));
        pressure=pressure.set(i,value);
    }
    return pressure.freeze();
}
fn finish(g:c.Graph,boundary:List<Option<f64>>,matrix:c.Matrix,system:c.System,state:Iteration,spent:u32)->Result<Solution,String> {
    let pressure=clamp(state.pressure,system);
    let net=kernel.laplacian(matrix.active,pressure);
    let status=stats(net,boundary,matrix.diagonal,state.iterations);
    if !is_finite(status.residualHead) || status.residualHead>2f64*g.tolerance {
        return Err(c.issue("pressure solve did not converge"));
    }
    let flow=currents(g.edges,matrix.values,pressure);
    return Ok(Solution{pressure:pressure,driven:system.driven,conductance:matrix.values,flow:flow,net:net,stats:status,spent:spent});
}
// Pinned rows are absent from the preconditioned conjugate gradient
// updates. Recompute the residual before accepting convergence.
fn solve(g:c.Graph,controls:c.Controls,previous:c.Prior,used:u32)->Result<Solution,String> {
    let base=used+4*(g.size+length(g.edges));
    if base>g.maxWork {return Err(c.budget());}
    let matrix=c.matrix(g,controls);
    let system=c.system(matrix.groups,controls.boundary,previous);
    let unit=g.size+length(matrix.active);
    let problem=Problem{active:matrix.active,free:system.free,size:g.size,unit:unit,limit0:g.maxWork,tolerance:g.tolerance};
    let start=restart(problem,initial(system.initial,matrix.diagonal,base));
    let result=repeat_until(g.maxIterations,start,fn(s)=>s.stalled || s.error<=g.tolerance || s.work>g.maxWork,
        fn(i)=>fn(s)=>iterate(problem,s));
    let spent=result.work+unit;
    if spent>g.maxWork {return Err(c.budget());}
    return finish(g,controls.boundary,matrix,system,result,spent);
}
