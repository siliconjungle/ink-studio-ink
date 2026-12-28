module StudioAuthorRecords;
import "js_math.ink" as math;
import "js_number.ink" as number;

// Each reference is an index into Object.keys order. A missing edge is
// represented by the node count. Each edge and each node exit costs one
// step, plus one scan per root. No recursion or graph-size cap.
record Walk {order:List<u32>,cycle:List<u32>,}
record Traversal {
    marks:Buffer<u32>,stack:Buffer<u32>,cursor:Buffer<u32>,sorted:Buffer<u32>,
    root:u32,depth:u32,cycle:Bool,
}

// Custom property documents may be inline, external, absent or invalid.
pub fn projectSource(namedFile:Bool,usable:Bool,loaded:Bool,missing:Bool)->u32 {
    if namedFile {return if usable && loaded {2} else {3};}
    return if missing {0} else {1};
}
pub fn schemaSize(n:u32)->Bool {return n<=256;}
pub fn propertyFields(kind:String,fields:List<String>)->Bool {
    var valid:Bool=true;
    for key in fields {
        valid=valid && (key=="type" || (kind=="enum" && key=="choices") ||
            (kind=="number" && (key=="min" || key=="max")));
    }
    return valid;
}
pub fn definitionChoices(names:List<u32>,strings:List<Bool>)->Bool {
    var seen:Buffer<Bool>=buffer_fill(length(names),false);
    var ok:Bool=length(names)>0 && length(names)<=128;
    var i:u32=0;
    for name in names {
        ok=ok && strings.at_or(i,false) && !seen.at_or(name,true);
        seen=seen.set(name,true);
        i=i+1;
    }
    return ok;
}
pub fn editScope(scope:String,hasPrefab:Bool,validPrefab:Bool,hasInstance:Bool,validInstance:Bool,
    definitions:Bool,revision:Bool,rev:f64)->Bool {
    if scope!="project" && scope!="instance" && scope!="prefab" {return false;}
    if hasPrefab!=(scope=="prefab") || hasInstance!=(scope=="instance") {return false;}
    if (hasPrefab && !validPrefab) || (hasInstance && !validInstance) {return false;}
    if definitions && scope!="project" {return false;}
    return !revision || (scope=="prefab" && rev>=1f64 && rev<=9007199254740991f64 && floor(rev)==rev);
}
pub fn editDecision(scope:String,stale:Bool,write:Bool,external:Bool,inline:Bool,mirror:Bool)->String {
    if stale {return "stale-prefab-revision";}
    if !write {return "inspect";}
    if scope=="project" && external {return "edit-project-properties-file";}
    if scope=="prefab" && !inline {return "publish-prefab-library-revision";}
    if mirror {return "edit-live-mirror-source";}
    return scope;
}
pub fn nextRevision(before:f64)->f64 {return before+1f64;}
record Impact {values:Bool,sources:Bool,}
pub fn affected(rows:List<Impact>)->List<u32> {
    var indices:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if !row.values || !row.sources {indices=indices.push(i);}
        i=i+1;
    }
    return indices.freeze();
}
fn enter(t:Traversal,node:u32)->Traversal {
    let mark=t.marks.at_or(node,2);
    if mark==2 {return t;}
    return Traversal{marks:t.marks.set(node,1),stack:t.stack.set(t.depth,node),
        cursor:t.cursor,sorted:t.sorted,root:t.root,depth:t.depth+1,cycle:mark==1};
}
fn advance(edges:List<List<u32>>,t:Traversal)->Traversal {
    if t.depth==0 {
        let root=t.root;
        return enter(Traversal{marks:t.marks,stack:t.stack,cursor:t.cursor,sorted:t.sorted,
            root:root+1,depth:0,cycle:false},root);
    }
    let node=t.stack.at_or(t.depth-1,0);
    let at=t.cursor.at_or(node,0);
    let row=edges.at_or(node,[]);
    if at<length(row) {
        return enter(Traversal{marks:t.marks,stack:t.stack,cursor:t.cursor.set(node,at+1),sorted:t.sorted,
            root:t.root,depth:t.depth,cycle:false},row.at_or(at,length(edges)));
    }
    return Traversal{marks:t.marks.set(node,2),stack:t.stack,cursor:t.cursor,sorted:t.sorted.push(node),
        root:t.root,depth:t.depth-1,cycle:false};
}
pub fn dependencies(edges:List<List<u32>>)->Walk {
    let count=length(edges);
    var budget:u32=count+count;
    for row in edges {budget=budget+length(row);}
    let start=Traversal{marks:buffer_fill(count,0),stack:buffer_fill(count+1,0),cursor:buffer_fill(count,0),
        sorted:Buffer.empty(),root:0,depth:0,cycle:false};
    let end=repeat_until(budget,start,fn(t)=>t.cycle,fn(step)=>fn(t)=>advance(edges,t));
    var path:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for item in end.stack.freeze() {
        if end.cycle && i<end.depth {path=path.push(item);}
        i=i+1;
    }
    return Walk{order:end.sorted.freeze(),cycle:path.freeze()};
}

