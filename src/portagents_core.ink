module StudioWorldAgents;
import "js_number.ink" as num;
import "rig.ink" as r;
import "geometry_math.ink" as v;
import "js_math.ink" as m;

pub fn bounded(n:f64,lo:f64,hi:f64)->Bool {return is_finite(n)&&n>=lo&&n<=hi;}
pub fn facing(a:r.Point)->Bool {
    let d=v.len(a);
    return d>1e-7f64&&is_finite(d);
}
pub fn soundBand(b:String)->Bool {return b=="low"||b=="mid"||b=="high";}
pub fn halfAngle(fov:f64)->f64 {return m.cos(fov*3.141592653589793f64/360f64);}
pub fn fieldNeeded(hearing:Bool,rays:f64)->Bool {return hearing||rays>0f64;}
pub fn fieldRole(hearing:Bool,role:String)->Bool {
    return if hearing {role=="acoustic-hearing"} else {role=="occlusion-ray"};
}
pub fn forward(matrix:r.Matrix)->r.Point {return v.app(matrix,r.point(1f64,0f64,0f64));}
pub fn eye(p:r.Point,h:f64)->r.Point {return r.point(p.x,p.y+h,p.z);}
pub fn heading(a:r.Point)->r.Point {return v.norm(a,r.point(1f64,0f64,0f64));}
pub fn delta(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn span(a:r.Point)->f64 {
    // Math.hypot gives infinities precedence over NaN.
    if !is_finite(a.x)&&!is_nan(a.x) {return m.abs(a.x);}
    if !is_finite(a.y)&&!is_nan(a.y) {return m.abs(a.y);}
    if !is_finite(a.z)&&!is_nan(a.z) {return m.abs(a.z);}
    if is_nan(a.x)||is_nan(a.y)||is_nan(a.z) {return a.x+a.y+a.z;}
    return v.len(a);
}
pub fn direction(a:r.Point,d:f64)->r.Point {return r.scale(a,1f64/d);}
pub fn distance(a:r.Point,b:r.Point)->f64 {return span(r.sub(a,b));}
pub fn near(d:f64,limit:f64)->Bool {return d<=limit;}
pub fn outside(d:f64,limit:f64)->Bool {return d>limit;}
pub fn coincident(d:f64)->Bool {return d<=1e-7f64;}
pub fn offAxis(a:r.Point,b:r.Point,angle:f64)->Bool {return r.dot(a,b)<angle-1e-7f64;}
pub fn reach(d:f64)->f64 {return m.max(0f64,d-1e-7f64);}
pub fn blocks(hit:f64,d:f64,closest:f64)->Bool {return hit<d-1e-7f64&&hit<closest;}
pub fn visibility(blocked:Bool,missing:Bool)->String {
    if blocked {return "occluded";}
    return if missing {"unavailable"} else {"visible"};
}
pub fn level(source:f64,d:f64)->f64 {return source-20f64*m.log10(m.max(1f64,d));}
pub fn audible(db:f64,threshold:f64)->Bool {return db>=threshold;}

// Cycle through responder/offer pairs with the responder changing fastest.
pub fn pairs(n:f64,k:f64)->f64 {return n*k;}
pub fn reviewed(n:f64,budget:f64)->f64 {return m.min(n,budget);}
pub fn cycle(start:f64,offset:f64,n:f64)->f64 {
    if n==0f64 {return 0f64;}
    return num.remainder(start+offset,n);
}
pub fn offerIndex(i:f64,n:f64)->f64 {return floor(i/n);}
pub fn score(priority:f64,pw:f64,reward:f64,rw:f64,d:f64,cost:f64)->f64 {
    return priority*pw+reward*rw-d*cost;
}
pub fn reject(condition:Bool,missing:Bool,value:f64,minimum:f64)->String {
    if !condition {return "agent-condition";}
    if missing {return "missing-wallet";}
    return if value<minimum {"insufficient-incentive"} else {""};
}
pub fn difference(a:f64,b:f64)->f64 {return a-b;}
pub fn order(a:f64,b:f64)->f64 {
    if a<b {return -1f64;}
    return if a>b {1f64} else {0f64};
}

// Hydraulic graph. Accumulate requests before limiting either endpoint.
pub fn head(elevation:f64,precharge:f64,stock:f64,area:f64)->f64 {
    return elevation+precharge+stock/area;
}
pub fn drop(a:f64,boost:f64,b:f64)->f64 {return a+boost-b;}
pub fn product(a:f64,b:f64)->f64 {return a*b;}
pub fn accumulate(a:f64,b:f64)->f64 {return a+b;}
pub fn ratio(a:f64,b:f64)->f64 {return a/b;}
fn clamp(a:f64,lo:f64,hi:f64)->f64 {return m.min(hi,m.max(lo,a));}
pub fn steps(dt:f64)->f64 {return clamp(0f64-floor(0f64-dt/0.05f64),1f64,256f64);}
pub fn relax(h:f64,k:f64,area:f64)->f64 {return h*k/area;}
fn sign(x:f64)->f64 {
    if x<0f64 {return -1f64;}
    return if x>0f64 {1f64} else {x};
}
pub fn loaded(force:f64,load:f64,weight:f64,area:f64)->f64 {
    return sign(force)*m.max(0f64,m.abs(force)-load/(weight*area));
}
pub fn request(k:f64,h:f64,force:f64,a:f64,b:f64,oneWay:Bool,limit:f64)->f64 {
    return clamp(k*h*force/(1f64+a+b),if oneWay {0f64} else {-limit*h},limit*h);
}
pub fn strokeLimit(amount:f64,p:f64,area:f64,stroke:f64)->f64 {
    return clamp(amount,-p*area,(stroke-p)*area);
}
pub fn vent(limit:f64,h:f64,k:f64,inside:f64,outsideHead:f64,a:f64)->f64 {
    return m.min(limit*h,k*h*m.max(0f64,inside-outsideHead)/(1f64+a));
}
pub fn magnitude(x:f64)->f64 {return m.abs(x);}
pub fn transfer(q:f64,stock:f64,outgoing:f64,capacity:f64,target:f64,incoming:f64)->f64 {
    return m.abs(q)*m.min(m.min(1f64,stock/outgoing),(capacity-target)/incoming);
}
pub fn directed(q:f64,a:f64)->f64 {return sign(q)*a;}
pub fn piston(p:f64,q:f64,area:f64,stroke:f64)->f64 {return clamp(p+q/area,0f64,stroke);}
pub fn loss(q:f64,stock:f64,outgoing:f64)->f64 {return q*m.min(1f64,stock/outgoing);}
pub fn volume(stock:f64,change:f64,capacity:f64)->f64 {return clamp(stock+change,0f64,capacity);}

pub fn equalKey(a:String,b:String)->Bool {return a==b;}
pub fn actorKey(system:String,agent:String,generation:String)->String {
    let prefix=string_concat(system,"/");
    return string_concat(string_concat(prefix,agent),string_concat("/",generation));
}
pub fn integer(n:f64,lo:f64,hi:f64)->Bool {
    return bounded(n,lo,hi)&&floor(n)==n&&m.abs(n)<=9007199254740991f64;
}
pub fn location(entity:Bool,socket:Bool)->Bool {return entity&&socket;}
pub fn actor(system:Bool,agent:Bool,generation:Bool)->Bool {return system&&agent&&generation;}
pub fn rate(n:f64)->Bool {return n>0f64&&n<=1f64;}
pub fn demographic(kind:String)->Bool {return kind=="birth"||kind=="death"||kind=="transition";}
pub fn validRule(kind:String)->Bool {
    return demographic(kind)||kind=="immigrate"||kind=="move"||kind=="emigrate";
}
pub fn demand(resource:Bool,value:f64)->Bool {return resource&&bounded(value,0f64,1e6f64);}
pub fn units(trimmed:f64,size:f64)->Bool {return trimmed>0f64&&size<=64f64;}

// Dispatch is ordered by power source, then hop count, then layout index.
pub fn supplyOrder(a:Bool,b:Bool,da:f64,db:f64,i:f64,j:f64)->f64 {
    if a!=b {return if a {1f64} else {-1f64};}
    return if da!=db {da-db} else {i-j};
}
pub fn stored(limit:f64,energy:f64,efficiency:f64,dt:f64)->f64 {
    return m.min(limit,energy*efficiency/dt);
}
pub fn chargeLimit(limit:f64,capacity:f64,energy:f64,efficiency:f64,dt:f64)->f64 {
    return m.min(limit,(capacity-energy)/(efficiency*dt));
}
pub fn watts(need:f64,available:f64)->f64 {return m.min(need,available);}
pub fn flow(previous:f64,power:f64,orientation:f64)->f64 {return previous+power*orientation;}
