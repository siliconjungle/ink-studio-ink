module StudioSurfaceMarks;
import "portpixel_raised.ink" as k;
import "portpixel_look.ink" as p;
import "portpixel_patterns.ink" as pat;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;
record View { on:Bool,fp:f64,ortho:Bool,oh:f64,t:f64,x:f64,y:f64,axes:List<f64>,eye:List<f64>,tp:f64,asp:f64,w:f64,h:f64, }
record Style { kind:String,size:f64,density:f64,masks:List<f64>,large:List<f64>,flowers:List<List<f64>>,
    wind:Bool,clumps:f64,patch:f64,base:f64,speed:f64,tier:f64, }
record Mark { best:f64,shade:Bool,index:f64,direct:f64, }
record ResultMark { index:f64,direct:f64,above:f64,key:f64, }
fn dot(v:View,i:u32,x:f64,y:f64,z:f64)->f64 {
    return v.axes.at_or(i,0f64)*x+v.axes.at_or(i+1,0f64)*y+v.axes.at_or(i+2,0f64)*z;
}
fn screen(v:View,q:r.Point)->r.Point {
    let x=q.x-v.eye.at_or(0,0f64);
    let y=q.y-v.eye.at_or(1,0f64);
    let z=q.z-v.eye.at_or(2,0f64);
    let depth= -dot(v,6,x,y,z);
    let cb=if depth==0f64 { 1e-6f64 } else { depth };
    let a=dot(v,0,x,y,z);
    let b=dot(v,3,x,y,z);
    let u=if v.ortho { a/(v.oh*v.asp) } else { a/cb*(v.tp/v.asp) };
    let t=if v.ortho { b/v.oh } else { b/cb*v.tp };
    return r.point(n.round(v.x-((u+1f64)*0.5f64*v.w-0.5f64)),n.round(v.y-((t+1f64)*0.5f64*v.h-0.5f64)),0f64);
}
fn atom(q:r.Point,l:f64,seed:f64,volume:Bool)->r.Point {
    return repeat_until(6,q,fn(a)=>false,fn(i)=>fn(a)=>if l-f64_from_u32(i)> -2f64 {
        p.descend(a,l-f64_from_u32(i),seed,volume)
    } else { a });
}
fn bit(mask:f64,i:f64)->Bool { return n.bit_and(n.right(mask,i),1f64)!=0f64; }
fn mask_index(masks:List<f64>,hash:f64)->u32 {
    return rem_or(n.uint32(floor(hash*f64_from_u32(length(masks)))),length(masks),0);
}
pub fn step(s:pat.Surface,d:f64)->f64 { return k.rampStep(s.count,s.band,d); }
fn raw(a:r.Point,seed:f64)->f64 { return p.hash(a.x,a.y,a.z,seed); }
fn volume(s:pat.Surface,v:View,o:Style,a:r.Point,unit:f64,cell:f64,old:Mark)->Mark {
    if raw(a,s.seed+5f64)>o.density { return old; }
    let q=r.point((a.x+0.15f64+0.7f64*raw(a,s.seed))*unit,
        (a.y+0.15f64+0.7f64*raw(a,s.seed+1f64))*unit,(a.z+0.15f64+0.7f64*raw(a,s.seed+2f64))*unit);
    let dx=q.x-s.x;
    let dy=q.y-s.y;
    let dz=q.z-s.z;
    if dx*dx+dy*dy+dz*dz>cell*cell*1.5f64 { return old; }
    let hit=screen(v,q);
    if m.abs(hit.x)>2f64 || hit.y<0f64 || hit.y>2f64 || hit.y<=old.best { return old; }
    let mi=mask_index(o.masks,raw(a,s.seed+6f64));
    if !bit(o.masks.at_or(mi,0f64),hit.y*5f64+hit.x+2f64) { return old; }
    let d=if o.kind=="needles" { if s.band>=s.count-1f64 { -1f64 } else { 1f64 } }
        else { if mi==3 { 1f64 } else { -2f64 } };
    return Mark{..old,best:hit.y,index:step(s,d)};
}
record Flower { found:Bool,slot:f64,total:f64, }
fn flower(o:Style,h:f64,center:Bool)->Flower {
    var total:f64=0f64;
    var found:Bool=false;
    var slot:f64= -1f64;
    for f in o.flowers {
        total=total+f.at_or(1,0f64);
        if !found && h<total {
            found=true;
            slot=f.at_or(if center { 2 } else { 0 },f.at_or(0,-1f64));
        }
    }
    return Flower{found:found,slot:slot,total:total};
}
fn tuft(s:pat.Surface,o:Style,a:r.Point,x:f64,y:f64,old:Mark)->Mark {
    let big=p.hash(a.x,a.y,8f64,s.seed)<o.clumps;
    let radius=if big { 3f64 } else { 2f64 };
    let shadow=Mark{..old,shade:old.shade || (y== -1f64 && m.abs(x)<=radius-1f64)};
    if m.abs(x)>radius || y<0f64 || y>radius || y<=old.best { return shadow; }
    let h=p.hash(a.x,a.y,6f64,s.seed);
    let lighter=s.band<=s.count-2f64;
    if big {
        let mask=o.large.at_or(mask_index(o.large,h),0f64);
        let pos=y*7f64+x+3f64;
        if !bit(mask,pos) { return shadow; }
        let d=if !lighter { -1f64 } else { if y==3f64 || !bit(mask,pos+7f64) { 2f64 } else { 1f64 } };
        return Mark{..old,best:y,index:step(s,d),direct: -1f64};
    }
    let f=flower(o,p.hash(a.x,a.y,5f64,s.seed),x==0f64 && y==1f64);
    let mask=if f.found { 4548f64 } else { o.masks.at_or(mask_index(o.masks,h),0f64) };
    if !bit(mask,y*5f64+x+2f64) { return shadow; }
    let d=if !lighter { -1f64 } else { if y==2f64 { 2f64 } else { 1f64 } };
    return Mark{..old,best:y,index:step(s,d),direct:f.slot};
}
fn flat(s:pat.Surface,v:View,o:Style,a:r.Point,unit:f64,old:Mark)->Mark {
    if p.hash(a.x,a.y,4f64,s.seed)>o.density { return old; }
    let phase=v.t*o.speed+p.hash(a.x,a.y,7f64,s.seed);
    if o.kind=="water" && phase-floor(phase)>0.6f64 { return old; }
    let q=r.point((a.x+0.15f64+0.7f64*p.hash(a.x,a.y,0f64,s.seed))*unit,s.y,
        (a.y+0.15f64+0.7f64*p.hash(a.x,a.y,1f64,s.seed))*unit);
    let hit=screen(v,q);
    if o.kind=="water" {
        let mask=o.masks.at_or(mask_index(o.masks,p.hash(a.x,a.y,6f64,s.seed)),0f64);
        if m.abs(hit.x)<=2f64 && hit.y>=0f64 && hit.y<=1f64 && bit(mask,hit.y*5f64+hit.x+2f64) {
            return Mark{..old,best:hit.y,index:step(s,2f64)};
        }
        return old;
    }
    let lean=o.wind && hit.y>=2f64 && m.sin(v.t*1.5f64-(q.x*0.8f64+q.z*0.6f64)*3f64)>0.5f64;
    return tuft(s,o,a,if lean { hit.x-1f64 } else { hit.x },hit.y,old);
}
fn scan(s:pat.Surface,v:View,o:Style,solid:Bool)->Mark {
    let start=Mark{best: -9f64,index:step(s,0f64),direct: -1f64,shade:false};
    if !v.on || (solid && o.density<=0f64) || (o.kind=="turf" && !(s.ny>=0.5f64)) { return start; }
    let level=p.nest(s.pixel,if n.truthy(v.fp) { v.fp } else { s.pixel });
    let cell=o.size*s.pixel*m.pow(2f64,level.x);
    let unit=o.size*s.pixel*0.25f64;
    let gx=floor(s.x/cell);
    let gy=floor(s.y/cell);
    let gz=floor(s.z/cell);
    var best:Mark=start;
    for i in 0..27 {
        if solid || i<9 {
            let x=gx+f64_from_u32(rem_or(i,3,0))-1f64;
            let j=f64_from_u32(rem_or(quot_or(i,3,0),3,0))-1f64;
            let z=gz+f64_from_u32(quot_or(i,9,0))-1f64;
            let q=if solid { r.point(x,gy+j,z) } else { r.point(x,gz+j,0f64) };
            if p.shown(q,level.x,level.y,s.seed,solid) {
                let a=atom(q,level.x,s.seed,solid);
                best=if solid { volume(s,v,o,a,unit,cell,best) } else { flat(s,v,o,a,unit,best) };
            }
        }
    }
    return best;
}
fn grass(s:pat.Surface,o:Style)->pat.Surface {
    let shift=if k.grassPatch(s.x,s.z,o.patch)>0.55f64 { 1f64 } else { 0f64 };
    return pat.Surface{..s,band:m.max(0f64,s.band-shift+o.base)};
}
pub fn marks(input:pat.Surface,v:View,o:Style)->ResultMark {
    let s=if o.kind=="turf" { grass(input,o) } else { input };
    let hit=scan(s,v,o,o.kind!="turf" && o.kind!="water");
    let body=if hit.best<0f64 && hit.shade { step(s,-1f64) } else { hit.index };
    return ResultMark{index:body,direct:hit.direct,above:if o.kind=="needles" { step(s,-2f64) } else { body },
        key:if o.kind=="needles" { o.tier+1f64 } else { m.nan() }};
}
pub fn lawn(input:pat.Surface,o:Style)->ResultMark {
    let s=grass(input,o);
    let cell=o.size*s.pixel;
    let i=floor(s.x/cell);
    let j=floor(s.z/cell);
    let h=p.hash(i,j,0f64,s.seed);
    let dx=m.abs((s.x-(i+0.25f64+0.5f64*p.hash(i,j,1f64,s.seed))*cell)/s.pixel);
    let dz=m.abs((s.z-(j+0.25f64+0.5f64*p.hash(i,j,2f64,s.seed))*cell)/s.pixel);
    let f=flower(o,h,dx<0.5f64 && dz<0.5f64);
    let d=if !f.found && h<f.total+o.density && dz<0.6f64 && dx<1.6f64 {
        if s.band>=s.count-2f64 { -1f64 } else { 1f64 }
    } else { 0f64 };
    return ResultMark{index:step(s,d),direct:if dx+dz<1.1f64 { f.slot } else { -1f64 },
        above:0f64,key:(i+50000f64)*1e5f64+(j+50000f64)};
}
pub fn water(s:pat.Surface,v:View,o:Style,px:f64,shore:f64,shallow:f64,yaw:f64,glint:f64)->f64 {
    if shore/px<1.2f64 { return -1f64; }
    if shore/px<shallow { return step(s,1f64); }
    if v.on { return scan(s,v,o,false).index; }
    let rx=m.cos(yaw);
    let rz= -m.sin(yaw);
    let a=(s.x*rx+s.z*rz)/px;
    let d=(s.x*(-rz)+s.z*rx)/px;
    let row=floor(d/3f64);
    let span=3f64+floor(4f64*p.hash(row,0f64,0f64,s.seed));
    let seg=floor(a/(span*4f64));
    let lit=p.hash(row,seg,1f64,s.seed)<glint*4f64 && a-seg*span*4f64<span && d-row*3f64<1f64;
    return step(s,if lit { 2f64 } else { 0f64 });
}
