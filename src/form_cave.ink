module StudioFormCave;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_curve.ink" as curve;
import "geometry_sdf.ink" as sdf;
import "sculpt.ink" as sculpt;
import "js_math.ink" as m;
import "form_stone.ink" as s;
import "portcurve_shared.ink" as fields;

// Vertical specialization of ko-grow.ray. Keep the first sample within
// the threshold, even when the minimum step takes it just inside.
record Hit {found:Bool,p:r.Point,n:r.Point,d:f64,}
fn shift(p:r.Point,h:f64)->r.Point {return r.point(p.x,p.y+h,p.z);}
pub fn ray(field:fn(r.Point)->f64,p:r.Point,sign:f64,far:f64)->Hit {
    var t:f64=0f64;
    var found:Bool=false;
    while t<far && !found limit 300 {
        let h=field(shift(p,t*sign));
        if h<0.003f64 {found=true;} else {t=t+r.max(0.01f64,h*0.9f64);}
    }
    let q=shift(p,t*sign);
    if !found {return Hit{found:false,p:q,n:r.zero(),d:t};}
    let x=r.point(0.02f64,0f64,0f64);
    let z=r.point(0f64,0f64,0.02f64);
    let dx=field(r.add(q,x))-field(r.sub(q,x));
    let dy=field(shift(q,0.02f64))-field(shift(q,-0.02f64));
    let dz=field(r.add(q,z))-field(r.sub(q,z));
    return Hit{found:true,p:q,n:g.norm(r.point(dx,dy,dz),r.zero()),d:t};
}
record Box {lo:r.Point,hi:r.Point,}
fn point(box:Box,y:f64,state:f64)->r.Point {
    return r.point(box.lo.x+(box.hi.x-box.lo.x)*s.draw(s.next(state)),y,box.lo.z+(box.hi.z-box.lo.z)*s.draw(s.next(s.next(state))));
}
fn close(a:r.Point,b:r.Point,gap:f64)->Bool {return m.hypot(a.x-b.x,a.z-b.z)<gap;}
fn biased(state:f64,low:f64,high:f64)->f64 {
    return low+(high-low)*s.draw(s.next(state))*s.draw(s.next(s.next(state)));
}
record Drips {box:Box,y:f64,count:u32,seed:f64,gap:f64,low:f64,high:f64,radius:f64,rings:f64,join:f64,mites:Bool,grow:f64,}
pub fn cave(box:Box,y:f64)->Drips {
    return Drips{box:box,y:y,count:40,seed:11f64,gap:0.5f64,low:0.4f64,high:1.4f64,radius:0.16f64,
        rings:0.07f64,join:0.3f64,mites:true,grow:0f64};
}
record Cone {base:r.Point,down:Bool,height:f64,radius:f64,spin:f64,phase:f64,rings:f64,start:f64,rate:f64,delay:f64,}
fn cone(p:r.Point,down:Bool,h:f64,radius:f64,o:Drips,state:f64,start:f64,rate:f64,delay:f64)->Cone {
    return Cone{base:p,down:down,height:h,radius:radius,spin:s.draw(s.next(state))*6.28f64,
        phase:s.draw(s.next(s.next(state)))*6f64,rings:o.rings,start:start,rate:rate,delay:delay};
}
pub fn radius(c:Cone,t:f64)->f64 {
    let f=m.pow(1f64-t,choose(c.down,0.85f64,0.6f64));
    return c.radius*f*(1f64+c.rings*m.sin(t*26f64+c.phase))+choose(c.down,0.004f64,c.radius*0.12f64);
}
pub fn growth(c:Cone,y:f64)->f64 {return c.delay+(y-c.start)*c.rate;}
pub fn coneSamples(c:Cone,res:f64)->List<r.Point> {
    let axis=s.frame(r.scale(s.up(),choose(c.down,-1f64,1f64)),c.spin);
    let model=sdf.lathe(c.base,Some(axis),c.height,radius(c,0f64),radius(c,1f64),c.radius*1.3f64);
    let side=sdf.profileTimes(c.height,res).map(fn(t)=>radius(c,t));
    return sdf.profile(model,c.height,side,radius(c,0f64),radius(c,1f64),res);
}
record Pair {ceiling:r.Point,floor:Hit,joined:Bool,tite:r.Point,mites:List<r.Point>,cones:List<Cone>,}
fn pair(o:Drips,up:r.Point,dn:Hit,state:f64)->Pair {
    let h=biased(state,o.low,o.high);
    let seed=s.next(s.next(s.next(state)));
    let rb=h*o.radius*(0.8f64+0.4f64*s.draw(seed));
    let top=shift(up,rb*0.4f64);
    let room=choose(dn.found,top.y-dn.p.y,99f64);
    let base=shift(dn.p,-0.3f64*rb);
    let other=s.next(s.next(seed));
    if dn.found && dn.n.y>0.5f64 && room<h*1.6f64+o.join {
        let a=cone(top,true,room*0.55f64+rb*0.3f64,rb*1.1f64,o,seed,top.y,0f64-o.grow/room,0f64);
        let b=cone(base,false,room*0.45f64+rb*0.6f64,rb*1.4f64,o,other,dn.p.y,o.grow/room,0f64);
        return Pair{ceiling:up,floor:dn,joined:true,tite:up,mites:[],cones:[a,b]};
    }
    let len=r.min(h,room*0.6f64);
    let first=cone(top,true,len,rb,o,seed,top.y,0f64-o.grow/h,0f64);
    let one=Pair{ceiling:up,floor:dn,joined:false,tite:shift(up,0f64-len),mites:[],cones:[first]};
    if !o.mites || !dn.found || dn.n.y<=0.6f64 {return one;}
    let height=r.min(h*0.55f64,room*0.3f64);
    let second=cone(base,false,height+rb*0.3f64,rb*1.3f64,o,other,dn.p.y,o.grow*0.8f64/height,o.grow*0.2f64);
    return Pair{..one,mites:[shift(dn.p,height)],cones:[first,second]};
}
fn accepted(rows:List<Pair>,up:Hit,gap:f64)->Bool {
    if !up.found || up.n.y> -0.5f64 {return false;}
    return length(rows.filter(fn(q)=>close(q.tite,up.p,gap)))==0;
}
pub fn drips(field:fn(r.Point)->f64,cast:fn(r.Point,f64,f64)->Hit,o:Drips)->List<Pair> {
    var state:f64=s.dice(o.seed);
    var rows:List<Pair>=[];
    for i in fields.indices(o.count) {
        let p=point(o.box,o.y,state);
        state=s.next(s.next(state));
        if field(p)>=0.1f64 {
            let up=cast(p,1f64,20f64);
            if accepted(rows,up,o.gap) {
                let q=pair(o,up.p,cast(p,-1f64,30f64),state);
                rows=rows.concat([q]);
                state=s.next(s.next(s.next(state)));
                for part in q.cones {state=s.next(s.next(state));}
            }
        }
    }
    return rows;
}

