module StudioPortfieldRealizer;
import "geometry_profile.ink" as g;
record Box {min:List<f64>,max:List<f64>,}
record Entry {key:u32,revision:u32,box:Box,deps:List<u32>,final:Bool,}
record Dirt {ids:List<u32>,regions:List<Box>,all:Bool,}
record Action {index:u32,previous:u32,build:Bool,}
record Plan {steps:List<Action>,removed:List<u32>,replaced:List<u32>,oldBounds:List<u32>,newBounds:List<u32>,}
pub fn invalidate(d:Dirt,ids:List<u32>,regions:List<Box>)->Dirt {
    var result:Buffer<u32>=Buffer.empty();
    var seen:Map<u32,u32>=Map.empty();
    for id in d.ids.concat(ids) {
        if seen.get_or(id,0)==0 {result=result.push(id);seen=seen.set(id,1);}
    }
    let keys=result.freeze();
    if d.all || length(keys)+length(d.regions)+length(regions)>4096 {return Dirt{ids:[],regions:[],all:true};}
    return Dirt{ids:keys,regions:d.regions.concat(regions),all:false};
}
fn overlap(a:Box,b:Box)->Bool {
    return length(a.min)>0 && foldl(g.indices(length(a.min)),true,fn(i)=>fn(ok)=>ok && a.min.at_or(i,0f64)<=b.max.at_or(i,0f64) && a.max.at_or(i,0f64)>=b.min.at_or(i,0f64));
}
fn same(a:Box,b:Box)->Bool {
    return length(a.min)==length(b.min) && foldl(g.indices(length(a.min)),true,fn(i)=>fn(ok)=>ok && a.min.at_or(i,0f64)==b.min.at_or(i,0f64) && a.max.at_or(i,0f64)==b.max.at_or(i,0f64));
}
fn affected(a:Entry,b:Entry,d:Dirt,ids:List<u32>)->Bool {
    if d.all || a.revision!=b.revision || (b.final && !a.final) || !same(a.box,b.box) {return true;}
    if length(a.deps)!=length(b.deps) || ids.at_or(b.key,0)==1 {return true;}
    let changed=foldl(g.indices(length(b.deps)),false,fn(i)=>fn(ok)=>ok || a.deps.at_or(i,0)!=b.deps.at_or(i,0) || ids.at_or(b.deps.at_or(i,0),0)==1);
    return changed || foldl(d.regions,false,fn(region)=>fn(hit)=>hit || overlap(b.box,region));
}
fn table(entries:List<Entry>,size:u32)->List<u32> {
    var out:Buffer<u32>=buffer_fill(size,length(entries));
    for i in g.indices(length(entries)) {
        let e=entries.at_or(i,empty());
        out=out.set(e.key,i);
    }
    return out.freeze();
}
fn empty()->Entry {return Entry{key:0,revision:0,box:Box{min:[],max:[]},deps:[],final:false};}
fn action(i:u32,b:Entry,a:List<Entry>,index:List<u32>,d:Dirt,ids:List<u32>)->Action {
    let j=index.at_or(b.key,length(a));
    return Action{index:i,previous:j,build:j==length(a) || affected(a.at_or(j,empty()),b,d,ids)};
}
pub fn plan(a:List<Entry>,b:List<Entry>,d:Dirt,size:u32)->Plan {
    let before=table(a,size);
    let after=table(b,size);
    var ids:Buffer<u32>=buffer_fill(size,0);
    for id in d.ids {ids=ids.set(id,1);}
    let keys=ids.freeze();
    let steps=b.map_indexed(fn(i)=>fn(e)=>action(i,e,a,before,d,keys));
    let removed=g.indices(length(a)).filter(fn(i)=>after.at_or(a.at_or(i,empty()).key,length(b))==length(b));
    let builds=steps.filter(fn(step)=>step.build);
    let replaced=builds.map(fn(step)=>step.index);
    let old=builds.map(fn(step)=>step.previous).concat(removed).filter(fn(j)=>length(a.at_or(j,empty()).box.min)>0);
    let fresh=replaced.filter(fn(i)=>length(b.at_or(i,empty()).box.min)>0);
    return Plan{steps:steps,removed:removed,replaced:replaced,oldBounds:old,newBounds:fresh};
}