pub fn safe(key:String)->Bool {
    return key!="__proto__" && key!="prototype" && key!="constructor";
}
pub fn named(key:String)->Bool {return key!="" && safe(key);}
pub fn worldName(key:String)->Bool {
    let count=string_byte_len(key);
    if count==0 || count>96 || !safe(key) {return false;}
    var valid:Bool=true;
    for i in 0..96 { if i<count {
        let c=string_byte_at(key,i).fold(fn(x)=>x,fn(unit)=>0);
        valid=valid && ((c>=65 && c<=90) || (c>=97 && c<=122) || (c>=48 && c<=57) || c==95 ||
            (i>0 && (c==46 || c==45)));
        }
    }
    return valid;
}
pub fn hash(units:List<f64>,seed:f64)->f64 {
    var h:f64=number.unsigned_right(seed,0f64);
    for c in units {h=math.imul(number.bit_xor(h,c),16777619f64);}
    return number.unsigned_right(h,0f64);
}
// Studio hashes JS UTF-16 units but URI-encodes the UTF-8 bytes of each
// component independently. Splitting a completed path would lose literal /.
fn byteAt(text:String,i:u32)->u32 {
    return string_byte_at(text,i).fold(fn(c)=>c,fn(unit)=>0);
}
fn hexDigit(n:u32)->String {
    return string_slice("0123456789ABCDEF",n,n+1).fold(fn(s)=>s,fn(unit)=>"");
}
fn escaped(text:String,i:u32)->String {
    let c=byteAt(text,i);
    if (c>=65 && c<=90) || (c>=97 && c<=122) || (c>=48 && c<=57) ||
        c==33 || (c>=39 && c<=42) || c==45 || c==46 || c==95 || c==126 {
        return string_slice(text,i,i+1).fold(fn(s)=>s,fn(unit)=>"");
    }
    return string_concat("%",string_concat(hexDigit(quot_or(c,16,0)),hexDigit(rem_or(c,16,0))));
}
fn component(text:String)->String {
    return repeat_until(string_byte_len(text),"",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,escaped(text,i)));
}
pub fn derived(owner:String,rule:String,key:String)->String {
    return string_concat("@/",string_concat(component(owner),string_concat("/",string_concat(component(rule),string_concat("/",component(key))))));
}
fn tail(text:String,i:u32)->u32 {return rem_or(byteAt(text,i),64,0);}
fn hashLetter(text:String,i:u32,h:f64)->f64 {
    let c=byteAt(text,i);
    if c<128 {return hash([f64_from_u32(c)],h);}
    if c<192 {return h;}
    if c<224 {return hash([f64_from_u32((c-192)*64+tail(text,i+1))],h);}
    let pair=tail(text,i+1)*64+tail(text,i+2);
    if c<240 {return hash([f64_from_u32((c-224)*4096+pair)],h);}
    let offset=(c-240)*262144+pair*64+tail(text,i+3)-65536;
    return hash([f64_from_u32(55296+quot_or(offset,1024,0)),f64_from_u32(56320+rem_or(offset,1024,0))],h);
}
pub fn hashText(text:String,seed:Option<f64>)->f64 {
    let start=hash([],seed.fold(fn(n)=>n,fn(unit)=>2166136261f64));
    return repeat_until(string_byte_len(text),start,fn(h)=>false,fn(i)=>fn(h)=>hashLetter(text,i,h));
}

