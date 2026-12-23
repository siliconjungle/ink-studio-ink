module StudioMaterialBonds;
import "js_math.ink" as m;

record Pair {a:u32,b:u32,}
record Link {a:u32,b:u32,strength:f64,damage:f64,}
record Load {cell:u32,energy:f64,}
record Spec {strength:f64,impact:f64,thermal:f64,minCoolingRate:f64,}
record Change {damage:f64,failed:Bool,impactDamage:f64,coolingDamage:f64,cause:String,}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
pub fn intact(damage:f64,strength:f64)->Bool {return damage<strength;}
pub fn strengthOK(x:f64)->Bool {return x>=0.000001f64&&x<=1000000000f64;}
fn response(x:f64)->Bool {return x>=0f64&&x<=1000000f64;}
pub fn settings(s:Spec)->Bool {
    return strengthOK(s.strength)&&response(s.impact)&&response(s.thermal)&&response(s.minCoolingRate);
}
pub fn sample(x:f64)->Bool {return x>=-273.150001f64&&x<=10000.000001f64;}
pub fn validBond(strength:f64,damage:f64)->Bool {return strengthOK(strength)&&damage>=0f64&&damage<=strength;}
fn bit(side:u32)->u32 {return wrapping_shl(1,side&31);}
pub fn mark(bits:u32,side:u32)->u32 {return bits|bit(side);}
pub fn validFaces(bits:u32,neighbors:List<Bool>)->Bool {
    if bits<1||bits>63 {return false;}
    var ok:Bool=true;
    for i in indices(length(neighbors)) {
        if !neighbors.at_or(i,false)&&(bits&bit(i))!=0 {ok=false;}
    }
    return ok;
}
pub fn validCrack(a:u32,b:u32,ab:u32,ba:u32,damage:f64,strength:f64)->Bool {
    let failed=!intact(damage,strength);
    return ((a&bit(ab))!=0)==failed&&((b&bit(ba))!=0)==failed;
}
fn member(keys:List<u32>,key:u32)->Bool {
    var found:Bool=false;
    for value in keys {if key==value {found=true;}}
    return found;
}
record Seam {a:u32,b:u32,valid:Bool,}
pub fn seam(selected:List<u32>,neighbors:List<u32>,previous:List<Pair>,a:u32,b:u32)->Seam {
    let lo=if a<b {a} else {b};
    let hi=if a<b {b} else {a};
    var valid:Bool=member(selected,a)&&member(selected,b)&&member(neighbors,b);
    for pair in previous {if pair.a==lo&&pair.b==hi {valid=false;}}
    return Seam{a:lo,b:hi,valid:valid};
}
pub fn edges(keys:List<u32>,neighbors:List<List<u32>>)->List<Pair> {
    var result:Buffer<Pair>=buffer_fill(0,Pair{a:0,b:0});
    for i in indices(length(keys)) {
        let a=keys.at_or(i,0);
        for b in neighbors.at_or(i,[]).sort() {
            if b>a&&member(keys,b) {result=result.push(Pair{a:a,b:b});}
        }
    }
    return result.freeze();
}
pub fn create(keys:List<u32>,neighbors:List<List<u32>>,base:f64,overrides:List<Link>)->List<Link> {
    var result:Buffer<Link>=buffer_fill(0,Link{a:0,b:0,strength:0f64,damage:0f64});
    for edge in edges(keys,neighbors) {
        var strength:f64=base;
        for seam in overrides {
            if (seam.a==edge.a&&seam.b==edge.b)||(seam.a==edge.b&&seam.b==edge.a) {strength=seam.strength;}
        }
        result=result.push(Link{a:edge.a,b:edge.b,strength:strength,damage:0f64});
    }
    return result.freeze();
}
pub fn subset(group:List<u32>,pairs:List<Pair>)->List<u32> {
    var selected:Buffer<u32>=buffer_fill(0,0);
    var i:u32=0;
    for p in pairs {
        if member(group,p.a)&&member(group,p.b) {selected=selected.push(i);}
        i=i+1;
    }
    return selected.freeze();
}

