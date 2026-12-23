module StudioPortfieldAssembly;
import "geometry_profile.ink" as g;
import "rig.ink" as r;
record Piece {min:f64,max:f64,length:f64,cost:f64,}
record State {low:f64,high:f64,count:u32,cost:f64,}
record Edge {low:f64,high:f64,count:u32,cost:f64,priority:f64,index:u32,}
record Batch {checks:u32,exhausted:Bool,edges:List<Edge>,}
record Slot {left:f64,right:f64,center:f64,span:f64,}
fn empty()->Piece {return Piece{min:0f64,max:0f64,length:0f64,cost:0f64};}
fn unitPrice(p:Piece)->f64 {return p.cost/p.max;}
pub fn rate(items:List<Piece>,fewest:Bool)->f64 {
    let price=foldl(items,f64_from_bits(9218868437227405312),fn(p)=>fn(v)=>r.min(v,unitPrice(p)));
    let span=foldl(items,0f64,fn(p)=>fn(v)=>r.max(v,p.max));
    return if fewest {1f64/span} else {price};
}
pub fn rank(chars:List<u32>,seed:u32)->u32 {
    return foldl(chars,seed,fn(c)=>fn(v)=>(v^c)*16777619);
}
fn tolerance(span:f64)->f64 {return 1e-8f64+1e-10f64*span;}
pub fn fits(span:f64,high:f64)->Bool {return high>=span-tolerance(span);}
pub fn relax(q:State,span:f64,items:List<Piece>,usable:List<Bool>,fewest:Bool,price:f64,checks:u32,limit:u32)->Batch {
    var work:u32=checks;
    var edges:Buffer<Edge>=Buffer.empty();
    for i in g.indices(length(items)) {
        let p=items.at_or(i,empty());
        let low=q.low+p.min;
        let high=q.high+p.max;
        let cost=q.cost+if fewest {1f64} else {p.cost};
        if work<limit && low<=span+tolerance(span) && usable.at_or(i,false) {
            let priority=cost+r.max(0f64,span-high)*price;
            edges=edges.push(Edge{low:low,high:high,count:q.count+1,cost:cost,priority:priority,index:i});
        }
        work=work+1;
    }
    return Batch{checks:if work>limit {limit} else {work},exhausted:work>limit,edges:edges.freeze()};
}
pub fn prior(a:f64,i:u32,b:f64,j:u32)->Bool {return a<b || a==b && i<j;}
pub fn price(items:List<Piece>)->f64 {return foldl(items,0f64,fn(p)=>fn(a)=>a+p.cost);}
fn slack(p:Piece,d:f64)->f64 {return if d>0f64 {p.max-p.length} else {p.length-p.min};}
pub fn distribute(items:List<Piece>,span:f64,start:f64,end:f64,total:f64)->List<Slot> {
    let delta=span-foldl(items,0f64,fn(p)=>fn(a)=>a+p.length);
    let flex=foldl(items,0f64,fn(p)=>fn(a)=>a+slack(p,delta));
    var left:f64=start;
    var slots:Buffer<Slot>=Buffer.empty();
    for i in g.indices(length(items)) {
        let p=items.at_or(i,empty());
        let run=p.length+if flex>1e-8f64 {delta*slack(p,delta)/flex} else {0f64};
        let right=if i+1==length(items) {end} else {left+run/total};
        slots=slots.push(Slot{left:left,right:right,center:(left+right)*0.5f64,span:(right-left)*total});
        left=right;
    }
    return slots.freeze();
}
