module StudioPortfieldGenerator;
import "portfield_generator_math.ink" as base;
import "geometry_profile.ink" as g;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn tau()->f64 {return 6.283185307179586f64;}
fn site(i:u32,cols:u32,spacing:f64,jitter:f64,seed:f64)->g.UV {
    let x=f64_from_u32(rem_or(i,cols,0))-3f64;
    let y=f64_from_u32(quot_or(i,cols,0))-3f64;
    return g.uv((x+0.5f64+(base.hash(x,y,seed)-0.5f64)*jitter)*spacing,
        (y+0.5f64+(base.hash(x,y,seed+13f64)-0.5f64)*jitter)*spacing);
}
record Sites {points:List<g.UV>,cols:u32,spacing:f64,}
pub fn sites(width:u32,height:u32,spacing:f64,jitter:f64,seed:f64)->Sites {
    let cols=n.uint32(ceil(f64_from_u32(width)/spacing))+6;
    let rows=n.uint32(ceil(f64_from_u32(height)/spacing))+6;
    return Sites{points:g.indices(cols*rows).map(fn(i)=>site(i,cols,spacing,jitter,seed)),cols:cols,spacing:spacing};
}
fn sq(p:g.UV,q:g.UV)->f64 {
    let x=p.x-q.x;
    let y=p.y-q.y;
    return x*x+y*y;
}
record Cell {edge:f64,center:f64,index:u32,}
record Nearest {d:f64,id:u32,}
fn closest(s:Sites,p:g.UV,offset:u32)->Nearest {
    var best:Nearest=Nearest{d:f64_from_bits(9218868437227405312),id:0};
    for i in g.indices(25) {
        let k=offset+(1+quot_or(i,5,0))*s.cols+1+rem_or(i,5,0);
        let d=sq(p,s.points.at_or(k,p));
        if d<best.d {best=Nearest{d:d,id:k};}
    }
    return best;
}
fn cell(s:Sites,x:f64,y:f64)->Cell {
    let offset=n.uint32(floor(y/s.spacing))*s.cols+n.uint32(floor(x/s.spacing));
    let p=g.uv(x+0.5f64,y+0.5f64);
    let first=closest(s,p,offset);
    let a=s.points.at_or(first.id,p);
    var seam:f64=f64_from_bits(9218868437227405312);
    for i in g.indices(49) {
        let k=offset+quot_or(i,7,0)*s.cols+rem_or(i,7,0);
        if k!=first.id {
            let b=s.points.at_or(k,p);
            seam=m.min(seam,(sq(p,b)-first.d)/(2f64*m.hypot(a.x-b.x,a.y-b.y)));
        }
    }
    return Cell{edge:seam,center:sqrt(first.d),index:quot_or(first.id,s.cols,0)*8192+rem_or(first.id,s.cols,0)};
}
pub fn cells(s:Sites,width:u32,height:u32)->List<Cell> {
    return g.indices(width*height).map(fn(i)=>cell(s,f64_from_u32(rem_or(i,width,0)),f64_from_u32(quot_or(i,width,0))));
}
record Globe {x:f64,y:f64,radius:f64,ca:f64,sa:f64,cb:f64,sb:f64,cc:f64,sc:f64,light:r.Point,steps:f64,ambient:f64,rim:f64,}
record Pixel {uv:List<f64>,normal:List<f64>,depth:f64,light:f64,}
pub fn globe(x:f64,y:f64,radius:f64,yaw:f64,pitch:f64,roll:f64,l:r.Point,steps:f64,ambient:f64,rim:f64)->Globe {
    let len=m.hypot_all([l.x,l.y,l.z]);
    let angle=base.wrap(yaw,tau());
    return Globe{x:x,y:y,radius:radius,ca:m.cos(angle),sa:m.sin(angle),cb:m.cos(pitch),sb:m.sin(pitch),
        cc:m.cos(roll),sc:m.sin(roll),light:r.point(l.x/len,l.y/len,l.z/len),steps:steps,ambient:ambient,rim:rim};
}
fn illuminate(s:Globe,p:r.Point)->f64 {
    let diffuse=base.unit(r.dot(s.light,p));
    let levels=s.steps-1f64;
    let band=if levels==0f64 {diffuse} else {n.round(diffuse*levels)/levels};
    return base.unit(s.ambient+(1f64-s.ambient)*band+s.rim*m.pow(1f64-p.z,3f64));
}
fn sphere(s:Globe,x:f64,y:f64)->Pixel {
    let nx=(x+0.5f64-s.x)/s.radius;
    let ny=(s.y-y-0.5f64)/s.radius;
    let q=nx*nx+ny*ny;
    if q>1f64 {return Pixel{uv:[0f64,0f64,0f64],normal:[0f64,0f64,0f64],depth:0f64,light:0f64};}
    let nz=sqrt(1f64-q);
    let u=s.cc*nx+s.sc*ny;
    let v=s.cc*ny-s.sc*nx;
    let t=s.cb*nz-s.sb*v;
    let px=s.ca*u-s.sa*t;
    let py=s.cb*v+s.sb*nz;
    let pz=s.sa*u+s.ca*t;
    let lon=base.wrap(m.atan2(px,pz)/tau()+0.5f64,1f64);
    let lat=0.5f64-m.asin(m.max(-1f64,m.min(1f64,py)))/3.141592653589793f64;
    return Pixel{uv:[lon,lat,1f64],normal:[nx,ny,nz],depth:nz,light:illuminate(s,r.point(nx,ny,nz))};
}
pub fn sphereRow(s:Globe,width:u32,y:f64)->List<Pixel> {
    return g.indices(width).map(fn(i)=>sphere(s,f64_from_u32(i),y));
}
pub fn shade(rgba:List<f64>,light:List<f64>)->List<f64> {
    return rgba.map_indexed(fn(i)=>fn(x)=>if rem_or(i,4,0)==3 {x} else {n.round(x*light.at_or(quot_or(i,4,0),0f64))});
}
record Plume {start:g.UV,c:f64,s:f64,len:f64,phase:f64,offset:f64,widths:List<f64>,turbulence:f64,bands:f64,depth:f64,taper:f64,inks:List<List<u32>>,}
record Flame {rgba:List<u32>,heat:f64,coverage:f64,}
pub fn plume(start:g.UV,end:g.UV,time:f64,period:f64,seed:f64,widths:List<f64>,turbulence:f64,bands:f64,depth:f64,taper:f64,inks:List<List<u32>>)->Plume {
    let x=end.x-start.x;
    let y=end.y-start.y;
    let len=m.hypot(x,y);
    return Plume{start:start,c:x/len,s:y/len,len:len,phase:base.wrap(time,period)/period*tau(),
        offset:base.hash(2f64,9f64,seed)*tau(),widths:widths,turbulence:turbulence,bands:bands,depth:depth,taper:taper,inks:inks};
}
fn empty()->Flame {return Flame{rgba:[0,0,0,0],heat:0f64,coverage:0f64};}
fn flameColor(p:Plume,edge:f64,station:f64,churn:f64)->Flame {
    if edge<=0f64 {return empty();}
    let d=m.max(0f64,(station-1f64+p.taper)/m.max(0.001f64,p.taper));
    let coverage=m.fround(base.unit(edge*4f64)*(1f64-d*d));
    let heat=m.fround(base.unit(edge*0.88f64+(1f64-station)*0.23f64+churn*0.060f64));
    let index=n.uint32(m.min(f64_from_u32(length(p.inks)-1),floor(heat*f64_from_u32(length(p.inks)))));
    let rgb=p.inks.at_or(index,[0,0,0]);
    return Flame{rgba:rgb.concat([n.uint32(n.round(coverage*255f64))]),heat:heat,coverage:coverage};
}
fn flame(p:Plume,x:f64,y:f64)->Flame {
    let u=x+0.5f64-p.start.x;
    let v=y+0.5f64-p.start.y;
    let station=(p.c*u+p.s*v)/p.len;
    if station<0f64 || station>=1f64 {return empty();}
    let index=station*f64_from_u32(length(p.widths)-1);
    let i=n.uint32(floor(index));
    let profile=r.mix(p.widths.at_or(i,0f64),p.widths.at_or(i+1,0f64),index-floor(index));
    let angle=station*9f64-p.phase*2f64+p.offset;
    let twist=(m.sin(angle)+0.52f64*m.sin(angle*2f64+p.phase)+0.19f64*m.cos(angle*6f64+p.phase*4f64))*profile*p.turbulence;
    let across=(-p.s*u+p.c*v-twist)/m.max(0.01f64,profile);
    let churn=m.sin(angle*3f64+across*9f64)+0.44f64*m.sin(angle*8f64-across*14f64+p.phase*2f64);
    let diamond=if p.bands==0f64 {1f64} else {1f64-p.depth*(0.5f64-0.5f64*m.cos(station*p.bands*tau()))};
    return flameColor(p,1f64-m.abs(across)/diamond+churn*p.turbulence*0.28f64,station,churn);
}
pub fn flowRow(p:Plume,width:u32,y:f64)->List<Flame> {
    return g.indices(width).map(fn(i)=>flame(p,f64_from_u32(i),y));
}
