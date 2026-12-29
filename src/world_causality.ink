module Studio.WorldCausality;
import "std:json" as json;
import "std:binary64_decimal" as decimal;
import "portworld_core.ink" as core;
import "splats_provenance.ink" as names;

// pu17-world-causality. The checkpoint retains heads even after their
// causes leave the ring. These references become explicit traversal gaps.
record Policy {limit:u32,inspection:Bool,}
pub fn policy(enabled:Bool,limit:Option<f64>,inspection:Bool)->Result<Option<Policy>,String> {
    if !enabled {return Ok(None);}
    let n=limit.fold(fn(x)=>x,fn(unit)=>2048f64);
    if !core.retention_limit(n) {return Err("Causality limit must be 1–20000");}
    return Ok(Some(Policy{limit:u32_from_f64(n).fold(fn(v)=>v,fn(unit)=>0),inspection:inspection}));
}
pub fn savedReference(value:String,tick:u32)->Bool {return core.saved(value,f64_from_u32(tick));}
record Port {system:String,key:String,value:json.Json,initial:json.Json,events:Bool,}
record Link {from:String,to:String,delay:u32,buffered:Bool,crossing:Bool,}
record Layout {inputs:List<Port>,outputs:List<Port>,incoming:List<Link>,systems:List<String>,}
record Head {port:String,ref:String,}
record Bag {key:String,refs:List<String>,}
record Delay {key:String,slots:List<List<String>>,}
record Node {
    id:String,tick:u32,category:String,system:String,kind:String,data:json.Json,parents:List<String>,
    port:String,event:String,basis:String,substep:Option<u32>,beatId:String,
}
record State {
    nodes:List<Node>,dropped:f64,outputs:List<Head>,inputs:List<Head>,manual:List<Bag>,
    delays:List<Delay>,buffers:List<Bag>,actions:List<Bag>,
}
fn number(i:u32)->String {return decimal.finite(f64_from_u32(i)).fold(fn(s)=>s,fn(unit)=>"0");}
fn ref(tick:u32,i:u32)->String {
    return string_concat("c.",string_concat(number(tick),string_concat(".",number(i))));
}
fn name(p:Port)->String {return string_concat(p.system,string_concat("/",p.key));}
fn contains(keys:List<String>,key:String)->Bool {return foldl(keys,false,fn(k)=>fn(found)=>found || k==key);}
fn find(rows:List<Head>,key:String)->String {
    return foldl(rows,"",fn(h)=>fn(found)=>if h.port==key {h.ref} else {found});
}
fn delayed(l:Link)->Bool {return l.delay>0 && !l.crossing;}
pub fn node(category:String,system:String,kind:String,data:json.Json)->Node {
    return Node{id:"",tick:0,category:category,system:system,kind:kind,data:data,parents:[],
        port:"",event:"",basis:"",substep:None,beatId:""};
}
fn blank()->Node {return node("","","",json.object([]));}
fn root(category:String,p:Port,value:json.Json,i:u32)->Node {
    let data=json.object([json.Member{key:"value",value:value}]);
    return Node{..node(category,p.system,"initial-signal",data),id:ref(0,i),port:name(p)};
}
fn head(n:Node)->Head {return Head{port:n.port,ref:n.id};}
fn retain(rows:List<Node>,limit:u32)->List<Node> {
    return if length(rows)>limit {rows.drop(length(rows)-limit)} else {rows};
}
record Seed {extra:List<Node>,delays:List<Delay>,}
fn seedDelays(layout:Layout,heads:List<Head>,start:u32)->Seed {
    var extra:List<Node>=[];
    var delays:Buffer<Delay>=Buffer.empty();
    for link in layout.incoming {
        if delayed(link) {
            var parents:List<String>=[];
            for p in layout.outputs {
                if !link.buffered && name(p)==link.from {
                    var key:String=find(heads,link.from);
                    if p.initial!=p.value {
                        key=find(extra.map(fn(row)=>head(row)),link.from);
                        if key=="" {
                            let row=root("default",p,p.initial,start+length(extra));
                            extra=extra.concat([row]);
                            key=row.id;
                        }
                    }
                    parents=[key];
                }
            }
            delays=delays.push(Delay{key:link.to,slots:buffer_fill(link.delay,parents).freeze()});
        }
    }
    return Seed{extra:extra,delays:delays.freeze()};
}
pub fn initial(layout:Layout,settings:Policy)->State {
    let inputs=layout.inputs.map_indexed(fn(i)=>fn(p)=>root("input",p,p.initial,i));
    let outputs=layout.outputs.map_indexed(fn(i)=>fn(p)=>root("output",p,p.value,length(inputs)+i));
    let heads=outputs.map(fn(n)=>head(n));
    let seed=seedDelays(layout,heads,length(inputs)+length(outputs));
    let rows=inputs.concat(outputs).concat(seed.extra);
    let kept=retain(rows,settings.limit);
    let linked=layout.incoming.map(fn(l)=>l.to);
    let manual=inputs.filter(fn(n)=>!contains(linked,n.port)).map(fn(n)=>Bag{key:n.port,refs:[n.id]});
    return State{nodes:kept,dropped:f64_from_u32(length(rows)-length(kept)),outputs:heads,
        inputs:inputs.map(fn(n)=>head(n)),manual:manual,delays:seed.delays,buffers:[],actions:[]};
}
fn unique(keys:List<String>)->Bool {return length(names.dictionary(keys).first)==length(keys);}
fn validHeads(rows:List<Head>,keys:List<String>,tick:u32)->Bool {
    return length(rows)==length(keys) && unique(rows.map(fn(h)=>h.port)) &&
        foldl(rows,true,fn(h)=>fn(ok)=>ok && contains(keys,h.port) && savedReference(h.ref,tick));
}
fn validRefs(keys:List<String>,tick:u32)->Bool {
    return length(keys)<=64 && foldl(keys,true,fn(key)=>fn(ok)=>ok && savedReference(key,tick));
}
fn validBags(bags:List<Bag>,keys:List<String>,tick:u32)->Bool {
    return unique(bags.map(fn(b)=>b.key)) &&
        foldl(bags,true,fn(b)=>fn(ok)=>ok && contains(keys,b.key) && validRefs(b.refs,tick));
}
fn validDelays(rows:List<Delay>,layout:Layout,tick:u32)->Bool {
    let links=layout.incoming.filter(fn(l)=>delayed(l));
    if length(rows)!=length(links) || !unique(rows.map(fn(d)=>d.key)) {return false;}
    var ok:Bool=true;
    for d in rows {
        let matchRow=foldl(links,false,fn(l)=>fn(found)=>found || (l.to==d.key && l.delay==length(d.slots)));
        ok=ok && matchRow && foldl(d.slots,true,fn(keys)=>fn(good)=>good && validRefs(keys,tick));
    }
    return ok;
}
fn validNodes(nodes:List<Node>,tick:u32)->Bool {
    var prior:String="";
    var ok:Bool=true;
    for n in nodes {
        ok=ok && core.valid_node(n.id,f64_from_u32(n.tick),f64_from_u32(tick),prior,n.parents) &&
            core.identifier(n.system) && core.identifier(n.kind) && json.members(n.data).fold(fn(m)=>true,fn(e)=>false);
        prior=n.id;
    }
    return ok;
}
pub fn validate(s:State,tick:u32,layout:Layout,settings:Policy)->Result<State,String> {
    if length(s.nodes)>settings.limit || !core.inside(s.dropped,0f64,9007199254740991f64) || floor(s.dropped)!=s.dropped {
        return Err("Malformed causal checkpoint");
    }
    if !validNodes(s.nodes,tick) {return Err("Invalid saved causal node");}
    let inputs=layout.inputs.map(fn(p)=>name(p));
    if !validHeads(s.outputs,layout.outputs.map(fn(p)=>name(p)),tick) || !validHeads(s.inputs,inputs,tick) ||
        !validBags(s.manual,inputs,tick) || !validBags(s.buffers,inputs,tick) || !validBags(s.actions,layout.systems,tick) {
        return Err("Invalid saved causal references");
    }
    if !validDelays(s.delays,layout,tick) {return Err("Invalid saved delayed causal references");}
    return Ok(s);
}

