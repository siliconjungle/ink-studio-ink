module StudioWorldSparse;
import "js_math.ink" as m;

// Restarted GMRES with left diagonal scaling. Keep the column rotations
// together with each basis vector for subsequent Arnoldi iterations.
record Matrix {p:List<u32>,cols:List<u32>,values:List<f64>,}
record Options {absolute:f64,relative:f64,limit:u32,restart:u32,iterations:u32,history:Bool,}
record Plan {matrix:Matrix,scaled:Matrix,scales:List<f64>,b:List<f64>,threshold:f64,estimate:f64,opts:Options,}
record Measure {r:List<f64>,absolute:f64,row:u32,signed:f64,}
record Point {iterations:u32,absolute:f64,}
record Best {x:List<f64>,absolute:f64,row:u32,signed:f64,}
record State {status:String,x:List<f64>,r:List<f64>,best:Best,iterations:u32,products:u32,used:u32,history:Buffer<Point>,}
record Report {status:String,best:Best,threshold:f64,relative:f64,iterations:u32,products:u32,used:u32,restart:u32,history:List<Point>,}
fn min(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn norm(v:List<f64>)->f64 {
    var largest:f64=0f64;
    for x in v {largest=m.max(largest,m.abs(x));}
    return largest;
}
fn euclidean(v:List<f64>)->f64 {
    var scale:f64=0f64;
    var ss:f64=1f64;
    var ok:Bool=true;
    for x in v {
        let a=m.abs(x);
        ok=ok&&is_finite(a);
        if a>scale {
            let t=scale/a;
            ss=1f64+ss*(t*t);
            scale=a;
        } else {
            if a!=0f64 {
                let t=a/scale;
                ss=ss+t*t;
            }
        }
    }
    if !ok {return m.infinity();}
    return scale*sqrt(ss);
}
fn finite(x:List<f64>)->Bool {
    var ok:Bool=true;
    for value in x {ok=ok&&is_finite(value);}
    return ok;
}
fn equal(x:List<f64>,y:List<f64>)->Bool {
    return repeat_until(length(x),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>at(x,i)==at(y,i));
}
fn divide(a:List<f64>,b:List<f64>)->List<f64> {
    let out:Buffer<f64>=Buffer.empty();
    return repeat_until(length(a),out,fn(v)=>false,fn(i)=>fn(v)=>v.push(at(a,i)/at(b,i))).freeze();
}
fn dot(a:List<f64>,b:List<f64>)->f64 {
    return repeat_until(length(a),0f64,fn(v)=>false,fn(i)=>fn(v)=>v+at(a,i)*at(b,i));
}
fn combine(a:List<f64>,b:List<f64>,weight:f64)->List<f64> {
    let out:Buffer<f64>=Buffer.empty();
    return repeat_until(length(a),out,fn(v)=>false,fn(i)=>fn(v)=>v.push(at(a,i)+at(b,i)*weight)).freeze();
}
fn row(a:Matrix,x:List<f64>,i:u32)->f64 {
    let p=a.p.at_or(i,0);
    return repeat_until(a.p.at_or(i+1,0)-p,0f64,fn(v)=>false,fn(j)=>fn(v)=>
        v+at(a.values,p+j)*at(x,a.cols.at_or(p+j,0)));
}
fn product(a:Matrix,x:List<f64>)->List<f64> {
    let out:Buffer<f64>=Buffer.empty();
    return repeat_until(length(x),out,fn(v)=>false,fn(i)=>fn(v)=>v.push(row(a,x,i))).freeze();
}
fn measure(a:Matrix,x:List<f64>,b:List<f64>)->Measure {
    let r=combine(b,product(a,x),-1f64);
    var largest:f64=0f64;
    var best:u32=0;
    var i:u32=0;
    for value in r {
        let abs=m.abs(value);
        if !is_finite(abs)||abs>largest {largest=abs;best=i;}
        i=i+1;
    }
    return Measure{r:r,absolute:largest,row:best,signed:at(r,best)};
}
fn scaleOf(a:Matrix,i:u32)->f64 {
    let p=a.p.at_or(i,0);
    let largest=repeat_until(a.p.at_or(i+1,0)-p,0f64,fn(v)=>false,fn(j)=>fn(v)=>m.max(v,m.abs(at(a.values,p+j))));
    return if largest==0f64 {1f64} else {largest};
}
fn scaledRow(a:Matrix,i:u32,scale:f64,out:Buffer<f64>)->Buffer<f64> {
    let p=a.p.at_or(i,0);
    return repeat_until(a.p.at_or(i+1,0)-p,out,fn(v)=>false,fn(j)=>fn(v)=>v.push(at(a.values,p+j)/scale));
}
fn plan(a:Matrix,b:List<f64>,threshold:f64,opts:Options)->Plan {
    let init:Buffer<f64>=Buffer.empty();
    let scales=repeat_until(length(b),init,fn(v)=>false,fn(i)=>fn(v)=>v.push(scaleOf(a,i))).freeze();
    let data:Buffer<f64>=Buffer.empty();
    let values=repeat_until(length(b),data,fn(v)=>false,fn(i)=>fn(v)=>scaledRow(a,i,at(scales,i),v)).freeze();
    let scaled=Matrix{p:a.p,cols:a.cols,values:values};
    return Plan{matrix:a,scaled:scaled,scales:scales,b:b,threshold:threshold,estimate:threshold/norm(scales),opts:opts};
}

record Column {q:List<f64>,h:List<f64>,cos:f64,sin:f64,rhs:f64,}
record Cycle {basis:List<Column>,q:List<f64>,rhs:f64,count:u32,used:u32,done:Bool,invariant:Bool,limited:Bool,}
record Projection {w:List<f64>,h:Buffer<f64>,}
fn project(old:Projection,q:List<f64>,i:u32)->Projection {
    let p=dot(q,old.w);
    let w=combine(old.w,q,-p);
    let h=old.h.at_or(i,0f64)+p;
    return Projection{w:w,h:old.h.set(i,h)};
}
fn orthogonalize(cols:List<Column>,q:List<f64>,image:List<f64>)->Projection {
    var state:Projection=Projection{w:image,h:buffer_fill(length(cols)+1,0f64)};
    for pass in 0..2 {
        var i:u32=0;
        for col in cols {
            state=project(state,col.q,i);
            i=i+1;
        }
        state=project(state,q,i);
    }
    return state;
}
fn rotate(cols:List<Column>,input:Buffer<f64>)->List<f64> {
    var h:Buffer<f64>=input;
    var i:u32=0;
    for col in cols {
        let a=h.at_or(i,0f64);
        let b=h.at_or(i+1,0f64);
        h=h.set(i,col.cos*a+col.sin*b).set(i+1,-col.sin*a+col.cos*b);
        i=i+1;
    }
    return h.freeze();
}
fn extend(cols:List<Column>,col:Column)->List<Column> {
    var out:Buffer<Column>=Buffer.empty();
    for item in cols {out=out.push(item);}
    return out.push(col).freeze();
}
fn diagonal(h:List<f64>,j:u32,d:f64)->List<f64> {
    let out:Buffer<f64>=Buffer.empty();
    return repeat_until(j,out,fn(v)=>false,fn(i)=>fn(v)=>v.push(at(h,i))).push(d).freeze();
}
fn arnoldi(p:Plan,s:Cycle,used:u32)->Cycle {
    let image=product(p.scaled,s.q);
    let step=orthogonalize(s.basis,s.q,image);
    let w=step.w;
    let tail=euclidean(w);
    let invariant=tail<=7.105427357601002e-15f64*euclidean(image);
    let h=rotate(s.basis,step.h);
    let j=length(s.basis);
    let a=at(h,j);
    let b=if invariant {0f64} else {tail};
    let d=m.hypot(a,b);
    if d==0f64 {
        return Cycle{basis:s.basis,q:[],rhs:0f64,count:s.count+1,used:used,done:true,invariant:true,limited:false};
    }
    let c=a/d;
    let sn=b/d;
    let rhs= -sn*s.rhs;
    let col=Column{q:s.q,h:diagonal(h,j,d),cos:c,sin:sn,rhs:s.rhs*c};
    let q:List<f64>=if invariant {[]} else {w.map(fn(x)=>x/tail)};
    return Cycle{basis:extend(s.basis,col),q:q,rhs:rhs,count:s.count+1,used:used,
        done:invariant||m.abs(rhs)<=p.estimate,invariant:invariant,limited:false};
}
fn candidateCost(p:Plan,k:u32)->u32 {
    return length(p.matrix.values)+(k+5)*length(p.b)+wrapping_shr(k*(k+1),1);
}
fn iterate(p:Plan,s:Cycle,j:u32)->Cycle {
    let cost=length(p.matrix.values)+length(p.b)*(4*(j+1)+4)+6*(j+1);
    if s.used+cost+candidateCost(p,j+1)>p.opts.limit {
        return Cycle{basis:s.basis,q:[],rhs:0f64,count:s.count,used:s.used,done:true,invariant:false,limited:true};
    }
    return arnoldi(p,s,s.used+cost);
}
fn back(cols:List<Column>,i:u32,y:Buffer<f64>)->Buffer<f64> {
    var value:f64=0f64;
    var d:f64=0f64;
    var j:u32=0;
    for col in cols {
        if j==i {value=col.rhs;d=at(col.h,i);}
        if j>i {value=value-at(col.h,i)*y.at_or(j,0f64);}
        j=j+1;
    }
    return y.set(i,value/d);
}
fn candidate(x:List<f64>,cols:List<Column>)->List<f64> {
    let k=length(cols);
    let y=repeat_until(k,buffer_fill(k,0f64),fn(v)=>false,fn(j)=>fn(v)=>back(cols,k-1-j,v)).freeze();
    var guess:List<f64>=x;
    var i:u32=0;
    for col in cols {guess=combine(guess,col.q,at(y,i));i=i+1;}
    return guess;
}

fn done(s:State,status:String,used:u32,it:u32,products:u32)->State {
    return State{status:status,x:[],r:[],best:s.best,iterations:it,products:products,used:used,history:s.history};
}
fn verdict(p:Plan,x:List<f64>,iterations:u32,step:Cycle,guess:List<f64>,absolute:f64)->String {
    if absolute<=p.threshold {return "converged";}
    if step.invariant {return "breakdown";}
    if step.limited {return "work-limit";}
    if equal(guess,x) {return "stagnated";}
    if iterations+step.count>=p.opts.iterations {return "iteration-limit";}
    return "";
}
fn update(p:Plan,s:State,step:Cycle)->State {
    let k=length(step.basis);
    let it=s.iterations+step.count;
    let products=s.products+step.count;
    if k==0 {
        let status=if step.limited {"work-limit"} else {"breakdown"};
        return done(s,status,step.used,it,products);
    }
    let used=step.used+candidateCost(p,k);
    let guess=candidate(s.x,step.basis);
    if !finite(guess) {return done(s,"non-finite",used,it,products);}
    let test=measure(p.matrix,guess,p.b);
    if !is_finite(test.absolute) {return done(s,"non-finite",used,it,products+1);}
    let status=verdict(p,s.x,s.iterations,step,guess,test.absolute);
    let best=if test.absolute<s.best.absolute {
        Best{x:guess,absolute:test.absolute,row:test.row,signed:test.signed}
    } else {s.best};
    let history=if p.opts.history {s.history.push(Point{iterations:it,absolute:test.absolute})} else {s.history};
    return State{status:status,x:guess,r:test.r,best:best,iterations:it,products:products+1,used:used,history:history};
}
fn cycle(p:Plan,s:State)->State {
    let used=s.used+4*length(p.b);
    let prior=s.used;
    let it=s.iterations;
    let products=s.products;
    if used>p.opts.limit {return done(s,"work-limit",prior,it,products);}
    let initial=divide(s.r,p.scales);
    let beta=euclidean(initial);
    if !is_finite(beta) {return done(s,"non-finite",used,it,products);}
    if beta==0f64 {return done(s,"breakdown",used,it,products);}
    let q=initial.map(fn(x)=>x/beta);
    let start=Cycle{basis:[],q:q,rhs:beta,count:0,used:used,done:false,invariant:false,limited:false};
    let limit=min(min(length(q),p.opts.restart),p.opts.iterations-it);
    let next=repeat_until(limit,start,fn(old)=>old.done,fn(i)=>fn(old)=>iterate(p,old,i));
    return update(p,s,next);
}
fn finish(s:State,threshold:f64,scale:f64,restart:u32)->Report {
    return Report{status:s.status,best:s.best,threshold:threshold,relative:s.best.absolute/scale,
        iterations:s.iterations,products:s.products,used:s.used,restart:restart,history:s.history.freeze()};
}
fn begin(a:Matrix,b:List<f64>,x:List<f64>,opts:Options,threshold:f64)->State {
    let cost=length(a.values)+2*length(x);
    let empty=Best{x:x,absolute: -1f64,row:0,signed:0f64};
    let trace:Buffer<Point>=Buffer.empty();
    if cost>opts.limit {
        return State{status:"work-limit",x:x,r:[],best:empty,iterations:0,products:0,used:0,history:trace};
    }
    let test=measure(a,x,b);
    if !is_finite(test.absolute) {
        return State{status:"non-finite",x:x,r:[],best:empty,iterations:0,products:1,used:cost,history:trace};
    }
    let best=Best{x:x,absolute:test.absolute,row:test.row,signed:test.signed};
    let history=if opts.history {trace.push(Point{iterations:0,absolute:test.absolute})} else {trace};
    let used=cost+length(x)+length(a.values);
    let status=if test.absolute<=threshold {"converged"} else {
        if opts.iterations==0 {"iteration-limit"} else {if used>opts.limit {"work-limit"} else {""}}
    };
    return State{status:status,x:x,r:test.r,best:best,iterations:0,products:1,
        used:if status=="" {used} else {cost},history:history};
}
pub fn sparse(a:Matrix,b:List<f64>,x:List<f64>,opts:Options)->Report {
    let scale=norm(b);
    let threshold=m.max(opts.absolute,scale*opts.relative);
    let restart=min(length(b),opts.restart);
    let first=begin(a,b,x,opts,threshold);
    if first.status!="" {return finish(first,threshold,scale,restart);}
    let p=plan(a,b,threshold,opts);
    let result=repeat_until(opts.iterations,first,fn(v)=>v.status!="",fn(i)=>fn(v)=>cycle(p,v));
    return finish(result,threshold,scale,restart);
}