record Flow {box:Box,thick:f64,ripple:f64,freq:f64,source:Option<r.Point>,width:f64,fan:f64,}
pub fn curtain(box:Box)->Flow {
    return Flow{box:box,thick:0.18f64,ripple:0.5f64,freq:5f64,source:None,width:0.3f64,fan:0.45f64};
}
fn smooth(a:f64,b:f64,x:f64)->f64 {return fields.fade(r.sat((x-a)/(b-a)));}
fn fan(o:Flow,p:r.Point,src:r.Point,u:f64)->f64 {
    let h=src.y-p.y;
    let blob=fields.texture(0.55f64,2,p.x,p.y*0.5f64,p.z);
    let w=o.width+h*o.fan+0.45f64*(blob-0.5f64)-m.abs(u-(src.x+src.z*0.7f64));
    return smooth(0f64,0.3f64,h)*smooth(0f64,0.3f64,w);
}
fn coverage(o:Flow,p:r.Point,u:f64)->f64 {
    let lo=r.sub(p,o.box.lo);
    let hi=r.sub(o.box.hi,p);
    let edge=r.min(r.min(lo.x,hi.x),r.min(lo.z,r.min(hi.z,hi.y)));
    let h=lo.y/(o.box.hi.y-o.box.lo.y);
    let where=o.source.fold(fn(src)=>fan(o,p,src,u),
        fn(unit)=>smooth(0.42f64-0.12f64*h,0.58f64-0.12f64*h,fields.texture(0.55f64,2,p.x,p.y*0.35f64,p.z)));
    return smooth(0f64,0.5f64,edge)*where;
}
pub fn thickness(o:Flow,p:r.Point)->f64 {
    let u=p.x+p.z*0.7f64;
    let fold=0.5f64+0.5f64*m.sin(u*o.freq+fields.texture(1.1f64,2,p.x,p.y*0.3f64,p.z)*3f64);
    let scale=0.6f64+0.8f64*fields.texture(1.1f64,2,u*2f64,1f64,3f64);
    let drape=o.box.lo.y+(o.box.hi.y-o.box.lo.y)*0.35f64*(1f64-fold)*scale;
    let foot=smooth(drape-0.05f64,drape+0.25f64,p.y);
    let ridges=0.5f64+0.5f64*m.sin(p.y*o.freq*1.7f64+u*0.8f64);
    return o.thick*coverage(o,p,u)*foot*(1f64-o.ripple+o.ripple*fold)*(0.85f64+0.15f64*ridges);
}
pub fn flowstone(o:Flow,p:r.Point,wall:f64)->f64 {
    let t=thickness(o,p);
    return choose(t<=0.002f64,r.max(0.05f64,wall),(wall-t)*0.7f64);
}
fn rowSites(box:Box,i:u32,j:u32,h:f64)->List<r.Point> {
    let n=g.unsigned(floor((box.hi.z-box.lo.z)/h))+1;
    let base=g.mad(box.lo,r.point(f64_from_u32(i),f64_from_u32(j),0f64),h);
    return fields.indices(n).map(fn(k)=>r.point(base.x,base.y,base.z+f64_from_u32(k)*h));
}
pub fn flowSamples(o:Flow,field:fn(r.Point)->f64,res:f64)->List<r.Point> {
    if res<=0f64 {return [];}
    let h=res*0.8f64;
    let span=r.sub(o.box.hi,o.box.lo);
    var out:Buffer<r.Point>=Buffer.empty();
    for i in fields.indices(g.unsigned(floor(span.x/h))+1) {
        for j in fields.indices(g.unsigned(floor(span.y/h))+1) {
            let row=rowSites(o.box,i,j,h);
            let wet=row.filter(fn(p)=>m.abs(field(p))<h && thickness(o,p)>0.01f64);
            for q in wet {out=out.push(q);}
        }
    }
    return out.freeze();
}

