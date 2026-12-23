module StudioAuthorPackages;
import "portauthor_policies.ink" as p;
import "portauthor_catalog.ink" as catalog;
import "portauthor_revisions.ink" as revisions;
import "js_math.ink" as math;
import "portauthor_records.ink" as records;

// Read each template as preorder slots. Mark only the changed ancestor
// chain for copying so unrelated stack steps retain their JS identity.
record Slot {parent:u32,parameter:Bool,valid:Bool,same:Bool,}
record Substitution {invalid:u32,writes:List<u32>,}
pub fn substitute(slots:List<Slot>)->Substitution {
    let count=length(slots);
    var needed:Buffer<Bool>=buffer_fill(count,false);
    var invalid:u32=count;
    var writes:Buffer<u32>=Buffer.empty();
    var i:u32=count;
    for unused in slots {
        i=i-1;
        let row=slots.at_or(i,Slot{parent:count,parameter:false,valid:false,same:true});
        if row.parameter && !row.valid {invalid=i;}
        if needed.at_or(i,false) || (row.parameter && !row.same) {
            writes=writes.push(i);
            if i>0 {needed=needed.set(row.parent,true);}
        }
    }
    return Substitution{invalid:invalid,writes:writes.freeze()};
}
// Node zero is the requested entity. The shared traversal appends all
// roots, so stop collecting style layers at the requested root.
record Style {order:List<u32>,cycle:u32,}
pub fn orderedKeys(keys:List<List<u32>>)->List<u32> {return records.orderedKeys(keys);}
pub fn style(edges:List<List<u32>>)->Style {
    let walk=records.dependencies(edges);
    var result:Buffer<u32>=Buffer.empty();
    var done:Bool=false;
    for id in walk.order {
        if !done {result=result.push(id);}
        done=done || id==0;
    }
    let n=length(edges);
    var cycle:u32=n;
    if !done {
        for id in walk.cycle {cycle=id;}
    }
    return Style{order:result.freeze(),cycle:cycle};
}
fn includes(names:List<String>,name:String)->Bool {
    var found:Bool=false;
    for item in names {found=found || item==name;}
    return found;
}
pub fn fields(kind:String,names:List<String>)->Bool {
    let allowed=p.fields(kind);
    var ok:Bool=true;
    for name in names {ok=ok && includes(allowed,name);}
    return ok;
}
pub fn identifier(chars:List<u32>,nested:Bool)->Bool {return catalog.name(chars,nested,false);}
pub fn parameter(chars:List<u32>)->Bool {
    var ok:Bool=length(chars)>0 && length(chars)<=48;
    var start:Bool=true;
    for c in chars {
        ok=ok && ((c>=65 && c<=90) || (c>=97 && c<=122) || (!start && (c==45 || c==95 || (c>=48 && c<=57))));
        start=false;
    }
    return ok;
}
pub fn name(key:String)->Bool {return p.safe(key);}
pub fn revision(n:f64)->Bool {return p.revision(n);}
pub fn limits(f:f64,l:f64,m:f64,e:f64,i:f64)->Bool {return p.limits(f,l,m,e,i);}
pub fn distinct(ids:List<u32>)->Bool {return revisions.distinct(ids);}
pub fn withinBudget(areas:List<List<f64>>)->Bool {
    var sum:f64=0f64;
    for size in areas {sum=sum+size.at_or(0,0f64)*size.at_or(1,0f64);}
    return sum<=2097152f64;
}
pub fn bounds(lo:List<f64>,hi:List<f64>)->Bool {
    var ok:Bool=length(lo)==3 && length(hi)==3;
    var i:u32=0;
    for a in lo {
        let b=hi.at_or(i,0f64);
        ok=ok && is_finite(a) && is_finite(b) && a<=b;
        i=i+1;
    }
    return ok;
}
pub fn socket(position:List<f64>,direction:List<f64>)->Bool {
    return bounds(position,position) && bounds(direction,direction) && math.hypot_all(direction)>=1e-9f64;
}
record Variant {valid:Bool,id:u32,weight:f64,}
record Issue {code:u32,index:u32,}
pub fn variants(rows:List<Variant>)->Issue {
    var seen:Buffer<Bool>=buffer_fill(length(rows),false);
    var sum:f64=0f64;
    var index:u32=0;
    var code:u32=0;
    for row in rows {
        if code==0 {
            if !row.valid || seen.at_or(row.id,true) {code=1;}
            else {
                seen=seen.set(row.id,true);
                if !p.positiveWeight(row.weight) {code=2;}
                else {sum=sum+row.weight;index=index+1;}
            }
        }
    }
    if code==0 && sum<=0f64 {code=3;}
    return Issue{code:code,index:index};
}
pub fn weighted(weights:List<f64>,hash:f64)->u32 {
    var total:f64=0f64;
    for w in weights {total=total+w;}
    var remaining:f64=p.choice(hash,total);
    var index:u32=0;
    for w in weights {
        remaining=remaining-w;
        if !(remaining<0f64) && index+1<length(weights) {index=index+1;}
    }
    return index;
}
pub fn lookup(names:List<String>,key:String)->u32 {
    var index:u32=0;
    var found:u32=length(names);
    for name in names {
        if name==key && found==length(names) {found=index;}
        index=index+1;
    }
    return found;
}
pub fn compatible(sameKind:Bool,sameClass:Bool,required:List<String>,names:List<String>)->Bool {
    var ok:Bool=sameKind && sameClass;
    for id in required {ok=ok && includes(names,id);}
    return ok;
}
record Link {next:u32,valid:Bool,}
record Cursor {id:u32,failed:Bool,}
fn advance(rows:List<Link>,c:Cursor)->Cursor {
    let row=rows.at_or(c.id,Link{next:length(rows),valid:false});
    return Cursor{id:if row.valid {row.next} else {c.id},failed:!row.valid};
}
pub fn resolve(rows:List<Link>,start:u32)->Issue {
    let n=length(rows);
    let answer=repeat_until(n,Cursor{id:start,failed:false},fn(c)=>c.failed || c.id>=n,fn(i)=>fn(c)=>advance(rows,c));
    return Issue{code:if answer.failed {1} else {if answer.id<n {2} else {0}},index:answer.id};
}
pub fn revisionAction(found:Bool,prior:f64,next:f64)->String {return p.revisionAction(found,prior,next);}
pub fn increment(x:f64)->f64 {return p.increment(x);}

