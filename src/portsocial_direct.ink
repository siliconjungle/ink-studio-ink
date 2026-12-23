module StudioWorldDirect;
import "js_math.ink" as m;

// Row storage for the two elimination schemes. Band rows carry only the
// three diagonals and the extra upper diagonal introduced by pivoting.
record Row {a:List<f64>,rhs:f64,lo:f64,d:f64,hi:f64,second:f64,}
record State {rows:Buffer<Row>,used:u32,steps:u32,swaps:u32,status:String,}
record Report {solution:List<f64>,used:u32,steps:u32,swaps:u32,status:String,
    absolute:f64,relative:f64,threshold:f64,row:u32,signed:f64,}
record Controls {absolute:f64,relative:f64,pivot:f64,limit:u32,}
fn empty()->Row {return Row{a:[],rhs:0f64,lo:0f64,d:0f64,hi:0f64,second:0f64};}
fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn norm(v:List<f64>)->f64 {
    var scale:f64=0f64;
    for x in v {scale=m.max(scale,m.abs(x));}
    return scale;
}
fn denseRow(v:List<f64>,b:f64)->Row {
    let size=norm(v);
    let scale=if size==0f64 {1f64} else {size};
    return Row{a:v.map(fn(x)=>x/scale),rhs:b/scale,lo:0f64,d:0f64,hi:0f64,second:0f64};
}
fn bandRow(l:f64,d:f64,u:f64,b:f64)->Row {
    let size=m.max(m.abs(d),m.max(m.abs(l),m.abs(u)));
    let scale=if size==0f64 {1f64} else {size};
    return Row{a:[],rhs:b/scale,lo:l/scale,d:d/scale,hi:u/scale,second:0f64};
}
fn failed(s:State,used:u32,status:String)->State {
    let steps=s.steps;
    let swaps=s.swaps;
    return State{rows:s.rows,used:used,steps:steps,swaps:swaps,status:status};
}
fn eliminate(row:Row,p:Row,k:u32,n:u32)->Row {
    let ratio=at(row.a,k)/at(p.a,k);
    let next:Buffer<f64>=Buffer.empty();
    let values=repeat_until(n,next,fn(v)=>false,fn(j)=>fn(v)=>v.push(
        if j<=k {0f64} else {at(row.a,j)-ratio*at(p.a,j)}));
    return Row{a:values.freeze(),rhs:row.rhs-ratio*p.rhs,lo:0f64,d:0f64,hi:0f64,second:0f64};
}
record Search {rows:Buffer<Row>,index:u32,}
fn search(s:Search,i:u32,k:u32)->Search {
    let next=if m.abs(at(s.rows.at_or(i,empty()).a,k))>m.abs(at(s.rows.at_or(s.index,empty()).a,k)) {i} else {s.index};
    return Search{rows:s.rows,index:next};
}
fn replaceRow(rows:Buffer<Row>,i:u32,pivot:Row,k:u32,n:u32)->Buffer<Row> {
    let next=eliminate(rows.at_or(i,empty()),pivot,k,n);
    return rows.set(i,next);
}
fn denseStep(s:State,k:u32,n:u32,c:Controls)->State {
    let prior=s.used;
    let swaps=s.swaps;
    let used=prior+(n-k)*(n-k);
    if used>c.limit {return failed(s,prior,"work-limit");}
    let found=repeat_until(n-k-1,Search{rows:s.rows,index:k},fn(old)=>false,fn(i)=>fn(old)=>search(old,k+1+i,k));
    let p=found.index;
    let rows=found.rows;
    let pivot=rows.at_or(p,empty());
    if m.abs(at(pivot.a,k))<=c.pivot {return State{rows:rows,used:used,steps:k,swaps:swaps,status:"singular"};}
    let top=rows.at_or(k,empty());
    let swapped=rows.set(p,top).set(k,pivot);
    let next=repeat_until(n-k-1,swapped,fn(old)=>false,fn(i)=>fn(old)=>
        replaceRow(old,k+1+i,pivot,k,n));
    return State{rows:next,used:used,steps:k+1,swaps:if p==k {swaps} else {swaps+1},status:""};
}
fn bandStep(s:State,k:u32,n:u32,c:Controls)->State {
    let prior=s.used;
    let swaps=s.swaps;
    let used=prior+8;
    if used>c.limit {return failed(s,prior,"work-limit");}
    let a=s.rows.at_or(k,empty());
    let b=s.rows.at_or(k+1,empty());
    if m.max(m.abs(a.d),m.abs(b.lo))<=c.pivot {return failed(s,used,"singular");}
    if m.abs(a.d)>=m.abs(b.lo) {
        let ratio=b.lo/a.d;
        let next=Row{a:[],rhs:b.rhs-ratio*a.rhs,lo:0f64,d:b.d-ratio*a.hi,hi:b.hi,second:0f64};
        return State{rows:s.rows.set(k+1,next),used:used,steps:k+1,swaps:swaps,status:""};
    }
    let ratio=a.d/b.lo;
    let pivot=Row{a:[],rhs:b.rhs,lo:0f64,d:b.lo,hi:b.d,second:b.hi};
    let next=Row{a:[],rhs:a.rhs-ratio*b.rhs,lo:0f64,d:a.hi-ratio*b.d,hi: -ratio*b.hi,second:0f64};
    return State{rows:s.rows.set(k,pivot).set(k+1,next),used:used,steps:k+1,swaps:swaps+1,status:""};
}
fn back(row:Row,i:u32,n:u32,x:Buffer<f64>,band:Bool)->Buffer<f64> {
    if band {
        let first=if i+1<n {row.hi*x.at_or(i+1,0f64)} else {0f64};
        let second=if i+2<n {row.second*x.at_or(i+2,0f64)} else {0f64};
        return x.set(i,(row.rhs-first-second)/row.d);
    }
    let rhs=repeat_until(n-i-1,row.rhs,fn(v)=>false,fn(j)=>fn(v)=>v-at(row.a,i+j+1)*x.at_or(i+j+1,0f64));
    return x.set(i,rhs/at(row.a,i));
}
fn product(a:List<List<f64>>,x:List<f64>,i:u32,band:Bool)->f64 {
    if band {
        let left=if i>0 {at(a.at_or(0,[]),i-1)*at(x,i-1)} else {0f64};
        let right=if i+1<length(x) {at(a.at_or(2,[]),i)*at(x,i+1)} else {0f64};
        return at(a.at_or(1,[]),i)*at(x,i)+left+right;
    }
    let row=a.at_or(i,[]);
    return repeat_until(length(x),0f64,fn(v)=>false,fn(j)=>fn(v)=>v+at(row,j)*at(x,j));
}
fn stop(status:String,used:u32,steps:u32,swaps:u32,x:List<f64>)->Report {
    return Report{solution:x,used:used,steps:steps,swaps:swaps,status:status,
        absolute:0f64,relative:0f64,threshold:0f64,row:0,signed:0f64};
}
fn scaled(a:List<List<f64>>,b:List<f64>,i:u32,band:Bool)->Row {
    if !band {return denseRow(a.at_or(i,[]),at(b,i));}
    let l=if i>0 {at(a.at_or(0,[]),i-1)} else {0f64};
    return bandRow(l,at(a.at_or(1,[]),i),at(a.at_or(2,[]),i),at(b,i));
}
pub fn solve(a:List<List<f64>>,b:List<f64>,c:Controls,band:Bool)->Report {
    let n=length(b);
    let cost=if band {4*n} else {n*(n+1)};
    if cost>c.limit {return stop("work-limit",0,0,0,[]);}
    let start:Buffer<Row>=Buffer.empty();
    let values=repeat_until(n,start,fn(v)=>false,fn(i)=>fn(v)=>v.push(scaled(a,b,i,band))).freeze();
    if repeat_until(n,false,fn(bad)=>bad,fn(i)=>fn(bad)=>!is_finite(values.at_or(i,empty()).rhs)) {
        return stop("non-finite",cost,0,0,[]);
    }
    let initial=State{rows:repeat_until(n,Buffer.empty(),fn(v)=>false,fn(i)=>fn(v)=>v.push(values.at_or(i,empty()))),used:cost,steps:0,swaps:0,status:""};
    let count=if band {n-1} else {n};
    let s=repeat_until(count,initial,fn(v)=>v.status!="",fn(i)=>fn(v)=>
        if band {bandStep(v,i,n,c)} else {denseStep(v,i,n,c)});
    return substitute(a,b,c,band,s);
}
fn substitute(a:List<List<f64>>,b:List<f64>,c:Controls,band:Bool,s:State)->Report {
    let n=length(b);
    if s.status!="" {return stop(s.status,s.used,s.steps,s.swaps,[]);}
    let prior=s.used;
    let swaps=s.swaps;
    let used=prior+(if band {3*n} else {u32_from_f64(f64_from_u32(n*(n+1))/2f64).fold(fn(k)=>k,fn(unit)=>0)});
    if used>c.limit {return stop("work-limit",s.used,s.steps,s.swaps,[]);}
    if band&&m.abs(s.rows.at_or(n-1,empty()).d)<=c.pivot {return stop("singular",used,s.steps,s.swaps,[]);}
    let rows=s.rows.freeze();
    let x=repeat_until(n,buffer_fill(n,0f64),fn(v)=>false,fn(j)=>fn(v)=>
        back(rows.at_or(n-1-j,empty()),n-1-j,n,v,band)).freeze();
    var ok:Bool=true;
    for v in x {ok=ok&&is_finite(v);}
    if !ok {return stop("non-finite",used,n,swaps,[]);}
    let total=used+(if band {4*n-2} else {n*(n+1)});
    if total>c.limit {return stop("work-limit",used,n,swaps,x);}
    return residual(a,b,c,band,x,total,swaps);
}
fn residual(a:List<List<f64>>,b:List<f64>,c:Controls,band:Bool,x:List<f64>,total:u32,swaps:u32)->Report {
    let n=length(b);
    var ok:Bool=true;
    var absolute:f64=0f64;
    var signed:f64=0f64;
    var row:u32=0;
    var i:u32=0;
    for value in b {
        let delta=value-product(a,x,i,band);
        let mag=m.abs(delta);
        if !is_finite(mag)||mag>absolute {absolute=mag;signed=delta;row=i;}
        ok=ok&&is_finite(mag);
        i=i+1;
    }
    if !ok {return stop("non-finite",total,n,swaps,x);}
    let scale=norm(b);
    let threshold=m.max(c.absolute,c.relative*scale);
    return Report{solution:x,used:total,steps:n,swaps:swaps,status:if absolute<=threshold {"converged"} else {"residual"},
        absolute:absolute,relative:absolute/scale,threshold:threshold,row:row,signed:signed};
}
