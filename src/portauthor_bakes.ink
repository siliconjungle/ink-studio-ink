module StudioAuthorBakes;
import "std:json" as j;
import "portauthor_cache.ink" as k;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_selection.ink" as trim;
import "portauthor_records.ink" as r;

// Typed arrays are kept as raw words. No conversion to f64 occurs during
// comparisons, including signed zeros and distinct NaN payloads.
record Channel {name:String,kind:String,words:List<u32>,value:j.Json,}
fn empty()->Channel {return Channel{name:"",kind:"",words:[],value:j.null()};}
pub fn field(name:String,value:j.Json)->Channel {return Channel{..empty(),name:name,kind:"json",value:value};}
pub fn words(name:String,kind:String,values:List<u32>)->Channel {return Channel{..empty(),name:name,kind:kind,words:values};}
fn get(world:List<Channel>,key:String)->Channel {return world.filter(fn(v)=>v.name==key).at_or(0,empty());}
pub fn pack(world:List<Channel>)->List<Channel> {
    return k.channels().map(fn(name)=>get(world,name)).filter(fn(v)=>v.kind!="");
}
fn packedCount(world:List<Channel>)->f64 {return d.number(get(world,"count").value);}
pub fn isPacked(world:List<Channel>)->Bool {
    let data=get(world,"data");
    return k.packed(packedCount(world),length(data.words),data.kind=="Float32Array",get(world,"moving").kind=="Int32Array",get(world,"back").kind=="Int32Array");
}
fn busy(world:List<Channel>,key:String)->Bool {
    let row=get(world,key);
    return row.kind!="" && (row.kind!="json" || (row.value!=j.null() && row.value!=j.boolean(false) && row.value!=j.text("") && d.number(row.value)!=0f64));
}
fn diff(before:List<Channel>,after:List<Channel>,key:String,stride:u32)->Option<List<u32>> {
    let left=get(before,key);
    let right=get(after,key);
    if left.kind!="Float32Array" || right.kind!="Float32Array" || length(left.words)!=length(right.words) {return None;}
    return Some(k.changed(left.words,right.words,stride,0));
}
record Difference {previousWorld:List<Channel>,changedRows:List<u32>,changedFineRows:Option<List<u32>>,changedPatternRows:Option<List<u32>>,}
pub fn frameDiff(before:List<Channel>,after:List<Channel>)->Option<Difference> {
    if !k.comparable(isPacked(before),packedCount(before)==packedCount(after),busy(before,"anim") || busy(after,"anim"),
        busy(before,"paintCorrections") || busy(after,"paintCorrections")) {return None;}
    let rows=diff(before,after,"data",8192);
    return rows.fold(fn(v)=>Some(Difference{previousWorld:before,changedRows:v,changedFineRows:diff(before,after,"fine",6144),
        changedPatternRows:diff(before,after,"pix",8192)}),fn(unit)=>None);
}