// Dense pack IDs preserve catalog order, while discovery uses the caller's
// selection order. A missing image in an unreachable pack is not an error.
record Closure {queue:Buffer<u32>,seen:Buffer<Bool>,cursor:u32,size:u32,}
fn enqueue(q:Closure,id:u32)->Closure {
    if q.seen.at_or(id,true) {return q;}
    return Closure{queue:q.queue.set(q.size,id),seen:q.seen.set(id,true),cursor:q.cursor,size:q.size+1};
}
fn expand(q:Closure,edges:List<List<u32>>)->Closure {
    let row=edges.at_or(q.queue.at_or(q.cursor,length(edges)),[]);
    var state:Closure=q;
    for id in row {state=enqueue(state,id);}
    return Closure{queue:state.queue,seen:state.seen,cursor:state.cursor+1,size:state.size};
}
record Bundle {read:List<u32>,packs:List<u32>,}
pub fn bundle(selected:List<u32>,edges:List<List<u32>>)->Bundle {
    let n=length(edges);
    var initial:Closure=Closure{queue:buffer_fill(n,n),seen:buffer_fill(n,false),cursor:0,size:0};
    for id in selected {initial=enqueue(initial,id);}
    let visited=repeat_until(n,initial,fn(q)=>q.cursor>=q.size,fn(i)=>fn(q)=>expand(q,edges));
    var output:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for unused in edges {
        if visited.seen.at_or(i,false) {output=output.push(i);}
        i=i+1;
    }
    return Bundle{read:visited.queue.freeze().take(visited.size),packs:output.freeze()};
}

// Replacement keys stay in first insertion order. The final enabled
// writer supplies the replacement value for each key.
pub fn writers(keys:List<u32>,count:u32)->List<u32> {
    var rows:Buffer<u32>=buffer_fill(count,0);
    var i:u32=0;
    for key in keys {rows=rows.set(key,i);i=i+1;}
    return rows.freeze();
}
pub fn override(disabled:Bool,replace:Bool,object:Bool,other:Bool,params:Bool,inputs:Bool,nested:Bool)->u32 {
    if disabled {return 0;}
    if replace {return 1;}
    if !object {return 2;}
    if other {return 1;}
    return 3+(if params {1} else {0})+(if inputs {2} else {0})+(if nested && inputs {4} else {0});
}
pub fn fraction(value:f64)->Bool {return p.fraction(value);}
pub fn amount(strength:f64,amount:f64)->f64 {return p.amount(strength,amount);}
pub fn swatch(chars:List<u32>,rgb:List<f64>)->Bool {
    var ok:Bool=length(rgb)==3;
    for x in rgb {ok=ok && p.fraction(x);}
    return ok || catalog.color(chars);
}
pub fn packed(rgb:List<f64>)->f64 {return p.packed(rgb);}
pub fn integerColor(x:f64)->Bool {return p.integerColor(x);}
pub fn fallback(colors:List<u32>)->u32 {
    var taken:Buffer<Bool>=buffer_fill(length(colors)+1,false);
    for c in colors {if c<=length(colors) {taken=taken.set(c,true);}}
    var index:u32=0;
    for unused in colors {if taken.at_or(index,false) {index=index+1;}}
    return index;
}
pub fn indices(ids:List<f64>,count:f64)->Bool {
    var ok:Bool=true;
    for id in ids {ok=ok && p.bounded(id,count);}
    return ok;
}
pub fn included(pixels:List<f64>)->List<u32> {
    var indices:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for count in pixels {
        if count>0f64 {indices=indices.push(i);}
        i=i+1;
    }
    return indices.freeze();
}
pub fn blend(order:Bool,weight:Bool,driver:Bool)->Bool {return p.blend(order,weight,driver);}
pub fn stages(active:Bool,explicit:Bool,blend:Bool,paletteStage:Bool,fallback:Bool,paletteOnly:Bool,
    stack:Bool,palette:Bool)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    if active && (explicit || blend || paletteStage || fallback) {
        if !paletteOnly && stack {result=result.push("stack");}
        if palette {result=result.push("palette");}
    }
    return result.freeze();
}