// Explicit command and event publication for a tick. Signal scheduling
// supplies the output heads and the buffered references before finish.
record Tick {previous:State,tick:u32,settings:Policy,pending:List<Node>,ordinal:u32,delayed:List<Bag>,}
pub fn begin(previous:State,tick:u32,settings:Policy)->Tick {
    return Tick{previous:previous,tick:tick,settings:settings,pending:[],ordinal:0,delayed:[]};
}
fn refs(keys:List<String>)->List<String> {
    let first=names.dictionary(keys).first;
    return core.refs(first.map(fn(i)=>keys.at_or(i,"")));
}
pub fn add(t:Tick,row:Node,parents:List<String>)->Result<Tick,String> {
    if !core.earlier_refs(f64_from_u32(t.tick),f64_from_u32(t.ordinal),parents) {
        return Err("Invalid or forward causal reference");
    }
    let next=Node{..row,id:ref(t.tick,t.ordinal),tick:t.tick,parents:refs(parents)};
    return Ok(Tick{..t,pending:retain(t.pending.concat([next]),t.settings.limit),ordinal:t.ordinal+1});
}
fn bag(rows:List<Bag>,key:String)->List<String> {
    return foldl(rows,[],fn(b)=>fn(keys)=>if b.key==key {b.refs} else {keys});
}
fn store(rows:List<Bag>,key:String,value:String,append:Bool)->List<Bag> {
    let keys=if append {refs(bag(rows,key).concat([value]))} else {[value]};
    let entry=Bag{key:key,refs:keys};
    if !contains(rows.map(fn(b)=>b.key),key) {return rows.concat([entry]);}
    return rows.map(fn(b)=>if b.key==key {entry} else {b});
}
pub fn manual(t:Tick,key:String,value:String,append:Bool)->Tick {
    return Tick{..t,previous:State{..t.previous,manual:store(t.previous.manual,key,value,append)}};
}
pub fn action(t:Tick,system:String,value:String)->Tick {
    return Tick{..t,previous:State{..t.previous,actions:store(t.previous.actions,system,value,true)}};
}
fn shift(t:Tick,d:Delay,links:List<Link>)->Delay {
    var keys:List<String>=[];
    for l in links {
        if l.to==d.key {
            let value=find(t.previous.outputs,l.from);
            keys=if l.buffered {bag(t.delayed,d.key)} else {if value=="" {[]} else {[value]}};
        }
    }
    return Delay{..d,slots:d.slots.drop(1).concat([keys])};
}
pub fn finish(t:Tick,layout:Layout)->State {
    let old=t.previous;
    let kept=retain(old.nodes.concat(t.pending),t.settings.limit);
    let count=core.retention(t.settings.limit,length(old.nodes),t.ordinal,old.dropped);
    let pulses=layout.inputs.filter(fn(p)=>p.events).map(fn(p)=>name(p));
    return State{..old,nodes:kept,dropped:count.dropped,manual:old.manual.filter(fn(b)=>!contains(pulses,b.key)),
        delays:old.delays.map(fn(d)=>shift(t,d,layout.incoming))};
}