record Ice {box:Box,count:u32,seed:f64,low:f64,high:f64,edge:f64,gap:f64,grow:f64,delay:f64,}
pub fn frost(box:Box)->Ice {
    return Ice{box:box,count:200,seed:13f64,low:0.15f64,high:0.6f64,edge:0.4f64,gap:0.12f64,grow:0f64,delay:0f64};
}
record Icicle {root:r.Point,scale:f64,yaw:f64,variant:u32,born:f64,}
pub fn iceRadius(k:u32,t:f64)->f64 {
    let phase=f64_from_u32(k);
    return 0.11f64*m.pow(1f64-t,1.1f64)*(1f64+0.18f64*m.sin(t*(18f64+phase*5f64)+phase))+0.006f64;
}
pub fn iceSamples(q:Icicle)->List<r.Point> {
    let axis=s.frame(r.scale(s.up(),-1f64),f64_from_u32(q.variant));
    let model=sdf.lathe(r.zero(),Some(axis),1f64,iceRadius(q.variant,0f64),0.006f64,0.15f64);
    let side=sdf.profileTimes(1f64,0.06f64).map(fn(t)=>iceRadius(q.variant,t));
    let pts=sdf.profile(model,1f64,side,iceRadius(q.variant,0f64),0.006f64,0.06f64);
    let base=shift(q.root,0.02f64);
    let spin=r.rotate_y(q.yaw);
    return pts.map(fn(p)=>g.mad(base,r.apply(spin,p),q.scale));
}
pub fn underside(field:fn(r.Point)->f64,top:Hit,edge:f64)->Option<r.Point> {
    if !top.found {return None;}
    var p:r.Point=shift(top.p,-0.02f64);
    var k:u32=0;
    while field(p)<0f64 && k<400 limit 401 {p=shift(p,-0.01f64);k=k+1;}
    if k<2 || k>=400 {return None;}
    var open:Bool=false;
    for a in 0..8 {
        let q=g.mad(p,s.radial(f64_from_u32(a)*0.785f64),edge);
        if !open && field(shift(q,0.06f64))>0.04f64 && field(shift(q,0.25f64))>0.04f64 {open=true;}
    }
    return if open {Some(p)} else {None};
}
fn icicle(o:Ice,i:u32,p:r.Point,below:Hit,state:f64)->Icicle {
    let size=r.min(biased(state,o.low,o.high),choose(below.found,below.d*0.7f64,9f64));
    let spin=s.next(s.next(s.next(state)));
    let born=choose(o.grow!=0f64,o.delay+o.grow*s.draw(s.next(spin)),0f64);
    return Icicle{root:p,scale:size,yaw:s.draw(spin)*6.28f64,variant:i-3*g.unsigned(floor(f64_from_u32(i)/3f64)),born:born};
}
pub fn icicles(edge:fn(Hit,f64)->Option<r.Point>,cast:fn(r.Point,f64,f64)->Hit,o:Ice)->List<Icicle> {
    var state:f64=s.dice(o.seed);
    var rows:List<Icicle>=[];
    for i in fields.indices(o.count) {
        let above=point(o.box,o.box.hi.y,state);
        state=s.next(s.next(state));
        let root=edge(cast(above,-1f64,o.box.hi.y-o.box.lo.y),o.edge);
        if root.fold(fn(q)=>true,fn(unit)=>false) {
            let p=root.fold(fn(q)=>q,fn(unit)=>above);
            let below=cast(shift(p,-0.01f64),-1f64,3f64);
            let clear=!below.found || below.d>=o.low*1.5f64;
            if clear && length(rows.filter(fn(q)=>close(q.root,p,o.gap)))==0 {
                rows=rows.concat([icicle(o,i,p,below,state)]);
                state=s.next(s.next(s.next(state)));
                if o.grow!=0f64 {state=s.next(state);}
            }
        }
    }
    return rows;
}

