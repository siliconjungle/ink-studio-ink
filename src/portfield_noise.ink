module StudioPortfieldNoise;
import "physics_terrain.ink" as t;
import "geometry_profile.ink" as g;
import "js_number.ink" as n;
import "js_math.ink" as m;

fn at(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
fn hash(seed:u32,keys:List<u32>)->u32 {
    let h=foldl(keys,seed,fn(k)=>fn(v)=>t.mix(v,k));
    return t.finish(h);
}
fn random(h:u32)->f64 {return (f64_from_u32(h)+0.5f64)/4294967296f64;}
fn mod(x:f64,p:f64)->f64 {
    if p==0f64 {return x;}
    let y=n.remainder(x,p);
    return if y<0f64 {y+p} else {y};
}
fn fade(x:f64)->f64 {return x*x*x*(x*(x*6f64-15f64)+10f64);}
fn signed(x:f64)->f64 {return m.min(1f64,m.max(-1f64,x));}
fn unit(x:f64)->f64 {return m.min(1f64,m.max(0f64,x));}
record Options {family:String,periods:List<f64>,seed:u32,disorder:f64,speed:f64,time:f64,first:u32,last:u32,gain:f64,lac:f64,carrier:String,angle:f64,aspect:f64,wander:f64,metric:String,jitter:f64,mean:f64,deviation:f64,}
record Band {a:t.Lattice,b:t.Lattice,va:t.Lattice,vb:t.Lattice,lineA:f64,lineB:f64,frequency:f64,weight:f64,periods:List<f64>,}
record Plan {c:Options,bands:List<Band>,cost:u32,tiling:String,phase:f64,loopTime:f64,low:f64,high:f64,total:f64,cosine:f64,sine:f64,error:u32,}
fn stepKey(seed:u32,k:u32)->u32 {return if k==0 {seed} else {hash(seed,[10201,k])};}
fn line(seed:u32)->f64 {return f64_from_u32(seed)/4294967296f64*31f64+0.37f64;}
fn periodError(p:f64,err:u32)->u32 {
    if err!=0 {return err;}
    if floor(p)!=p {return 1;}
    return if p>1e9f64 {2} else {0};
}
fn makeBand(c:Options,i:u32,stack:Bool,size:u32,from:u32,weight:f64)->Band {
    let key=if stack {hash(c.seed,[i,565])} else {c.seed};
    let a=stepKey(key,from);
    let b=stepKey(key,rem_or(from+1,3,0));
    let freq=m.pow(c.lac,f64_from_u32(i));
    let periods=c.periods.map(fn(p)=>p*freq);

    return Band{a:t.lattice(a,size),b:t.lattice(b,size),va:t.lattice(hash(a,[17,5]),2),vb:t.lattice(hash(b,[17,5]),2),
        lineA:line(a),lineB:line(b),frequency:freq,weight:weight,periods:periods};
}
record Bands {bands:List<Band>,cost:u32,total:f64,error:u32,}
fn collect(c:Options,stack:Bool,size:u32,from:u32,perlin:Bool,base:u32,f:f64)->Bands {
    var bands:Buffer<Band>=Buffer.empty();
    var weight:f64=1f64;
    var total:f64=0f64;
    var cost:u32=0;
    var err:u32=0;
    for j in g.indices(c.last-c.first+1) {
        if weight>0f64 {
            let i=j+c.first;
            let band=makeBand(c,i,stack,size,from,weight);
            if perlin {err=foldl(band.periods,err,fn(p)=>fn(e)=>periodError(p,e));}
            bands=bands.push(band);
            total=total+weight;
            weight=weight*c.gain;
            cost=cost+base*(if f!=0f64 || c.speed!=0f64 {2} else {1});
        }
    }
    return Bands{bands:bands.freeze(),cost:cost,total:total,error:err};
}
fn discrete(c:Options)->Bool {return c.family=="gaussian" || c.family=="white" || c.family=="blue";}
fn cellular(c:Options)->Bool {return c.family=="worley" || c.family=="voronoi" || c.family=="cellular";}
fn simplePlan(c:Options,phase:f64)->Plan {
    let step:u32=if length(c.periods)==3 {512} else {64};
    let cost=if discrete(c) {1} else {step*(if phase!=0f64 || c.speed!=0f64 {2} else {1})};
    let label=if c.family=="blue" {"toroidal-ranks"} else {"discrete-lattice"};
    let tiling=if cellular(c) {"cell-lattice"} else {label};
    return Plan{c:c,bands:[],tiling:tiling,cost:cost,phase:phase,loopTime:if c.speed==0f64 {0f64} else {1f64/m.abs(c.speed)},
        low:1f64,high:0f64,total:1f64,cosine:1f64,sine:0f64,error:0};
}
pub fn plan(c:Options)->Plan {
    let dim=length(c.periods);
    let mask=c.periods.filter(fn(x)=>x>0f64);
    let wrapped=length(mask);
    let embed=dim+wrapped;
    let stack=c.family=="fractal" || c.family=="ridged";
    let perlin=c.carrier=="perlin";
    let circular=c.carrier=="simplex" && wrapped>0 && embed<=4;
    let size=if circular {embed} else {dim};
    let phaseRaw=mod(mod(c.disorder,1f64)+c.time*c.speed,1f64);
    let phase=if phaseRaw==1f64 {0f64} else {phaseRaw};
    if discrete(c) || cellular(c) {return simplePlan(c,phase);}
    let cursor=phase*3f64;
    let from=n.uint32(floor(cursor));
    let f=fade(cursor-floor(cursor));
    let norm=m.hypot(1f64-f,f);
    let theta=n.remainder(c.angle,360f64)*3.141592653589793f64/180f64;
    let count:u32=wrapping_shl(1,wrapped);
    let oriented=if c.family=="directional" && c.wander!=0f64 {8*count} else {4*count};
    let other=if c.carrier=="simplex" {(dim+1)*count} else {oriented};
    let simple=if circular {embed+1} else {other};
    let base:u32=if perlin {wrapping_shl(1,dim)} else {simple};
    let mode=if wrapped==0 {"open"} else {"smooth-periodic-blend"};
    let surface=if circular {"circular-embedding"} else {mode};
    let tiling=if perlin {"gradient-lattice"} else {surface};
    let result=collect(c,stack,size,from,perlin,base,f);
    return Plan{c:c,bands:result.bands,tiling:tiling,cost:result.cost,phase:phase,loopTime:if c.speed==0f64 {0f64} else {1f64/m.abs(c.speed)},
        low:(1f64-f)/norm,high:f/norm,total:result.total,cosine:m.cos(theta),sine:m.sin(theta),error:result.error};
}
fn circular(p:List<f64>,periods:List<f64>)->List<f64> {
    var q:Buffer<f64>=Buffer.empty();
    for i in g.indices(length(p)) {
        let period=at(periods,i);
        let x=at(p,i);
        if period==0f64 {q=q.push(x);} else {
            let tau=6.283185307179586f64;
            let angle=tau*x/period;
            q=q.push(period/tau*m.cos(angle)).push(period/tau*m.sin(angle));
        }
    }
    return q.freeze();
}
fn source(c:Plan,b:Band,p:List<f64>,second:Bool)->f64 {
    let table=if second {b.b} else {b.a};
    if c.c.carrier=="simplex" {return t.simplex(table,p).value;}
    let along=c.cosine*at(p,0)+c.sine*at(p,1);
    let across=c.cosine*at(p,1)-c.sine*at(p,0);
    if c.c.family=="anisotropic" {return t.periodic(table,[along/c.c.aspect,across],[]).value*1.65f64;}
    let extra=if second {b.vb} else {b.va};
    let shift=if c.c.wander==0f64 {0f64} else {c.c.wander*t.periodic(extra,[along/5f64,across/3f64],[]).value};
    return t.periodic(table,[across+shift,if second {b.lineB} else {b.lineA}],[]).value*2.2f64;
}
fn corner(p:List<f64>,periods:List<f64>,k:u32)->List<f64> {
    return p.map_indexed(fn(i)=>fn(x)=>if (wrapping_shr(k,i)&1)==1 {x-at(periods,i)} else {x});
}
fn blend(values:List<f64>,w:f64)->List<f64> {
    let norm=m.hypot(1f64-w,w);
    let half=wrapping_shr(length(values),1);
    return g.indices(half).map(fn(i)=>(at(values,i)*(1f64-w)+at(values,i+half)*w)/norm);
}
fn run(c:Plan,b:Band,p:List<f64>,second:Bool)->f64 {
    let table=if second {b.b} else {b.a};
    if c.c.carrier=="perlin" {return signed(t.periodic(table,p,b.periods).value*1.65f64);}
    if c.tiling=="circular-embedding" {return signed(t.simplex(table,circular(p,b.periods)).value);}
    if c.tiling=="open" {return signed(source(c,b,p,second));}
    let axes=g.indices(length(p));
    let samples=g.indices(wrapping_shl(1,length(p))).map(fn(k)=>source(c,b,corner(p,b.periods,k),second));
    var values:List<f64>=samples;
    for j in axes {
        let i=length(p)-1-j;
        let period=at(b.periods,i);
        let w=if period==0f64 {0f64} else {fade(at(p,i)/period)};
        values=blend(values,w);
    }
    return signed(at(values,0));
}
pub fn salt(chars:List<u32>)->u32 {
    let initial:u32=2166136261;
    return foldl(chars,initial,fn(ch)=>fn(h)=>(h^ch)*16777619);
}
fn horner(coeffs:List<f64>,x:f64)->f64 {
    return foldl(coeffs,0f64,fn(a)=>fn(y)=>y*x+a);
}
// The input is a 32-bit lattice random variable centered in its bin, so
// neither endpoint can occur in the inverse normal approximation.
fn quantile(p:f64)->f64 {
    if p<0.02425f64 || p>1f64-0.02425f64 {
        let tail=if p<0.02425f64 {p} else {1f64-p};
        let q:f64=sqrt(0f64-2f64*m.log(tail));
        let a=horner([0f64-0.00778489400243029f64,-0.322396458041136f64,-2.40075827716184f64,-2.54973253934373f64,4.37466414146497f64,2.93816398269878f64],q);
        let b=horner([0.00778469570904146f64,0.32246712907004f64,2.445134137143f64,3.75440866190742f64,1f64],q);
        return if p<0.02425f64 {a/b} else {0f64-a/b};
    }
    let q=p-0.5f64;
    let r=q*q;
    let a=horner([0f64-39.6968302866538f64,220.946098424521f64,-275.928510446969f64,138.357751867269f64,-30.6647980661472f64,2.50662827745924f64],r);
    let b=horner([0f64-54.4760987982241f64,161.585836858041f64,-155.698979859887f64,66.8013118877197f64,-13.2806815528857f64,1f64],r);
    return a*q/b;
}
record Hits {first:f64,second:f64,id:u32,}
record Site {a:u32,b:u32,w:f64,}
record Grid {metric:String,periods:List<f64>,keys:List<Site>,id:u32,p:List<f64>,jitter:f64,pad:f64,}
fn key(seed:u32,phase:f64)->Site {
    let cursor=phase*3f64;
    let from=n.uint32(floor(cursor));
    return Site{a:stepKey(seed,from),b:stepKey(seed,rem_or(from+1,3,0)),w:fade(cursor-floor(cursor))};
}
fn site(k:Site,q:List<u32>)->f64 {
    let a=random(hash(k.a,q));
    return if k.w==0f64 {a} else {a+k.w*(random(hash(k.b,q))-a)};
}
fn distance(metric:String,d:List<f64>)->f64 {
    let x=at(d,0);
    let y=at(d,1);
    let z=at(d,2);
    if metric=="euclidean" {return x*x+y*y+z*z;}
    return if metric=="manhattan" {x+y+z} else {m.max(x,m.max(y,z))};
}
fn actual(c:Grid,d:f64)->f64 {return if c.metric=="euclidean" {sqrt(d)} else {d};}
fn test(c:Grid,prev:Hits,cell:List<f64>)->Hits {
    let lower=cell.map_indexed(fn(i)=>fn(x)=>m.max(0f64,m.max(x+c.pad-at(c.p,i),at(c.p,i)-x-1f64+c.pad)));
    if distance(c.metric,lower)>prev.second {return prev;}
    let q=cell.map_indexed(fn(i)=>fn(x)=>n.uint32(mod(x,at(c.periods,i))));
    let delta=cell.map_indexed(fn(i)=>fn(x)=>m.abs(x+c.pad+c.jitter*site(c.keys.at_or(i,Site{a:0,b:0,w:0f64}),q)-at(c.p,i)));
    let d=distance(c.metric,delta);
    let id=hash(c.id,q);
    if d<prev.first || (d==prev.first && id<prev.id) {return Hits{first:d,second:prev.first,id:id};}
    return Hits{..prev,second:m.min(prev.second,d)};
}
fn box(x:f64,reach:f64)->List<f64> {
    let lo=floor(x-reach);
    return g.indices(n.uint32(floor(x+reach)-lo+1f64)).map(fn(i)=>lo+f64_from_u32(i));
}
fn scan(c:Grid,q:List<f64>,a:f64,side:f64,initial:Hits)->Hits {
    let p=c.p;
    var hits:Hits=initial;
    let reach=actual(c,hits.second);
    let xs=box(at(p,0),reach);
    let ys=box(at(p,1),reach);
    let zs=if length(p)==3 {box(at(p,2),reach)} else {[0f64]};
    for z in zs {
        for y in ys {
            for x in xs {
                if y!=at(q,1) || z!=at(q,2) || (x!=a && x!=side) {
                    hits=test(c,hits,if length(p)==3 {[x,y,z]} else {[x,y]});
                }
            }
        }
    }
    return hits;
}
fn cells(plan:Plan,p:List<f64>)->f64 {
    let config=plan.c;
    let keys=g.indices(3).map(fn(i)=>key(hash(config.seed,[i+1,29118]),plan.phase));
    let c=Grid{metric:config.metric,periods:config.periods,keys:keys,id:hash(config.seed,[4,29118]),p:p,jitter:config.jitter,pad:(1f64-config.jitter)/2f64};
    let q=p.map(fn(x)=>floor(x));
    let a=at(q,0);
    let side=if at(p,0)-a<0.5f64 {a-1f64} else {a+1f64};
    let start=test(c,Hits{first:1e30f64,second:1e30f64,id:0},q);
    let initial=test(c,start,q.map_indexed(fn(i)=>fn(x)=>if i==0 {side} else {x}));
    let hits=scan(c,q,a,side,initial);
    if config.family=="voronoi" {return random(hits.id);}
    return if config.family=="worley" {actual(c,hits.first)} else {actual(c,hits.second)-actual(c,hits.first)};
}
pub fn foldPoint(periods:List<f64>,coords:List<f64>)->List<f64> {
    return coords.map_indexed(fn(i)=>fn(x)=>mod(x,at(periods,i)));
}
pub fn sample(c:Plan,coords:List<f64>,normalize:Bool)->f64 {
    let p=foldPoint(c.c.periods,coords);
    if c.c.family=="gaussian" {
        let u=random(hash(c.c.seed,p.map(fn(x)=>n.uint32(floor(x)))));
        let v=c.c.mean+c.c.deviation*quantile(u);
        return if normalize {unit(0.5f64+v/6f64)} else {v};
    }
    if cellular(c.c) {
        let v=cells(c,p);
        return if normalize {unit(v)} else {v};
    }
    if c.c.family=="white" {return random(hash(c.c.seed,p.map(fn(x)=>n.uint32(floor(x)))));}
    var sum:f64=0f64;
    for b in c.bands {
        let q=p.map(fn(x)=>x*b.frequency);
        let a=run(c,b,q,false);
        let v=if c.high==0f64 {a} else {signed(c.low*a+c.high*run(c,b,q,true))};
        let ridge=1f64-m.abs(v);
        sum=sum+b.weight*(if c.c.family=="ridged" {ridge*ridge} else {v});
    }
    let result=sum/c.total;
    if !normalize {return result;}
    return if c.c.family=="ridged" {unit(result)} else {unit(0.5f64+0.5f64*result)};
}