fn units(text:String)->f64 {
    let start=trim.Bounds{first:0,end:0,units:0};
    let done=repeat_until(string_byte_len(text),start,fn(b)=>false,fn(i)=>fn(b)=>trim.scan(text,i,b));
    return f64_from_u32(done.units);
}
fn quote(s:String)->String {return string_concat("\"",string_concat(d.quoted(s),"\""));}
fn token(kind:String,value:String)->k.Token {return k.Token{kind:kind,value:value,key:"",first:true};}
fn scalar(v:j.Json)->k.Token {
    if v==j.null() {return token("null","");}
    if v==j.boolean(true) || v==j.boolean(false) {return token("boolean",if v==j.boolean(true) {"true"} else {"false"});}
    if a.string(v) {return token("string",quote(j.as_text(v).fold(fn(s)=>s,fn(e)=>"")));}
    let n=d.number(v);
    let minus=j.as_number(v).fold(fn(s)=>r.byteAt(s,0)==45,fn(e)=>false);
    return token("number",quote(if n==0f64 && minus {"-0"} else {d.token(n)}));
}
record Task {key:String,value:j.Json,first:Bool,kind:String,}
record Scan {pending:List<Task>,tokens:List<k.Token>,size:f64,}
fn task(value:j.Json)->Task {return Task{key:"",value:value,first:true,kind:""};}
fn visit(state:Scan)->Scan {
    let current=state.pending.at_or(0,task(j.null()));
    let tail=state.pending.drop(1);
    let value=current.value;
    let kind=current.kind;
    let object=d.object(value);
    let container=kind=="globals" || object || a.array(value);
    let tag=if kind=="globals" || a.array(value) {"array"} else {"object"};
    let base=if container {token(tag,"")} else {if kind!="" {token(kind,"")} else {scalar(value)}};
    let tokens=state.tokens.concat([k.Token{..base,key:current.key,first:current.first}]);
    let end=if current.key!="" {[Task{..task(j.null()),kind:"pair"}]} else {[]};
    if !container {
        let text=j.as_text(value).fold(fn(s)=>s,fn(e)=>"");
        let delta=if kind=="pair" || kind=="close" {0f64} else {k.leafSize(a.string(value),false,units(text))};
        return Scan{pending:end.concat(tail),tokens:tokens,size:state.size+delta};
    }
    let children=childrenOf(value,kind,object);
    let more=children.concat([Task{..task(j.null()),kind:"close"}]).concat(end).concat(tail);
    var bytes:f64=state.size+32f64;
    var i:u32=0;
    for child in children {
        let key=if object {d.fields(value).at_or(i,d.member("",j.null())).key} else {d.token(f64_from_u32(i))};
        bytes=bytes+16f64+2f64*units(key);
        i=i+1;
    }
    return Scan{pending:more,tokens:tokens,size:bytes};
}
fn childrenOf(value:j.Json,kind:String,object:Bool)->List<Task> {
    if kind=="globals" {
        return k.globals().map_indexed(fn(i)=>fn(key)=>Task{key:"",first:i==0,value:d.get(value,key),kind:if d.has(value,key) {""} else {"undefined"}});
    }
    if object {
        return d.fields(value).map_indexed(fn(i)=>fn(row)=>Task{..task(row.value),key:quote(row.key),first:i==0});
    }
    let values=a.items(value);
    return values.map_indexed(fn(i)=>fn(v)=>Task{..task(v),first:i==0,kind:if kind=="scene" && i==3 {"globals"} else {""}});
}
fn scan(root:Task)->Scan {
    let initial=Scan{pending:[root],tokens:[],size:0f64};
    return repeat_until(4294967295,initial,fn(s)=>length(s.pending)==0,fn(i)=>fn(s)=>visit(s));
}
fn encode(root:Task)->String {
    var out:String="";
    for chunk in k.signature(scan(root).tokens) {out=string_concat(out,chunk);}
    return out;
}
pub fn signature(value:j.Json)->String {return encode(task(value));}
pub fn sceneKey(spec:j.Json,style:j.Json,meshes:j.Json,globals:j.Json)->String {
    let geometry=j.object(d.fields(spec).filter(fn(v)=>k.include(v.key)));
    return encode(Task{..task(j.array([geometry,style,meshes,globals])),kind:"scene"});
}

