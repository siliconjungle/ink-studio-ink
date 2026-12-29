module Studio.GeometryRoutesTransport;
import "geometry_routes_conductance.ink" as c;
import "geometry_routes.ink" as route;
import "geometry_routes_hull.ink" as hull;
import "geometry_math.ink" as m;
import "portcurve_transport.ink" as kernel;
import "portauthor_records.ink" as records;
import "rig.ink" as v;
import "js_math.ink" as js;

record Options {dt:f64,reinforce:f64,decay:f64,flowScale:f64,exponent:f64,tolerance:f64,maxIterations:u32,maxWork:u32,}
record Node {id:String,at:Option<v.Point>,pressure:Option<f64>,}
record Edge {id:String,from:String,to:String,points:Option<List<v.Point>>,resistance:Option<f64>,
    minCapacity:f64,maxCapacity:f64,capacity:Option<f64>,integrity:f64,reinforce:Option<f64>,decay:Option<f64>,flowScale:Option<f64>,}
record Line {id:String,from:String,to:String,route:Option<route.Route>,resistance:f64,minCapacity:f64,maxCapacity:f64,}
record Network {options:Options,nodes:List<Node>,lines:List<Line>,solver:c.Graph,rates:List<kernel.Capacity>,}
record Prepared {network:Network,controls:c.Controls,}
pub fn defaults()->Options {
    return Options{dt:0.1f64,reinforce:2.8f64,decay:0.78f64,flowScale:0.025f64,exponent:1f64,
        tolerance:1e-9f64,maxIterations:1200,maxWork:36000000};
}
pub fn node(id:String,pressure:Option<f64>)->Node {return Node{id:id,at:None,pressure:pressure};}
pub fn edge(id:String,from:String,to:String)->Edge {
    return Edge{id:id,from:from,to:to,points:None,resistance:None,minCapacity:0.02f64,maxCapacity:1f64,
        capacity:None,integrity:1f64,reinforce:None,decay:None,flowScale:None};
}
fn range(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x) && x>=lo && x<=hi;}
fn adjustment(growth:f64,loss:f64,scale:f64)->Bool {
    return range(growth,0f64,1000f64) && range(loss,0f64,1000f64) && range(scale,1e-6f64,1e4f64);
}
fn valid(n:u32,edges:u32,o:Options)->Bool {
    return n>0 && n<=4096 && edges>0 && edges<=24000 && range(o.dt,1e-5f64,1f64) &&
        adjustment(o.reinforce,o.decay,o.flowScale) && range(o.exponent,0.1f64,8f64) && range(o.tolerance,1e-13f64,1e-3f64) &&
        o.maxIterations>=1 && o.maxIterations<=10000 && o.maxWork>=1 && o.maxWork<=200000000;
}
fn pin(pressure:Option<f64>)->Bool {return pressure.fold(fn(x)=>range(x,0f64,1f64),fn(u)=>true);}
// Source IDs count UTF-16 code units. A supplementary code point uses
// two units even though its UTF-8 encoding has four bytes.
fn units(byte:u32)->u32 {
    if byte<128 {return 1;}
    if byte<192 {return 0;}
    return if byte>=240 {2} else {1};
}
fn name(id:String)->Bool {
    let n=string_byte_len(id);
    if n==0 || n>384 {return false;}
    let size:u32=repeat_until(n,0,fn(k)=>k>128,fn(i)=>fn(k)=>k+units(string_byte_at(id,i).fold(fn(x)=>x,fn(u)=>0)));
    return size<=128;
}
fn hash(id:String)->u32 {return m.unsigned(records.hashText(id,None));}
record Lookup {id:String,index:u32,at:Option<v.Point>,}
record Names {nodes:Map<u32,List<Lookup>>,ok:Bool,}
fn lookup(entries:List<Lookup>,id:String)->Lookup {
    let blank=Lookup{id:"",index:4096,at:None};
    return foldl(entries,blank,fn(row)=>fn(result)=>if row.id==id {row} else {result});
}
fn catalog(nodes:List<Node>)->Names {
    var table:Map<u32,List<Lookup>>=Map.empty();
    var ok:Bool=true;
    var index:u32=0;
    for item in nodes {
        if ok {
            let key=hash(item.id);
            let rows=table.get_or(key,[]);
            ok=name(item.id) && lookup(rows,item.id).index==4096 && pin(item.pressure) && item.at.fold(fn(q)=>hull.point(q),fn(u)=>true);
            table=table.set(key,rows.concat([Lookup{id:item.id,index:index,at:item.at}]));
            index=index+1;
        }
    }
    return Names{nodes:table,ok:ok};
}
fn rate(x:Edge,o:Options)->kernel.Capacity {
    return kernel.Capacity{minCapacity:x.minCapacity,maxCapacity:x.maxCapacity,growth:x.reinforce.fold(fn(v0)=>v0,fn(u)=>o.reinforce),
        loss:x.decay.fold(fn(v0)=>v0,fn(u)=>o.decay),scale:x.flowScale.fold(fn(v0)=>v0,fn(u)=>o.flowScale)};
}
fn fits(x:Edge,capacity:f64,r:kernel.Capacity)->Bool {
    return name(x.id) && range(x.minCapacity,1e-6f64,1e4f64) && range(x.maxCapacity,x.minCapacity,1e4f64) &&
        range(capacity,x.minCapacity,x.maxCapacity) && range(x.integrity,0f64,1f64) && adjustment(r.growth,r.loss,r.scale);
}
fn points(x:Edge,a:Lookup,b:Lookup)->Result<List<v.Point>,String> {
    let first=a.at.fold(fn(q)=>q,fn(u)=>v.zero());
    let last=b.at.fold(fn(q)=>q,fn(u)=>v.zero());
    let located=a.at!=None && b.at!=None;
    if x.points==None {return Ok(if located {[first,last]} else {[]});}
    let path=x.points.fold(fn(rows)=>rows,fn(u)=>[]);
    let n=length(path);
    if !located || n<2 || n>4097 || !foldl(path,true,fn(q)=>fn(ok)=>ok && hull.point(q)) ||
        m.dist(first,path.at_or(0,v.zero()))>1e-7f64 || m.dist(last,path.at_or(n-1,v.zero()))>1e-7f64 {
        return Err(c.issue("edge points must meet their positioned endpoints"));
    }
    return Ok(path);
}
record Validated {line:Line,edge:c.Edge,rate:kernel.Capacity,capacity:f64,integrity:f64,pointCount:u32,}
fn invalidEdge()->String {return c.issue("invalid edge, endpoints, or capacity controls");}
fn validate(x:Edge,a:Lookup,b:Lookup,o:Options,used:u32)->Result<Validated,String> {
    let params=rate(x,o);
    let capacity=x.capacity.fold(fn(value)=>value,fn(u)=>js.min(x.maxCapacity,js.max(x.minCapacity,0.18f64)));
    if a.index==4096 || b.index==4096 || a.index==b.index || !fits(x,capacity,params) {return Err(invalidEdge());}
    let path=points(x,a,b)?;
    let pointCount=used+length(path);
    if pointCount>250000 {return Err(c.issue("authored routes exceed their point budget"));}
    let r=if length(path)>0 {route.polyline(path,route.upward())} else {route.invalid(0)};
    if r.error!=0 {return Err("Route segments need distinct points and finite length");}
    let resistance=x.resistance.fold(fn(value)=>value,fn(u)=>r.length);
    if !range(resistance,0f64,1e7f64) {return Err(c.issue("invalid edge resistance"));}
    let line=Line{id:x.id,from:x.from,to:x.to,route:if length(path)>0 {Some(r)} else {None},
        resistance:resistance,minCapacity:x.minCapacity,maxCapacity:x.maxCapacity};
    return Ok(Validated{line:line,edge:c.Edge{a:a.index,b:b.index,resistance:resistance},
        rate:params,capacity:capacity,integrity:x.integrity,pointCount:pointCount});
}
fn empty()->Validated {
    let line=Line{id:"",from:"",to:"",route:None,resistance:0f64,minCapacity:0f64,maxCapacity:0f64};
    let arc=c.Edge{a:0,b:0,resistance:0f64};
    return Validated{line:line,edge:arc,rate:rate(edge("","",""),defaults()),capacity:0f64,integrity:0f64,pointCount:0};
}
fn validateEdges(names:Names,edges:List<Edge>,o:Options)->Result<List<Validated>,String> {
    var table:Map<u32,List<String>>=Map.empty();
    var checked:Buffer<Validated>=Buffer.empty();
    var used:u32=0;
    var issue:String="";
    for x in edges {
        if issue=="" {
            let key=hash(x.id);
            let ids=table.get_or(key,[]);
            if foldl(ids,false,fn(id)=>fn(found)=>found || x.id==id) {issue=invalidEdge();}
            else {
                let a=lookup(names.nodes.get_or(hash(x.from),[]),x.from);
                let b=lookup(names.nodes.get_or(hash(x.to),[]),x.to);
                let choice=validate(x,a,b,o,used);
                issue=choice.fold(fn(row)=>"",fn(err)=>err);
                let item=choice.fold(fn(row)=>row,fn(err)=>empty());
                used=item.pointCount;
                checked=checked.push(item);
                table=table.set(key,ids.concat([x.id]));
            }
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(checked.freeze());
}
fn prepare(nodes:List<Node>,edges:List<Edge>,o:Options)->Result<Prepared,String> {
    if !valid(length(nodes),length(edges),o) {return Err(c.issue("invalid graph or solver controls"));}
    let names=catalog(nodes);
    if !names.ok {return Err(c.issue("nodes need unique IDs and valid points or pressures"));}
    let checked=validateEdges(names,edges,o)?;
    let solver=c.Graph{size:length(nodes),edges:checked.map(fn(x)=>x.edge),tolerance:o.tolerance,maxIterations:o.maxIterations,maxWork:o.maxWork};
    let network=Network{options:o,nodes:nodes,lines:checked.map(fn(x)=>x.line),solver:solver,rates:checked.map(fn(x)=>x.rate)};
    let controls=c.Controls{capacity:checked.map(fn(x)=>x.capacity),integrity:checked.map(fn(x)=>x.integrity),boundary:nodes.map(fn(x)=>x.pressure)};
    return Ok(Prepared{network:network,controls:controls});
}
