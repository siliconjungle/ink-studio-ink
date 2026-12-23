module StudioGeometryDistance;

// Squared Euclidean transform of independent voxel-center scanlines.
// One envelope handles both planar image masks and anisotropic 3D fields.
// Owners refer to original cells, even when a line crosses a periodic edge.
record Line { costs:List<f64>,owners:List<f64>, }
record Output { costs:Buffer<f64>,owners:Buffer<f64>, }
record Axis { start:u32,width:u32,period:u32,step:f64, }
record Envelope { sites:Buffer<u32>,borders:Buffer<f64>,used:u32, }
record Search { stack:Envelope,border:f64,done:Bool, }

fn infinity()->f64 {return f64_from_bits(9218868437227405312);}
fn index(axis:Axis,p:u32)->u32 {return axis.start+rem_or(p,axis.width,0);}
fn level(line:Line,axis:Axis,p:u32)->f64 {return line.costs.at_or(index(axis,p),infinity());}
pub fn crossing(x:f64,y:f64,a:f64,b:f64,step:f64)->f64 {
    return (x+y)*0.5f64+(a-b)/(2f64*step*(x-y));
}
pub fn cost(a:f64,x:f64,y:f64,step:f64)->f64 {return a+step*((x-y)*(x-y));}

fn compare(line:Line,axis:Axis,p:u32,value:f64,stack:Envelope)->Search {
    let k=stack.used-1;
    let q=stack.sites.at_or(k,0);
    let border=crossing(f64_from_u32(p),f64_from_u32(q),value,level(line,axis,q),axis.step);
    if border>stack.borders.at_or(k,0f64) {return Search{stack:stack,border:border,done:true};}
    return Search{stack:Envelope{..stack,used:k},border: -infinity(),done:false};
}
fn insert(line:Line,axis:Axis,p:u32,stack:Envelope)->Envelope {
    let value=level(line,axis,p);
    if !is_finite(value) {return stack;}
    let used=stack.used;
    let initial=Search{stack:stack,border: -infinity(),done:false};
    let top=repeat_until(used,initial,fn(s)=>s.done||s.stack.used==0,
        fn(i)=>fn(s)=>compare(line,axis,p,value,s.stack));
    let k=top.stack.used;
    return Envelope{sites:top.stack.sites.set(k,p),borders:top.stack.borders.set(k,top.border),used:k+1};
}
fn envelope(line:Line,axis:Axis)->Envelope {
    let span=axis.width+axis.period*2;
    let empty=Envelope{sites:buffer_fill(span,0),borders:buffer_fill(span,0f64),used:0};
    return repeat_until(span,empty,fn(s)=>false,fn(p)=>fn(s)=>insert(line,axis,p,s));
}
fn append(line:Line,axis:Axis,out:Output)->Output {
    let stack=envelope(line,axis);
    let used=stack.used;
    let sites=stack.sites.freeze();
    let borders=stack.borders.freeze();
    var costs:Buffer<f64>=out.costs;
    var owners:Buffer<f64>=out.owners;
    var active:u32=0;
    for i in buffer_fill(axis.width,0).freeze().map_indexed(fn(i)=>fn(unused)=>i) {
        let x=f64_from_u32(i+axis.period);
        // Discarded slots can hold old borders. Restrict to the live
        // envelope and stop on equality so ties retain the earlier site.
        active=repeat_until(used,active,fn(k)=>k+1>=used||borders.at_or(k+1,infinity())>=x,fn(j)=>fn(k)=>k+1);
        let q=if used==0 {i} else {sites.at_or(active,0)};
        costs=costs.push(cost(level(line,axis,q),x,f64_from_u32(q),axis.step));
        if length(line.owners)>0 {owners=owners.push(line.owners.at_or(index(axis,q),-1f64));}
    }
    return Output{costs:costs,owners:owners};
}
// Each batch packs an integral number of consecutive lanes. The transport
// never has to materialize a whole multi-million-cell field as Ink records.
pub fn sweep(values:List<f64>,owners:List<f64>,width:u32,wrap:Bool,spacing:f64)->Line {
    let line=Line{costs:values,owners:owners};
    let axis=Axis{start:0,width:width,period:if wrap {width} else {0},step:spacing*spacing};
    let empty=Output{costs:Buffer.empty(),owners:Buffer.empty()};
    let all=repeat_until(quot_or(length(values),width,0),empty,fn(o)=>false,
        fn(i)=>fn(o)=>append(line,Axis{..axis,start:i*width},o));
    return Line{costs:all.costs.freeze(),owners:all.owners.freeze()};
}

pub fn seed(mask:List<u32>,start:u32,inside:Bool,indices:Bool)->Line {
    let costs=mask.map(fn(v)=>if (v==0)==inside {0f64} else {infinity()});
    let owners:List<f64>=if indices {
        costs.map_indexed(fn(i)=>fn(v)=>if v==0f64 {f64_from_u32(start+i)} else {-1f64})
    } else {[]};
    return Line{costs:costs,owners:owners};
}
record Distances { distance:List<f64>,squared:List<f64>,nearest:List<f64>, }
pub fn finish(mask:List<u32>,outside:Line,inside:Line)->Distances {
    var distances:Buffer<f64>=Buffer.empty();
    var squared:Buffer<f64>=Buffer.empty();
    var nearest:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for on in mask {
        let negative=length(inside.costs)>0&&on!=0;
        let line=if negative {inside} else {outside};
        let value=line.costs.at_or(i,infinity());
        squared=squared.push(value);
        distances=distances.push(if negative {-sqrt(value)} else {sqrt(value)});
        if length(line.owners)>0 {nearest=nearest.push(line.owners.at_or(i,-1f64));}
        i=i+1;
    }
    return Distances{distance:distances.freeze(),squared:squared.freeze(),nearest:nearest.freeze()};
}
pub fn location(x:u32,y:u32,z:u32,width:u32,height:u32)->u32 {return (z*height+y)*width+x;}