// Merge plans refer to the host's own entries. The same slots are used
// for JSON overlays, null-removing property patches and scope resolution.
record Slot {prior:Bool,incoming:Bool,erase:Bool,nested:Bool,}
record Write {index:u32,action:u32,}
pub fn overlay(slots:List<Slot>)->List<Write> {
    var out:Buffer<Write>=Buffer.empty();
    var i:u32=0;
    for slot in slots {
        if !slot.erase {
            let action:u32=if !slot.incoming {0} else {if slot.prior && slot.nested {2} else {1}};
            out=out.push(Write{index:i,action:action});
        }
        i=i+1;
    }
    return out.freeze();
}
record Layer {project:Bool,prefab:Bool,instance:Bool,}
record Choice {index:u32,scope:u32,}
pub fn resolve(rows:List<Layer>)->List<Choice> {
    var out:Buffer<Choice>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if row.project || row.prefab || row.instance {
            out=out.push(Choice{index:i,scope:if row.instance {2} else {if row.prefab {1} else {0}}});
        }
        i=i+1;
    }
    return out.freeze();
}
// Sort interned property names by UTF-16 code units, as Array.sort does.
// Return slots into the caller's tables, preserving identity and the input
// order of distinct values with identical string representations.
fn earlier(a:List<u32>,b:List<u32>)->Bool {
    let n=if length(a)<length(b) {length(a)} else {length(b)};
    let start:u32=0;
    let i=repeat_until(n,start,fn(k)=>a.at_or(k,0)!=b.at_or(k,0),fn(j)=>fn(k)=>k+1);
    if i==n {return length(a)<length(b);}
    return a.at_or(i,0)<b.at_or(i,0);
}
record Runs {width:u32,order:List<u32>,}
fn mergePass(keys:List<List<u32>>,runs:Runs)->Runs {
    let n=length(keys);
    let width=runs.width;
    var start:u32=0;
    var left:u32=0;
    var right:u32=width;
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for unused in keys {
        if i>=start+2*width {
            start=i;
            left=start;
            right=start+width;
        }
        let a=runs.order.at_or(left,n);
        let b=runs.order.at_or(right,n);
        if left>=start+width || (right<start+2*width && right<n && earlier(keys.at_or(b,[]),keys.at_or(a,[]))) {
            out=out.push(b);
            right=right+1;
        } else {
            out=out.push(a);
            left=left+1;
        }
        i=i+1;
    }
    return Runs{width:2*width,order:out.freeze()};
}
pub fn orderedKeys(keys:List<List<u32>>)->List<u32> {
    var order:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for unused in keys {order=order.push(i);i=i+1;}
    let initial=Runs{width:1,order:order.freeze()};
    let result=repeat_until(32,initial,fn(state)=>state.width>=length(keys),fn(step)=>fn(state)=>mergePass(keys,state));
    return result.order;
}
// The adapter exposes property slots and JS identity. For object pairs,
// the child slots have matching names unless a field is missing on the right.
record Pair {identical:Bool,present:Bool,left:u32,right:u32,leftSize:u32,rightSize:u32,}
pub fn sameValue(rows:List<Pair>)->Bool {
    var ok:Bool=true;
    for row in rows {
        ok=ok && row.present && (row.identical ||
            (row.left!=0 && row.left==row.right && row.leftSize==row.rightSize));
    }
    return ok;
}
record Value {same:Bool,scope:String,}
pub fn combine(columns:List<List<Value>>)->List<u32> {
    var choices:Buffer<u32>=Buffer.empty();
    for column in columns {
        var conflict:Bool=false;
        var local:Bool=false;
        for row in column {
            conflict=conflict || !row.same;
            local=local || row.scope=="prefab" || row.scope=="instance";
        }
        choices=choices.push(if conflict {2} else {if local {1} else {0}});
    }
    return choices.freeze();
}
pub fn stored(keys:List<String>,count:u32)->List<String> {
    var out:Buffer<String>=Buffer.empty();
    for key in keys {if key!="properties" {out=out.push(key);}}
    if count>0 {out=out.push("properties");}
    return out.freeze();
}
pub fn definition(key:String,kind:String,validFields:Bool,count:u32,distinct:u32,strings:Bool,lo:f64,hi:f64)->u32 {
    if !worldName(key) || !validFields || !(kind=="boolean" || kind=="string" || kind=="number" || kind=="enum") {return 1;}
    if kind=="enum" && (!strings || count==0 || count>128 || count!=distinct) {return 2;}
    if kind=="number" && !(lo<=hi) {return 3;}
    return 0;
}
pub fn accepts(kind:String,actual:String,value:f64,lo:f64,hi:f64,member:Bool)->Bool {
    if kind=="enum" {return member;}
    if kind=="number" {return actual=="number" && is_finite(value) && value>=lo && value<=hi;}
    return actual==kind;
}
pub fn identity(id:String,seed:f64,next:f64)->Bool {
    return named(id) && is_finite(seed) && floor(seed)==seed && next>=1f64 && next<=9007199254740991f64 && floor(next)==next;
}
record Entity {
    key:String, same:Bool,kind:String,seed:f64,maps:Bool,
    parent:Bool,style:Bool,host:Bool,surface:Bool,uv:Bool,owner:Bool,stable:Bool,
}
pub fn entity(e:Entity)->u32 {
    if !named(e.key) || !e.same || !named(e.kind) || !is_finite(e.seed) || floor(e.seed)!=e.seed {return 1;}
    if !e.maps {return 2;}
    if !e.parent {return 3;}
    if !e.style {return 4;}
    if !e.host {return 5;}
    if !e.surface {return 6;}
    if !e.uv {return 7;}
    if !e.owner {return 8;}
    return if e.stable {0} else {9};
}

