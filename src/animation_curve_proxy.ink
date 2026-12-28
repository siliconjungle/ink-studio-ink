module Studio.AnimationCurveProxy;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_curve.ink" as curve;
import "animation_curve_binding.ink" as binding;
import "animation_spine_pose.ink" as packed;
import "animation_skin_pose.ink" as live;
import "deform_splats.ink" as d;
import "splats_strands.ink" as strand;
import "splats_curve.ink" as tags;
import "js_number.ink" as js;

// p02-curve-splats aggregate and shadow ranges. Shading, support and
// opacity are prepared at rest. Only carriers and pitch change on pose.
record Settings {
    samples:u32,pitch:Option<f64>,width:Option<f64>,opacity:Option<f64>,color:Option<r.Point>,
    coverage:Bool,shadow:Bool,transmittance:Option<f64>,maxError:f64,
}
record Part {points:List<r.Point>,radius:f64,}
record Guide {points:List<r.Point>,radius:f64,pitch:f64,}
record Member {index:u32,radius:f64,}
record Source {index:u32,binding:binding.Binding,shades:List<r.Point>,}
record Proxy {first:u32,settings:Settings,members:List<Member>,pitch:f64,color:r.Point,opacity:f64,}
record Plan {proxy:Proxy,guide:Guide,}
record Frame {surface:binding.Surface,proxies:List<Proxy>,}
pub fn defaults(shadow:Bool)->Settings {
    return Settings{samples:if shadow {12} else {24},pitch:None,width:None,opacity:None,color:None,
        coverage:shadow,shadow:shadow,transmittance:None,maxError:1.5f64};
}
fn valid(s:Settings)->Bool {
    return s.samples>=4 && s.samples<=64 && (!s.coverage || s.pitch==None) &&
        s.pitch.fold(fn(v)=>v>=1e-6f64 && v<=1e5f64,fn(unit)=>true) &&
        s.width.fold(fn(v)=>v>=2e-6f64 && v<=200f64,fn(unit)=>true) &&
        s.opacity.fold(fn(v)=>v>=0f64 && v<=1f64,fn(unit)=>true) &&
        s.transmittance.fold(fn(v)=>v>=0f64 && v<=1f64,fn(unit)=>true) &&
        (!s.shadow || (s.maxError>=0.01f64 && s.maxError<=32f64 && s.coverage));
}
fn track(a:Part,n:u32)->List<r.Point> {
    var knots:Buffer<r.Point>=Buffer.empty();
    var prior:r.Point=r.zero();
    for p in a.points {
        if knots.len()==0 || m.dist(p,prior)>1e-7f64 {knots=knots.push(p);}
        prior=p;
    }
    if knots.len()<2 {return [];}
    return curve.resample(knots.freeze(),n);
}
fn nearest(points:List<r.Point>,index:u32,p:r.Point)->f64 {
    var best:f64=1e10f64;
    var i:u32=0;
    for q in points {
        if i!=index {best=r.min(best,m.dist(p,q));}
        i=i+1;
    }
    return best;
}
record Station {center:r.Point,radius:f64,pitch:f64,}
fn station(points:List<r.Point>,parts:List<Part>,measure:Bool)->Station {
    let sum=foldl(points,r.zero(),fn(p)=>fn(total)=>r.add(total,p));
    let center=r.scale(sum,1f64/f64_from_u32(length(points)));
    var radius:f64=0f64;
    var pitch:f64=0f64;
    var i:u32=0;
    for p in points {
        let v=parts.at_or(i,Part{points:[],radius:0f64});
        radius=r.max(radius,m.dist(center,p)+v.radius);
        if measure {pitch=r.max(pitch,nearest(points,i,p));}
        i=i+1;
    }
    return Station{center:center,radius:radius,pitch:pitch};
}
fn stations(tracks:List<List<r.Point>>,parts:List<Part>,s:Settings)->List<Station> {
    let step=quot_or(s.samples+4,5,1);
    let pitch=s.pitch==None && !s.coverage;
    return packed.indices(s.samples+1).map(fn(i)=>station(tracks.map(fn(row)=>row.at_or(i,r.zero())),
        parts,pitch && (i==s.samples || rem_or(i,step,0)==0)));
}
pub fn guide(parts:List<Part>,s:Settings)->Option<Guide> {
    if !valid(s) || length(parts)>256 || length(parts)<(if s.shadow {1} else {2}) {return None;}
    let tracks=parts.map(fn(a)=>track(a,s.samples));
    if !foldl(tracks,true,fn(row)=>fn(ok)=>ok && length(row)==s.samples+1) {return None;}
    let rows=stations(tracks,parts,s);
    var points:Buffer<r.Point>=Buffer.empty();
    var previous:r.Point=r.zero();
    var validPath:Bool=true;
    var radius:f64=0f64;
    var pitch:f64=1e-6f64;
    for a in rows {
        validPath=validPath && (points.len()==0 || m.dist(a.center,previous)>=1e-7f64);
        points=points.push(a.center);
        previous=a.center;
        radius=r.max(radius,a.radius);
        pitch=r.max(pitch,a.pitch);
    }
    let width=s.width.fold(fn(v)=>v*0.5f64,fn(unit)=>radius);
    if !validPath || width<1e-6f64 || width>100f64 {return None;}
    return Some(Guide{points:points.freeze(),radius:width,pitch:s.pitch.fold(fn(v)=>v,fn(unit)=>pitch)});
}
record Paint {area:f64,opacity:f64,weight:f64,pigment:r.Point,}
fn paint(a:Source,s:Settings,old:Paint)->Paint {
    let knots=a.binding.rest.points;
    var result:Paint=old;
    var i:u32=0;
    for row in a.binding.rows {
        let p=knots.at_or(row.segment,r.zero());
        let delta=r.sub(knots.at_or(row.segment+1,r.zero()),p);
        let size=m.dist(m.mad(p,delta,row.first),m.mad(p,delta,row.last))*row.radius;
        let alpha=if s.shadow && row.opacity>0f64 {s.transmittance.fold(fn(t)=>1f64-t,fn(unit)=>row.opacity)} else {row.opacity};
        let color=a.shades.at_or(i,r.zero());
        result=Paint{area:result.area+size,opacity:result.opacity+alpha*size,weight:result.weight+row.opacity*size,
            pigment:m.mad(result.pigment,r.scale(color,row.opacity),size)};
        i=i+1;
    }
    return result;
}
fn pigment(p:Paint)->r.Point {
    let v=m.divide(p.pigment,if p.weight==0f64 {1f64} else {p.weight});
    return r.point(js.round(v.x),js.round(v.y),js.round(v.z));
}
fn radius(a:Source)->f64 {
    return foldl(a.binding.rows,0f64,fn(row)=>fn(v)=>r.max(v,row.radius));
}
pub fn prepare(first:u32,input:List<Source>,s:Settings)->Result<Plan,String> {
    let parts=input.filter(fn(a)=>length(a.binding.rows)>0);
    if !foldl(parts,true,fn(a)=>fn(ok)=>ok && length(a.shades)==length(a.binding.rows) &&
        a.binding.first+length(a.binding.rows)<=first) {return Err("Invalid proxy source range or colors");}
    let tracks=parts.map(fn(a)=>Part{points:a.binding.rest.points,radius:radius(a)});
    let path=guide(tracks,s);
    if path==None {return Err("Cannot form continuous aggregate");}
    let g=path.fold(fn(v)=>v,fn(unit)=>Guide{points:[],radius:0f64,pitch:0f64});
    let empty=Paint{area:0f64,opacity:0f64,weight:0f64,pigment:r.zero()};
    let p=foldl(parts,empty,fn(a)=>fn(total)=>paint(a,s,total));
    let area=curve.arcLength(g.points)*g.radius;
    let opacity=if s.coverage {r.min(1f64,p.opacity/area)} else {p.opacity/p.area};
    let members=parts.map(fn(a)=>Member{index:a.index,radius:radius(a)});
    let proxy=Proxy{first:first,settings:s,members:members,pitch:g.pitch,
        color:s.color.fold(fn(v)=>v,fn(unit)=>pigment(p)),opacity:s.opacity.fold(fn(v)=>v,fn(unit)=>opacity)};
    return Ok(Plan{proxy:proxy,guide:g});
}