// Values and packed channels are persistent. A cache read returns the next
// LRU state, leaving earlier editor revisions untouched.
record Value {json:j.Json,world:List<Channel>,packed:Bool,}
pub fn data(value:j.Json)->Value {return Value{json:value,world:[],packed:false};}
pub fn baked(world:List<Channel>)->Value {return Value{json:j.null(),world:pack(world),packed:true};}
fn size(value:Value)->f64 {
    if !value.packed {return scan(task(value.json)).size;}
    var bytes:f64=32f64;
    for row in value.world {
        let payload=if row.kind=="json" {scan(task(row.value)).size} else {k.leafSize(false,true,4f64*f64_from_u32(length(row.words)))};
        bytes=bytes+2f64*units(row.name)+16f64+payload;
    }
    return bytes;
}
record Entry {key:String,value:Value,bytes:f64,}
record Total {kind:String,counts:k.Counters,}
record Cache {maxBytes:f64,entries:List<Entry>,bytes:f64,byKind:List<Total>,error:String,}
record Read {cache:Cache,value:Option<Value>,}
pub fn create(limit:Option<f64>)->Cache {
    let max=limit.fold(fn(n)=>n,fn(unit)=>67108864f64);
    return Cache{maxBytes:max,entries:[],bytes:0f64,byKind:[],error:if k.limit(max) {""} else {"Invalid bake cache byte limit"}};
}
pub fn clear(cache:Cache)->Cache {return create(Some(cache.maxBytes));}
fn key(kind:String,input:String)->String {return string_concat(kind,string_concat("\n",input));}
fn event(cache:Cache,kind:String,reading:Bool,ok:Bool)->Cache {
    let zero=k.Counters{hits:0f64,misses:0f64,stored:0f64};
    let existing=cache.byKind.filter(fn(row)=>row.kind==kind);
    let prior=existing.at_or(0,Total{kind:kind,counts:zero});
    let changed=Total{kind:kind,counts:k.event(prior.counts,reading,ok)};
    let totals=if length(existing)==0 {cache.byKind.concat([changed])} else {cache.byKind.map(fn(row)=>if row.kind==kind {changed} else {row})};
    return Cache{..cache,byKind:totals};
}
fn remember(cache:Cache,id:String,value:Value)->Option<Cache> {
    let keep=cache.entries.filter(fn(v)=>v.key!=id);
    let old=cache.entries.filter(fn(v)=>v.key==id).at_or(0,Entry{key:id,value:value,bytes:0f64});
    let plan=k.admit(cache.maxBytes,cache.bytes,units(id),size(value),old.bytes,keep.map(fn(v)=>v.bytes));
    if !plan.accept {return None;}
    let next=keep.drop(plan.evict).concat([Entry{key:id,value:value,bytes:plan.size}]);
    return Some(Cache{..cache,entries:next,bytes:plan.bytes});
}
pub fn write(cache:Cache,kind:String,input:Option<String>,value:Value)->Cache {
    if cache.error!="" {return cache;}
    return input.fold(fn(s)=>remember(cache,key(kind,s),value).fold(fn(v)=>event(v,kind,false,true),fn(unit)=>cache),fn(unit)=>cache);
}
fn lookup(cache:Cache,kind:String,s:String)->Read {
    let id=key(kind,s);
    let found=cache.entries.filter(fn(v)=>v.key==id);
    if length(found)==0 {return Read{cache:event(cache,kind,true,false),value:None};}
    let reordered=cache.entries.filter(fn(v)=>v.key!=id).concat(found);
    let hit=found.at_or(0,Entry{key:"",value:data(j.null()),bytes:0f64});
    return Read{cache:event(Cache{..cache,entries:reordered},kind,true,true),value:Some(hit.value)};
}
pub fn read(cache:Cache,kind:String,input:Option<String>)->Read {
    if cache.error!="" {return Read{cache:cache,value:None};}
    return input.fold(fn(s)=>lookup(cache,kind,s),fn(unit)=>Read{cache:event(cache,kind,true,false),value:None});
}
pub fn stats(cache:Cache)->j.Json {
    let totals=cache.byKind.map(fn(row)=>d.member(row.kind,j.object([d.member("hits",j.number(d.token(row.counts.hits))),
        d.member("misses",j.number(d.token(row.counts.misses))),d.member("stored",j.number(d.token(row.counts.stored)))])));
    return j.object([d.member("entries",j.number(d.token(f64_from_u32(length(cache.entries))))),
        d.member("bytes",j.number(d.token(cache.bytes))),d.member("byKind",j.object(totals))]);
}

// Storage adapters are called only after a local miss, or before admission
// on writes. A successful external write still counts when memory is full.
record Request {kind:String,input:String,}
record Write {request:Request,value:Value,}
fn available(cache:Cache,id:String)->Bool {return length(cache.entries.filter(fn(row)=>row.key==id))>0;}
fn remoteHit(cache:Cache,id:String,kind:String,value:Value)->Read {
    let next=remember(cache,id,value).fold(fn(v)=>v,fn(unit)=>cache);
    return Read{cache:event(next,kind,true,true),value:Some(value)};
}
pub fn readThrough(cache:Cache,kind:String,input:Option<String>,load:fn(Request)->Option<Value>,validate:fn(Value)->Bool)->Read {
    if cache.error!="" || input==None {return read(cache,kind,input);}
    let raw=input.fold(fn(v)=>v,fn(unit)=>"");
    let id=key(kind,raw);
    if available(cache,id) {return lookup(cache,kind,raw);}
    let external=load(Request{kind:kind,input:raw});
    let value=external.fold(fn(v)=>v,fn(unit)=>data(j.null()));
    if external!=None && validate(value) {return remoteHit(cache,id,kind,value);}
    return Read{cache:event(cache,kind,true,false),value:None};
}
fn admitted(cache:Cache,kind:String,raw:String,value:Value,stored:Bool)->Cache {
    let retained=remember(cache,key(kind,raw),value);
    if retained==None && !stored {return cache;}
    return event(retained.fold(fn(v)=>v,fn(unit)=>cache),kind,false,true);
}
pub fn writeThrough(cache:Cache,kind:String,input:Option<String>,value:Value,store:fn(Write)->Bool)->Cache {
    if cache.error!="" || input==None {return cache;}
    let raw=input.fold(fn(v)=>v,fn(unit)=>"");
    let stored=store(Write{request:Request{kind:kind,input:raw},value:value});
    return admitted(cache,kind,raw,value,stored);
}