record Stream {width:f64,count:u32,small:f64,large:f64,top:f64,sink:f64,seed:f64,}
pub fn gravel()->Stream {
    return Stream{width:1.2f64,count:220,small:0.05f64,large:0.22f64,top:6f64,sink:0.3f64,seed:41f64};
}
record Pebble {contact:r.Point,center:r.Point,up:r.Point,yaw:f64,radii:r.Point,size:f64,}
record Drop {origin:r.Point,heading:f64,size:f64,}
fn drop(path:List<r.Point>,o:Stream,state:f64)->Drop {
    let t=s.draw(s.next(state));
    let f=t*f64_from_u32(length(path)-1);
    let j=g.unsigned(floor(f));
    let a=path.at_or(j,r.zero());
    let b=path.at_or(j+1,r.zero());
    let v=g.norm(r.point(b.x-a.x,0f64,b.z-a.z),r.zero());
    let p=g.lerp(a,b,f-f64_from_u32(j));
    let across=s.draw(s.next(s.next(state)))*2f64-1f64;
    let side=across*o.width*0.5f64;
    let k=(1f64-across*across)*(1f64-0.5f64*t)*(0.7f64+0.3f64*s.draw(s.next(s.next(s.next(state)))));
    return Drop{origin:r.point(p.x-v.z*side,o.top,p.z+v.x*side),heading:m.atan2(v.z,v.x),size:o.small+(o.large-o.small)*k};
}
fn place(q:Drop,hit:Hit,i:u32,sink:f64,state:f64)->Pebble {
    let k=f64_from_u32(i)-4f64*floor(f64_from_u32(i)/4f64);
    let axis=g.unit(g.lerp(s.up(),hit.n,0.8f64));
    let radii=r.scale(r.point(1f64,0.45f64+0.12f64*k,0.75f64-0.06f64*k),q.size);
    return Pebble{contact:hit.p,center:shift(hit.p,q.size*0.45f64*(1f64-sink)),up:axis,
        yaw:q.heading+(s.draw(state)-0.5f64)*0.8f64,radii:radii,size:q.size};
}
pub fn pebbles(path:List<r.Point>,cast:fn(r.Point,f64,f64)->Hit,o:Stream)->List<Pebble> {
    if length(path)<2 {return [];}
    let route=curve.resample(path,60);
    var state:f64=s.dice(o.seed);
    var rows:List<Pebble>=[];
    for i in fields.indices(o.count) {
        let q=drop(route,o,state);
        state=s.next(s.next(s.next(state)));
        if length(rows.filter(fn(v)=>close(v.contact,q.origin,(v.size+q.size)*0.9f64)))==0 {
            let hit=cast(q.origin,-1f64,20f64);
            if hit.found {
                state=s.next(state);
                rows=rows.concat([place(q,hit,i,o.sink,state)]);
            }
        }
    }
    return rows;
}
// S.place turns the template about Y before leaning it towards the bed.
// Sculpt stores the inverse transform for distance probes.
pub fn pebbleModel(q:Pebble)->sculpt.Model {
    let lean=if m.hypot(q.up.x,q.up.z)>1e-5f64 {r.turn(s.up(),q.up)} else {r.identity()};
    let matrix=r.multiply(lean,r.rotate_y(q.yaw));
    return sdf.ball(q.center,Some(r.transpose(matrix)),q.radii);
}