// Document views keep their JS identities. 0 requests a detached clone,
// 1 validates an editor snapshot in place and 2 reuses a validated view.
pub fn viewState(local:Bool,external:Bool,validated:Bool)->u32 {
    if !local && !external {return 0;}
    return if validated {2} else {1};
}
pub fn validPatch(metadata:Bool,upserts:Bool,entities:Bool,removed:Bool,ids:List<String>)->Bool {
    var ok:Bool=metadata && upserts && !entities && removed;
    for id in ids {ok=ok && named(id);}
    return ok;
}
// Preserve key order for replacements. Removals win over simultaneous upserts.
record Edit {incoming:Bool,removed:Bool,}
pub fn patchWrites(rows:List<Edit>)->List<Write> {
    var writes:Buffer<Write>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if !row.removed {writes=writes.push(Write{index:i,action:if row.incoming {1} else {0}});}
        i=i+1;
    }
    return writes.freeze();
}
pub fn changedKeys(same:List<Bool>)->List<u32> {
    var changes:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for equal in same {
        if !equal {changes=changes.push(i);}
        i=i+1;
    }
    return changes.freeze();
}
pub fn generation(key:String,seen:Bool,suppressed:Bool,existing:Bool,derivedChild:Bool)->u32 {
    if !named(key) || seen {return 0;}
    if suppressed || (existing && !derivedChild) {return 1;}
    return if existing {3} else {2};
}
record Generated {owner:Bool,rule:Bool,wanted:Bool,}
pub fn obsolete(rows:List<Generated>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if row.owner && row.rule && !row.wanted {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
// Like Studio, discover dependents in successive insertion-order sweeps.
// A forward edge may resolve in the current sweep, a back edge in the next.
record Cascade {seen:Buffer<Bool>,order:Buffer<u32>,dirty:Bool,}
record Links {parent:u32,anchor:u32,owner:u32,}
fn sweep(rows:List<Links>,state:Cascade)->Cascade {
    var seen:Buffer<Bool>=state.seen;
    var order:Buffer<u32>=state.order;
    var dirty:Bool=false;
    var i:u32=0;
    for row in rows {
        if !seen.at_or(i,false) && (seen.at_or(row.parent,false) || seen.at_or(row.anchor,false) || seen.at_or(row.owner,false)) {
            seen=seen.set(i,true);
            order=order.push(i);
            dirty=true;
        }
        i=i+1;
    }
    return Cascade{seen:seen,order:order,dirty:dirty};
}
pub fn cascade(rows:List<Links>,roots:List<u32>)->List<u32> {
    var seen:Buffer<Bool>=buffer_fill(length(rows),false);
    var order:Buffer<u32>=Buffer.empty();
    for root in roots {
        if !seen.at_or(root,true) {
            seen=seen.set(root,true);
            order=order.push(root);
        }
    }
    let start=Cascade{seen:seen,order:order,dirty:length(roots)>0};
    let end=repeat_until(length(rows),start,fn(state)=>!state.dirty,fn(step)=>fn(state)=>sweep(rows,state));
    return end.order.freeze();
}
pub fn restrictedField(id:Bool,kind:Bool,seed:Bool,derivedField:Bool)->String {
    if id {return "id";}
    if kind {return "type";}
    if seed {return "seed";}
    return if derivedField {"derived"} else {""};
}
pub fn validCounter(n:f64)->Bool {
    return is_finite(n) && n>=0f64 && n<=9007199254740991f64 && floor(n)==n;
}
pub fn session(format:String,version:f64,limit:f64,stored:f64,revision:f64,undo:f64,redo:f64)->Bool {
    return format=="ink-studio/authoring-session" && version==1f64 && limit==stored &&
        validCounter(revision) && undo>=0f64 && redo>=0f64 && undo+redo<=limit;
}
pub fn schedule(active:Bool,pending:Bool,resolving:Bool,callable:Bool)->Bool {
    return active && !pending && !resolving && callable;
}
pub fn editMode(active:Bool,resolving:Bool)->u32 {
    if !active {return 0;}
    return if resolving {1} else {2};
}
record Commit {changed:Bool,save:Bool,discard:Bool,revision:f64,}
pub fn commit(unchanged:Bool,limit:f64,count:f64,revision:f64)->Commit {
    let save=!unchanged && limit>0f64;
    return Commit{changed:!unchanged,save:save,discard:save && count>=limit,
        revision:if unchanged {revision} else {revision+1f64}};
}
pub fn travel(active:Bool,available:Bool)->u32 {
    if active {return 0;}
    return if available {2} else {1};
}
pub fn nextSerial(previous:f64)->f64 {return previous+1f64;}
pub fn backupStart(count:f64,backups:f64)->f64 {return math.max(0f64,count-backups-1f64);}
pub fn serialValid(previous:f64,current:f64,id:Bool)->Bool {
    return validCounter(current) && current>previous && id;
}
