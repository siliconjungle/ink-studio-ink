module StudioAuthorRevisions;

pub fn name(value:String,codes:List<u32>)->Bool {
    var valid:Bool=length(codes)>0 && length(codes)<=128 && value!="__proto__" && value!="constructor" && value!="prototype";
    var first:Bool=true;
    for c in codes {
        valid=valid && ((c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) ||
            c==95 || c==46 || c==45 || (!first && (c==47 || c==58)));
        first=false;
    }
    return valid;
}
pub fn revision(value:f64)->Bool {
    return value>0f64 && value<=9007199254740991f64 && floor(value)==value;
}
pub fn distinct(ids:List<u32>)->Bool {
    var used:Buffer<Bool>=buffer_fill(length(ids),false);
    var ok:Bool=true;
    for id in ids {
        ok=ok && !used.at_or(id,true);
        if id<length(ids) {used=used.set(id,true);}
    }
    return ok;
}
pub fn validCount(n:u32)->Bool {return n<=32;}
pub fn resolution(kind:String,target:String,ids:List<String>)->u32 {
    var found:Bool=false;
    for id in ids {found=found || target==id;}
    if !found {return 0;}
    if kind=="material" {return 1;}
    return 2;
}
record Changes {retained:List<u32>,removed:List<u32>,added:List<u32>,}
pub fn elements(old:List<u32>,incoming:List<u32>)->Changes {
    let size=length(old)+length(incoming);
    var before:Buffer<Bool>=buffer_fill(size,false);
    var after:Buffer<Bool>=buffer_fill(size,false);
    for id in old {before=before.set(id,true);}
    for id in incoming {after=after.set(id,true);}
    var retained:Buffer<u32>=Buffer.empty();
    var removed:Buffer<u32>=Buffer.empty();
    var added:Buffer<u32>=Buffer.empty();
    for id in old {
        if after.at_or(id,false) {retained=retained.push(id);}
        else {removed=removed.push(id);}
    }
    for id in incoming {
        if !before.at_or(id,false) {added=added.push(id);}
    }
    return Changes{retained:retained.freeze(),removed:removed.freeze(),added:added.freeze()};
}
record State {status:String,blocked:Bool,changed:Bool,}
pub fn binding(wasBound:Bool,bound:Bool,required:Bool,before:List<f64>,after:List<f64>)->State {
    let status=if bound {if wasBound {"retained"} else {"restored"}} else {if wasBound {"lost"} else {"missing"}};
    var i:u32=0;
    var changed:Bool=false;
    for x in before {
        let diff=x-after.at_or(i,x);
        changed=changed || diff>1e-8f64 || diff< -1e-8f64;
        i=i+1;
    }
    return State{status:status,blocked:required && !bound,changed:changed};
}
pub fn required(needed:Bool,bound:Bool)->Bool {return needed && !bound;}
pub fn collides(duplicate:Bool,occupied:Bool,objectMatches:Bool,partMatches:Bool)->Bool {
    return duplicate || occupied || !objectMatches || !partMatches;
}
pub fn affine(a:f64,b:f64,c:f64,d:f64)->Bool {
    return a==0f64 && b==0f64 && c==0f64 && d==1f64;
}
pub fn axes(m:List<f64>)->List<f64> {
    return [m.at_or(0,0f64),m.at_or(4,0f64),m.at_or(8,0f64),
        m.at_or(1,0f64),m.at_or(5,0f64),m.at_or(9,0f64),
        m.at_or(2,0f64),m.at_or(6,0f64),m.at_or(10,0f64)];
}
// glTF traversal is ordered. Only previously sampled parents have an owner.
// Keep the first invalid node for diagnostics even when multiple IDs clash.
record Node {id:u32,parent:u32,part:u32,tagged:Bool,mesh:Bool,marker:Bool,}
record Mark {owner:u32,index:u32,}
record Locations {invalid:u32,located:List<u32>,markers:List<Mark>,}
pub fn locate(rows:List<Node>,count:u32)->Locations {
    let n=length(rows);
    var owners:Buffer<u32>=buffer_fill(n,count);
    var located:Buffer<u32>=buffer_fill(count,n);
    var markers:Buffer<Mark>=Buffer.empty();
    var invalid:u32=n;
    var i:u32=0;
    for node in rows {
        var owner:u32=owners.at_or(node.parent,count);
        if node.tagged {
            owner=node.part;
            if owner>=count || !node.mesh || located.at_or(owner,n)<n {
                if invalid==n {invalid=i;}
            } else {located=located.set(owner,i);}
        }
        owners=owners.set(node.id,owner);
        if owner<count && node.marker {
            markers=markers.push(Mark{owner:owner,index:i});
        }
        i=i+1;
    }
    return Locations{invalid:invalid,located:located.freeze(),markers:markers.freeze()};
}
pub fn slot(known:Bool,seen:Bool,same:Bool)->Bool {return known && (!seen || same);}
pub fn marker(known:Bool,seen:Bool)->Bool {return known && !seen;}
pub fn joints(valid:List<Bool>,skinned:Bool,ids:List<u32>)->Bool {
    var ok:Bool=!skinned || (length(ids)>0 && distinct(ids));
    for found in valid {ok=ok && found;}
    return ok;
}