// Keep each retained node at its original index. The interning table
// appends missing references so even a dropped root can appear in gaps.
record Branch {fromTick:u32,branch:String,}
record Context {world:String,lineage:List<Branch>,aliases:List<Head>,}
record Edge {effect:String,cause:String,}
record Gap {id:String,reason:String,}
record Graph {status:String,nodes:List<Node>,edges:List<Edge>,gaps:List<Gap>,dropped:f64,}
record Indexed {labels:List<String>,graph:List<core.CauseNode>,roots:List<u32>,}
fn indexed(nodes:List<Node>,roots:List<String>)->Indexed {
    let ids=nodes.map(fn(n)=>n.id);
    var all:Buffer<String>=buffer(ids);
    for n in nodes {for p in n.parents {all=all.push(p);}}
    let keys=all.freeze().concat(roots);
    let index=names.dictionary(keys);
    let labels=index.first.map(fn(i)=>keys.at_or(i,""));
    var graph:Buffer<core.CauseNode>=Buffer.empty();
    var i:u32=0;
    var start:u32=length(nodes);
    for label in labels {
        let row=nodes.at_or(i,blank());
        let parents=row.parents.map_indexed(fn(j)=>fn(p)=>index.ids.at_or(start+j,1)-1);
        graph=graph.push(core.CauseNode{present:i<length(nodes),omitted:label=="omitted",parents:parents});
        start=start+length(row.parents);
        i=i+1;
    }
    return Indexed{labels:labels,graph:graph.freeze(),roots:index.ids.drop(start).map(fn(k)=>k-1)};
}
fn branch(context:Context,tick:u32)->String {
    return foldl(context.lineage,"main",fn(q)=>fn(last)=>if q.fromTick<=tick {q.branch} else {last});
}
fn identify(context:Context,n:Node)->Node {
    if context.world=="" || !core.identifier(n.event) {return n;}
    let tail=string_concat(branch(context,n.tick),string_concat("/",n.event));
    let beat=string_concat("ink:beat:",string_concat(context.world,string_concat("/",tail)));
    return Node{..n,beatId:beat};
}
fn distinctGaps(rows:List<core.Gap>,labels:List<String>)->List<Gap> {
    var seen:Map<u32,Bool>=Map.empty();
    var out:Buffer<Gap>=Buffer.empty();
    for g in rows {
        if !seen.get_or(g.key,false) {
            out=out.push(Gap{id:labels.at_or(g.key,""),reason:g.reason});
            seen=seen.set(g.key,true);
        }
    }
    return out.freeze();
}
pub fn walk(s:State,roots:List<String>,depth:u32,limit:u32,context:Context)->Graph {
    let map=indexed(s.nodes,roots);
    let result=core.walk(map.graph,map.roots,f64_from_u32(depth),f64_from_u32(limit));
    let nodes=result.nodes.map(fn(i)=>identify(context,s.nodes.at_or(i,blank())));
    let edges=result.edges.map(fn(e)=>Edge{effect:map.labels.at_or(e.effect,""),cause:map.labels.at_or(e.cause,"")});
    return Graph{status:choose(length(result.gaps)>0,"partial","complete"),nodes:nodes,edges:edges,
        gaps:distinctGaps(result.gaps,map.labels),dropped:s.dropped};
}
record Query {by:String,value:String,system:String,entity:String,direction:String,atTick:u32,maxDepth:u32,limit:u32,}
record Trace {root:String,graph:Graph,}
pub fn query(by:String,value:String,tick:u32)->Query {
    return Query{by:by,value:value,system:"",entity:"",direction:"",atTick:tick,maxDepth:32,limit:256};
}
fn matchField(data:json.Json,key:String,value:String)->Bool {
    let item:Option<json.Json>=json.get(data,key).fold(fn(found)=>found,fn(issue)=>None);
    return item.fold(fn(x)=>json.as_text(x).fold(fn(s)=>s==value,fn(e)=>false),fn(unit)=>false);
}
fn matches(n:Node,q:Query,context:Context)->Bool {
    if n.tick>q.atTick || (q.system!="" && n.system!=q.system) {return false;}
    if q.entity!="" && !matchField(n.data,"entity",q.entity) && !matchField(n.data,"place",q.entity) &&
        !matchField(n.data,"body",q.entity) {return false;}
    if q.by=="id" {return n.id==q.value;}
    if q.by=="event" {return n.event!="" && n.event==q.value;}
    if q.by=="beatId" {return identify(context,n).beatId==q.value;}
    if q.by=="port" {return n.port==q.value && n.category==q.direction;}
    return n.kind==q.value;
}
fn nativeBeat(s:String)->Bool {
    let n=string_byte_len(s);
    if n<14 || string_slice(s,0,9).fold(fn(v)=>v,fn(unit)=>"")!="ink:beat:" {return false;}
    var parts:u32=0;
    var start:u32=9;
    var valid:Bool=true;
    for i in 0..301 {
        if i>=9 && i<=n && (i==n || string_byte_at(s,i).fold(fn(v)=>v,fn(unit)=>0)==47) {
            valid=valid && string_slice(s,start,i).fold(fn(v)=>core.identifier(v),fn(unit)=>false);
            parts=parts+1;
            start=i+1;
        }
    }
    return valid && parts==3 && start==n+1;
}
fn resolve(s:State,q:Query,context:Context)->Query {
    if q.by!="port" {return q;}
    let mapped=find(context.aliases,q.value);
    let port=choose(mapped=="",q.value,mapped);
    let direction=choose(find(s.outputs,port)=="","input","output");
    return Query{..q,value:port,direction:choose(q.direction=="",direction,q.direction)};
}
pub fn trace(s:State,context:Context,tick:u32,q:Query)->Result<Trace,String> {
    if !contains(["id","event","beatId","port","kind"],q.by) || q.atTick>tick || q.maxDepth>256 ||
        q.limit<1 || q.limit>2000 || (q.direction!="" && (q.by!="port" || !contains(["input","output"],q.direction))) {
        return Err("Causal trace needs one of id, event, beatId, port or kind and a bounded tick or traversal limit");
    }
    if q.by=="beatId" && !nativeBeat(q.value) {return Err("Causal trace needs a native beat ID");}
    let filter=resolve(s,q,context);
    let i=core.trace_root(s.nodes.map(fn(n)=>matches(n,filter,context)));
    if i>=length(s.nodes) {return Err(choose(s.dropped>0f64,"No matching retained cause","No matching cause"));}
    let id=s.nodes.at_or(i,blank()).id;
    return Ok(Trace{root:id,graph:walk(s,[id],q.maxDepth,q.limit,context)});
}