record Output {data:Buffer<f32>,stations:Buffer<f32>,rows:Buffer<u32>,}
fn write(out:Output,i:u32,g:Guide,j:u32)->Output {
    let q=i*16;
    let rows=out.rows.set(wrapping_shr(i,9),1);
    if length(g.points)==0 {return Output{data:out.data.set(q+13,0.0),stations:out.stations,rows:rows};}
    let a=g.points.at_or(j,r.zero());
    let delta=r.sub(g.points.at_or(j+1,a),a);
    let len=m.len(delta);
    let axis=m.divide(delta,len);
    let cov=strand.roundTensor(axis,len*0.5f64,g.radius*g.radius);
    let center=d.put(out.data,q,m.mad(a,delta,0.5f64));
    let data=d.put(d.put(center,q+4,binding.triple(cov,0)),q+8,binding.triple(cov,3));
    let stations=if out.stations.len()>0 {d.put(out.stations,i*7+4,axis)} else {out.stations};
    return Output{data:data.set(q+12,f32_from_f64(g.radius)).set(q+13,f32_from_f64(len*0.5f64)),stations:stations,rows:rows};
}
fn path(p:Proxy,poses:List<List<r.Point>>)->Guide {
    let parts=p.members.map(fn(a)=>Part{points:poses.at_or(a.index,[]),radius:a.radius});
    return guide(parts,p.settings).fold(fn(v)=>v,fn(unit)=>Guide{points:[],radius:0f64,pitch:p.pitch});
}
fn reserved(data:List<f32>,index:u32)->Bool {
    // A collapsed proxy is still reserved, even when isRow rejects a
    // zero half-length. Check the persistent tag and motion kind instead.
    let q=index*16;
    let marker=f64_from_f32(data.at_or(q+15,0.0));
    let flags=f64_from_f32(data.at_or(q+11,0.0));
    return strand.section(marker,tags.curveGroup(marker))==0f64 && (js.uint32(flags)&15)==0;
}
fn accepts(p:Proxy,v:binding.Surface,n:u32)->Bool {
    let count=wrapping_shr(length(v.state.world.data),4);
    if !valid(p.settings) || p.first>count || p.settings.samples>count-p.first {return false;}
    return foldl(packed.indices(p.settings.samples),true,fn(i)=>fn(ok)=>ok && reserved(v.state.world.data,p.first+i)) &&
        binding.sized(length(v.stations),p.first+p.settings.samples,7) &&
        foldl(p.members,true,fn(a)=>fn(ok)=>ok && a.index<n);
}
fn upload(out:Output,p:Proxy,g:Guide)->Output {
    var values:Output=out;
    for i in packed.indices(p.settings.samples) {values=write(values,p.first+i,g,i);}
    return values;
}
// A collapsed guide clears half-length only, preserving all authored
// payloads for the next valid pose. Shadow opacity stays baked at rest.
pub fn pose(v:binding.Surface,proxies:List<Proxy>,poses:List<List<r.Point>>)->Result<Frame,String> {
    if length(proxies)==0 {return Ok(Frame{surface:v,proxies:[]});}
    if !foldl(proxies,true,fn(p)=>fn(ok)=>ok && accepts(p,v,length(poses))) {return Err("Missing curve proxy range");}
    var out:Output=Output{data:buffer(v.state.world.data),stations:buffer(v.stations),rows:buffer(v.state.rows)};
    var next:Buffer<Proxy>=Buffer.empty();
    for p in proxies {
        let g=path(p,poses);
        out=upload(out,p,g);
        next=next.push(Proxy{..p,pitch:g.pitch});
    }
    let world=d.World{..v.state.world,data:out.data.freeze()};
    let state=live.Live{..v.state,world:world,rows:out.rows.freeze()};
    return Ok(Frame{surface:binding.Surface{..v,state:state,stations:out.stations.freeze()},proxies:next.freeze()});
}
