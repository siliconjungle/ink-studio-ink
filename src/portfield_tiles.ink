module StudioPortfieldTiles;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Bits {a:u64,b:u64,c:u64,d:u64,}
fn empty()->Bits {return Bits{a:0,b:0,c:0,d:0};}
fn bit(i:u32)->Bits {
    let one:u64=1;
    let mask=wrapping_shl(one,rem_or(i,64,0));
    if i<64 {return Bits{..empty(),a:mask};}
    if i<128 {return Bits{..empty(),b:mask};}
    return if i<192 {Bits{..empty(),c:mask}} else {Bits{..empty(),d:mask}};
}
fn union(x:Bits,y:Bits)->Bits {return Bits{a:x.a|y.a,b:x.b|y.b,c:x.c|y.c,d:x.d|y.d};}
fn intersect(x:Bits,y:Bits)->Bits {return Bits{a:x.a&y.a,b:x.b&y.b,c:x.c&y.c,d:x.d&y.d};}
fn exclude(x:Bits,y:Bits)->Bits {return Bits{a:x.a^y.a,b:x.b^y.b,c:x.c^y.c,d:x.d^y.d};}
fn equal(x:Bits,y:Bits)->Bool {return x.a==y.a && x.b==y.b && x.c==y.c && x.d==y.d;}
fn none(x:Bits)->Bool {return (x.a|x.b|x.c|x.d)==0;}
fn contains(x:Bits,i:u32)->Bool {return !none(intersect(x,bit(i)));}
fn many(x:Bits)->Bool {
    let y=x.a|x.b|x.c|x.d;
    if y==0 {return false;}
    return (y&(y-1))!=0 || (x.a&x.b|x.c&x.d|(x.a|x.b)&(x.c|x.d))!=0;
}
fn members(x:Bits,count:u32)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for i in g.indices(count) {if contains(x,i) {out=out.push(i);}}
    return out.freeze();
}
fn domain(ids:List<u32>)->Bits {return foldl(ids,empty(),fn(i)=>fn(q)=>union(q,bit(i)));}
fn key(x:Bits)->u64 {return ((x.a*16777619^x.b)*16777619^x.c)*16777619^x.d;}
fn decimal(seed:u32,i:u32)->u32 {
    var value:u32=seed;
    var started:Bool=false;
    let divs:List<u32>=[1000000000,100000000,10000000,1000000,100000,10000,1000,100,10,1];
    for divisor in divs {
        if started || i>=divisor || divisor==1 {
            let digit=rem_or(quot_or(i,divisor,0),10,0);
            value=(value^(48+digit))*16777619;
            started=true;
        }
    }
    return value;
}
fn coord(seed:u32,x:f64)->u32 {
    let a=if x<0f64 {(seed^45)*16777619} else {seed};
    return decimal(a,n.uint32(m.abs(x)));
}
fn random(seed:u32,x:f64,z:f64)->f64 {
    let h=coord((coord((seed^58)*16777619,x)^58)*16777619,z);
    let a=(h^wrapping_shr(h,16))*2146121005;
    let b=(a^wrapping_shr(a,15))*2221713035;
    return f64_from_u32(b^wrapping_shr(b,16))/4294967296f64;
}
record Tile {weight:f64,sockets:List<u32>,}
record Library {tiles:List<Tile>,compatibility:List<List<Bits>>,}
fn neighbors(tiles:List<Tile>,row:Tile,d:u32,custom:List<Bool>)->Bits {
    let socket=row.sockets.at_or(d,0);
    let opposite=rem_or(d+2,4,0);
    var mask:Bits=empty();
    var i:u32=0;
    for tile in tiles {
        let ok=if length(custom)>0 {custom.at_or(i,false)} else {tile.sockets.at_or(opposite,0)==socket};
        if ok {mask=union(mask,bit(i));}
        i=i+1;
    }
    return mask;
}
pub fn compile(tiles:List<Tile>,matches:List<List<List<Bool>>>)->Library {
    let compatibility=g.indices(4).map(fn(d)=>tiles.map_indexed(fn(i)=>fn(t)=>neighbors(tiles,t,d,matches.at_or(d,[]).at_or(i,[]))));
    return Library{tiles:tiles,compatibility:compatibility};
}
record Wang {width:u32,height:u32,x:f64,z:f64,labels:List<u32>,seed:u32,}
record Placement {ok:Bool,ids:List<u32>,x:f64,z:f64,sockets:List<u32>,}
fn label(q:Wang,x:f64,z:f64,axis:u32)->u32 {
    let v=random((q.seed^axis)*16777619,x,z);
    return q.labels.at_or(n.uint32(floor(v*f64_from_u32(length(q.labels)))),0);
}
fn signature(ids:List<u32>)->u64 {
    return foldl(ids,0,fn(id)=>fn(v)=>v*65537+word_widen_u32_to_u64(id));
}
fn variants(tiles:List<Tile>)->Map<u64,List<u32>> {
    var out:Map<u64,List<u32>>=Map.empty();
    var i:u32=0;
    for row in tiles {
        let k=signature(row.sockets);
        let prior=out.get_or(k,[]);
        out=out.set(k,prior.concat([i]));
        i=i+1;
    }
    return out;
}
fn weight(tiles:List<Tile>,i:u32)->f64 {return tiles.at_or(i,Tile{weight:0f64,sockets:[]}).weight;}
fn variant(tiles:List<Tile>,ids:List<u32>,rand:f64)->u32 {
    let total=foldl(ids,0f64,fn(i)=>fn(sum)=>sum+weight(tiles,i));
    var remaining:f64=total*rand;
    var choice:u32=ids.at_or(length(ids)-1,0);
    for i in ids {
        if remaining>=0f64 {
            remaining=remaining-weight(tiles,i);
            if remaining<0f64 {choice=i;}
        }
    }
    return choice;
}
record Position {x:f64,z:f64,}
pub fn location(i:u32,width:u32)->Position {
    return Position{x:f64_from_u32(rem_or(i,width,0)),z:f64_from_u32(quot_or(i,width,0))};
}
pub fn index(x:f64,z:f64,ox:f64,oz:f64,width:u32)->u32 {return n.uint32((z-oz)*f64_from_u32(width)+x-ox);}
record Region {q:Wang,tiles:List<Tile>,choices:Map<u64,List<u32>>,seed:u32,}
record Batch {region:Region,ok:Bool,ids:Buffer<u32>,x:f64,z:f64,sockets:List<u32>,}
fn place(i:u32,batch:Batch)->Batch {
    let q=batch.region.q;
    let p=location(i,q.width);
    let x=q.x+p.x;
    let z=q.z+p.z;
    let sockets=[label(q,x,z,120),label(q,x+1f64,z,122),label(q,x,z+1f64,120),label(q,x,z,122)];
    let ids=batch.region.choices.get_or(signature(sockets),[]);
    if length(ids)==0 {return Batch{..batch,ok:false,x:x,z:z,sockets:sockets};}
    let id=variant(batch.region.tiles,ids,random(batch.region.seed,x,z));
    return Batch{..batch,ids:batch.ids.push(id)};
}
pub fn wang(tiles:List<Tile>,q:Wang)->Placement {
    let chars:List<u32>=[116,105,108,101];
    let seed=foldl(chars,q.seed,fn(c)=>fn(h)=>(h^c)*16777619);
    let region=Region{q:q,tiles:tiles,choices:variants(tiles),seed:seed};
    let start=Batch{region:region,ok:true,ids:Buffer.empty(),x:0f64,z:0f64,sockets:[]};
    let end=repeat_until(q.width*q.height,start,fn(b)=>!b.ok,fn(i)=>fn(b)=>place(i,b));
    return Placement{ok:end.ok,ids:end.ids.freeze(),x:end.x,z:end.z,sockets:end.sockets};
}
