module StudioSupplyTrace;
import "portagents_contract.ink" as c;

record Incident {account:u32,reason:String,}
record Row {kind:String,src:u32,dst:u32,inputs:List<u32>,outputs:List<u32>,stock:f64,shipments:List<f64>,
    status:String,reason:String,blocked:List<Incident>,idle:Bool,}
record Stop {node:u32,reason:String,detail:String,index:u32,}
record Edge {src:u32,dst:u32,relation:String,}
record Visit {upstream:List<u32>,relation:String,stops:List<Stop>,inTransit:f64,}
record Node {id:u32,inTransit:f64,}
record SupplyReport {nodes:List<Node>,edges:List<Edge>,stops:List<Stop>,truncated:Bool,}
pub fn validLimit(limit:f64)->Bool {return c.integer(limit,1f64,512f64);}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn empty()->Row {
    return Row{kind:"",src:0,dst:0,inputs:[],outputs:[],stock:0f64,shipments:[],status:"",reason:"",blocked:[],idle:false};
}
// Rows are in stock, process, link order. Each stock's suppliers retain
// that order, including multiple distinct routes to the same account.
fn suppliers(rows:List<Row>,n:u32)->List<List<u32>> {
    var result:Buffer<List<u32>>=buffer_fill(n,[]);
    var i:u32=0;
    for row in rows {
        let targets=if row.kind=="link" {[row.dst]} else {row.outputs};
        for key in targets {
            let next=result.at_or(key,[]).concat([i]);
            result=result.set(key,next);
        }
        i=i+1;
    }
    return result.freeze();
}
fn stock(i:u32,row:Row,sources:List<u32>)->Visit {
    let stop=Stop{node:i,reason:"no-configured-supplier",detail:"pin",index:i};
    return Visit{upstream:sources,relation:"supplies",inTransit:0f64,
        stops:if length(sources)==0&&row.stock==0f64 {[stop]} else {[]}};
}
fn link(i:u32,row:Row)->Visit {
    var sum:f64=0f64;
    for amount in row.shipments {sum=sum+amount;}
    let reason=if row.reason==""&&row.status=="disabled" {"disabled"} else {row.reason};
    let draw=reason==""||reason=="source-empty";
    let detail=if reason=="source-empty" {"balance"} else {if reason=="destination-full" {"pin"} else {
        if row.reason!="" {"obstruction"} else {""}}};
    let stop=Stop{node:i,reason:reason,detail:detail,index:if draw {row.src} else {row.dst}};
    return Visit{upstream:if draw {[row.src]} else {[]},relation:"draws-from",inTransit:sum,
        stops:if reason!="" {[stop]} else {[]}};
}
fn process(i:u32,row:Row,root:Bool)->Visit {
    var sources:Buffer<u32>=Buffer.empty();
    var stops:Buffer<Stop>=Buffer.empty();
    if row.status=="disabled"||row.status=="paused"||row.status=="batch-limit" {
        stops=stops.push(Stop{node:i,reason:row.status,detail:"",index:0});
    } else {
        var j:u32=0;
        for item in row.blocked {
            stops=stops.push(Stop{node:i,reason:item.reason,detail:"part",index:j});
            if item.reason=="missing-stock" {sources=sources.push(item.account);}
            j=j+1;
        }
        if root&&row.idle&&length(row.blocked)==0 {
            for key in row.inputs {sources=sources.push(key);}
        }
    }
    return Visit{upstream:sources.freeze(),relation:"requires",stops:stops.freeze(),inTransit:0f64};
}
fn visit(i:u32,row:Row,root:Bool,sources:List<u32>)->Visit {
    if row.kind=="stock" {return stock(i,row,sources);}
    if row.kind=="link" {return link(i,row);}
    return process(i,row,root);
}
record Walk {queue:Buffer<u32>,seen:Buffer<Bool>,count:u32,truncated:Bool,edges:Buffer<Edge>,}
fn follow(w:Walk,i:u32,result:Visit,limit:u32)->Walk {
    var seen:Buffer<Bool>=w.seen;
    var queue:Buffer<u32>=w.queue;
    var edges:Buffer<Edge>=w.edges;
    var count:u32=w.count;
    var truncated:Bool=w.truncated;
    for src in result.upstream {
        if !seen.at_or(src,false) {
            if count>=limit {truncated=true;} else {
                seen=seen.set(src,true);
                queue=queue.set(count,src);
                count=count+1;
            }
        }
        if seen.at_or(src,false) {edges=edges.push(Edge{src:src,dst:i,relation:result.relation});}
    }
    return Walk{queue:queue,seen:seen,count:count,truncated:truncated,edges:edges};
}
pub fn trace(rows:List<Row>,accounts:u32,root:u32,limit:u32)->SupplyReport {
    let graph=suppliers(rows,accounts);
    var walk:Walk=Walk{queue:buffer_fill(limit,root),seen:buffer_fill(length(rows),false).set(root,true),
        count:1,truncated:false,edges:Buffer.empty()};
    var nodes:Buffer<Node>=Buffer.empty();
    var stops:Buffer<Stop>=Buffer.empty();
    for pos in indices(limit) {
        if pos<walk.count {
            let i=walk.queue.at_or(pos,0);
            let result=visit(i,rows.at_or(i,empty()),i==root,graph.at_or(i,[]));
            nodes=nodes.push(Node{id:i,inTransit:result.inTransit});
            for stop in result.stops {stops=stops.push(stop);}
            walk=follow(walk,i,result,limit);
        }
    }
    return SupplyReport{nodes:nodes.freeze(),edges:walk.edges.freeze(),stops:stops.freeze(),truncated:walk.truncated};
}

// Root selection is separate from graph traversal. A caller may specify
// an explicit link or account even when the key comes from another field.
record Argument {present:Bool,defined:Bool,key:String,}
record Query {process:Argument,link:Argument,account:Argument,container:Argument,resource:Argument,entity:String,}
record Address {kind:String,key:String,checkPair:Bool,}
pub fn pin(prefix:String,key:String)->String {return string_concat(prefix,string_concat("/",key));}
pub fn names(prefix:String,keys:List<String>)->List<String> {
    return keys.map(fn(key)=>pin(prefix,key));
}
fn unqualify(key:String,system:String)->String {
    let prefix=string_concat(system,"/");
    let start=string_byte_len(prefix);
    if string_find(key,prefix,0).fold(fn(i)=>i==0,fn(u)=>false) {
        return string_slice(key,start,string_byte_len(key)).fold(fn(s)=>s,fn(u)=>"");
    }
    return key;
}
pub fn resolve(system:String,q:Query)->Address {
    let key=if q.process.defined {q.process.key} else {if q.link.defined {q.link.key} else {
        if q.account.defined {q.account.key} else {q.entity}}};
    if q.link.present {return Address{kind:"link",key:key,checkPair:false};}
    if q.account.present {return Address{kind:"stock",key:unqualify(key,system),checkPair:false};}
    if q.container.present&&q.resource.present {
        return Address{kind:"stock",key:string_concat(q.container.key,string_concat(".",q.resource.key)),checkPair:true};
    }
    return Address{kind:"process",key:key,checkPair:false};
}
pub fn matchPair(q:Query,container:String,resource:String)->Bool {
    return q.container.key==container&&q.resource.key==resource;
}
