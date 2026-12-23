module StudioGeometryLaplace;
import "js_math.ink" as math;

// Free cells are numbered from one in row-major order. Zero is an absent
// neighbour. The sparse system therefore needs only four indices per cell.
record Stencil {left:u32,right:u32,down:u32,up:u32,}
record Row {links:Stencil,diag:f64,rhs:f64,lowerX:f64,lowerZ:f64,root:f64,}
record System {rows:List<Row>,x:f64,z:f64,tolerance:f64,limit:u32,}
record Vector {data:List<f64>,norm:f64,}
record Solution {values:List<f64>,residual:f64,iterations:u32,}
record State {values:List<f64>,diff:Vector,iterations:u32,done:Bool,}
record Loop {values:List<f64>,residual:List<f64>,direction:List<f64>,norm:f64,iterations:u32,done:Bool,}
fn empty()->Stencil {return Stencil{left:0,right:0,down:0,up:0};}
fn blank()->Row {return Row{links:empty(),diag:1f64,rhs:0f64,lowerX:0f64,lowerZ:0f64,root:1f64};}
fn row(s:System,index:u32)->Row {return s.rows.at_or(index,blank());}
fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn multiply(s:System,v:List<f64>,a:Row,i:u32)->f64 {
    let n=a.links;
    var total:f64=a.diag*at(v,i);
    if n.left>0 {total=total-s.x*at(v,n.left-1);}
    if n.right>0 {total=total-s.x*at(v,n.right-1);}
    if n.down>0 {total=total-s.z*at(v,n.down-1);}
    if n.up>0 {total=total-s.z*at(v,n.up-1);}
    return total;
}
fn measure(s:System,u:List<f64>)->Vector {
    var out:Buffer<f64>=Buffer.empty();
    var largest:f64=0f64;
    var i:u32=0;
    for a in s.rows {
        let value=a.rhs-multiply(s,u,a,i);
        out=out.push(value);
        largest=math.max(largest,math.abs(value/a.diag));
        i=i+1;
    }
    return Vector{data:out.freeze(),norm:largest};
}
fn product(s:System,v:List<f64>)->Vector {
    var out:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    var i:u32=0;
    for a in s.rows {
        let value=multiply(s,v,a,i);
        out=out.push(value);
        total=total+value*at(v,i);
        i=i+1;
    }
    return Vector{data:out.freeze(),norm:total};
}
// The incomplete Cholesky factors are applied in matching forward and
// reverse order. Reordering the inner product changes convergence near zero.
fn precondition(s:System,diff:List<f64>)->Vector {
    var values:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for a in s.rows {
        let x=if a.lowerX!=0f64 {a.lowerX*values.at_or(a.links.left-1,0f64)} else {0f64};
        let z=if a.lowerZ!=0f64 {a.lowerZ*values.at_or(a.links.down-1,0f64)} else {0f64};
        values=values.push((at(diff,i)-x-z)/a.root);
        i=i+1;
    }
    var norm:f64=0f64;
    for unused in s.rows {
        i=i-1;
        let a=row(s,i);
        let right=a.links.right;
        let up=a.links.up;
        let x=if right>0 {row(s,right-1).lowerX*values.at_or(right-1,0f64)} else {0f64};
        let z=if up>0 {row(s,up-1).lowerZ*values.at_or(up-1,0f64)} else {0f64};
        let v=(values.at_or(i,0f64)-x-z)/a.root;
        values=values.set(i,v);
        norm=norm+at(diff,i)*v;
    }
    return Vector{data:values.freeze(),norm:norm};
}
fn descend(s:System,state:Loop)->Loop {
    let applied=product(s,state.direction);
    if !(applied.norm>0f64&&state.norm>0f64) {return Loop{..state,done:true};}
    let alpha=state.norm/applied.norm;
    var values:Buffer<f64>=Buffer.empty();
    var residual:Buffer<f64>=Buffer.empty();
    var error:f64=0f64;
    var i:u32=0;
    for a in s.rows {
        let delta=at(state.residual,i)-alpha*at(applied.data,i);
        values=values.push(at(state.values,i)+alpha*at(state.direction,i));
        residual=residual.push(delta);
        error=math.max(error,math.abs(delta/a.diag));
        i=i+1;
    }
    let n=state.iterations+1;
    let next=Loop{..state,values:values.freeze(),residual:residual.freeze(),iterations:n};
    if error<=s.tolerance||n>=s.limit {return Loop{..next,done:true};}
    let pre=precondition(s,next.residual);
    let beta=pre.norm/state.norm;
    let direction=pre.data.map_indexed(fn(k)=>fn(v)=>v+beta*at(state.direction,k));
    return Loop{..next,direction:direction,norm:pre.norm,done:!(pre.norm>0f64)};
}
fn restart(s:System,state:State)->State {
    let pre=precondition(s,state.diff.data);
    let start=Loop{values:state.values,residual:state.diff.data,direction:pre.data,norm:pre.norm,
        iterations:state.iterations,done:false};
    let end=repeat_until(s.limit-start.iterations,start,fn(t)=>t.done,fn(i)=>fn(t)=>descend(s,t));
    // Re-evaluate the exact stencil residual before reporting convergence.
    let diff=measure(s,end.values);
    return State{values:end.values,diff:diff,iterations:end.iterations,done:!(diff.norm<state.diff.norm)};
}
pub fn solve(s:System,initial:List<f64>)->Solution {
    let first=State{values:initial,diff:measure(s,initial),iterations:0,done:false};
    let end=repeat_until(s.limit,first,fn(t)=>t.done||t.diff.norm<=s.tolerance||t.iterations>=s.limit,
        fn(i)=>fn(t)=>restart(s,t));
    return Solution{values:end.values,residual:end.diff.norm,iterations:end.iterations};
}