// Dense graph indices are independent of the original lattice coordinates.
// Distance n denotes a node unreachable through intact bonds.
fn distances(n:u32,first:u32,links:List<Link>)->List<u32> {
    if first>=n {return buffer_fill(n,n).freeze();}
    var dist:Buffer<u32>=buffer_fill(n,n).set(first,0);
    var queue:Buffer<u32>=buffer_fill(n,n).set(0,first);
    var end:u32=1;
    for i in indices(n) {
        if i<end {
            let key=queue.at_or(i,n);
            let step=dist.at_or(key,n)+1;
            for link in links {
                if intact(link.damage,link.strength) {
                    let other=if link.a==key {link.b} else {if link.b==key {link.a} else {n}};
                    if other<n&&dist.at_or(other,n)==n {
                        dist=dist.set(other,step);
                        queue=queue.set(end,other);
                        end=end+1;
                    }
                }
            }
        }
    }
    return dist.freeze();
}
pub fn components(keys:List<u32>,count:u32,links:List<Link>)->List<List<u32>> {
    let n=length(keys);
    var seen:Buffer<Bool>=buffer_fill(n,false);
    var groups:Buffer<List<u32>>=buffer_fill(0,[]);
    for i in indices(count) {
        if !seen.at_or(i,false) {
            let d=distances(n,i,links);
            var group:Buffer<u32>=buffer_fill(0,0);
            for j in indices(n) {
                if d.at_or(j,n)<n {
                    seen=seen.set(j,true);
                    group=group.push(keys.at_or(j,0));
                }
            }
            groups=groups.push(group.freeze().sort());
        }
    }
    return groups.freeze();
}
fn weight(link:Link,d:List<u32>,n:u32)->f64 {
    let a=d.at_or(link.a,n);
    let b=d.at_or(link.b,n);
    let hops=if a<b {a} else {b};
    if hops==n||!intact(link.damage,link.strength) {return 0f64;}
    return m.pow(0.28f64,f64_from_u32(hops));
}
fn distribute(n:u32,links:List<Link>,loads:List<Load>,impact:f64)->List<f64> {
    var stress:Buffer<f64>=buffer_fill(length(links),0f64);
    if impact!=0f64 {
        for load in loads {
            let d=distances(n,load.cell,links);
            let weights=links.map(fn(link)=>weight(link,d,n));
            var total:f64=0f64;
            for w in weights {total=total+w;}
            if total!=0f64 {
                for i in indices(length(links)) {
                    let next=stress.at_or(i,0f64)+load.energy*impact*(weights.at_or(i,0f64)/total);
                    stress=stress.set(i,next);
                }
            }
        }
    }
    return stress.freeze();
}
pub fn update(spec:Spec,links:List<Link>,loads:List<Load>,dt:f64,before:List<f64>,after:List<f64>)->List<Change> {
    let stress=distribute(length(before),links,loads,spec.impact);
    let zero=Change{damage:0f64,failed:false,impactDamage:0f64,coolingDamage:0f64,cause:""};
    var result:Buffer<Change>=buffer_fill(0,zero);
    var i:u32=0;
    for link in links {
        let load=stress.at_or(i,0f64);
        let open=intact(link.damage,link.strength);
        let a=before.at_or(link.a,0f64)-after.at_or(link.a,0f64)-spec.minCoolingRate*dt;
        let b=before.at_or(link.b,0f64)-after.at_or(link.b,0f64)-spec.minCoolingRate*dt;
        let cooling=spec.thermal*m.max(m.max(0f64,a),b);
        let damage=if open {m.min(link.strength,link.damage+load+cooling)} else {link.damage};
        let cause=if load==0f64 { "cooling" } else {if cooling!=0f64 {"mixed"} else {"impact"}};
        result=result.push(Change{damage:damage,failed:open&&damage==link.strength,
            impactDamage:load,coolingDamage:cooling,cause:cause});
        i=i+1;
    }
    return result.freeze();
}
