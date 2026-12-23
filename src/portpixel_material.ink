module StudioPortPixelMaterial;
import "portpixel_look.ink" as p;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "rig.ink" as r;

// Host identity handles start at one. Reserve zero for an unchanged spec.
pub fn edge_key(spec:u32,edge:u32)->u64 {
    if edge==0 { return 0; }
    return word_widen_u32_to_u64(spec)*4294967296+word_widen_u32_to_u64(edge);
}
pub fn tier(x:f64)->f64 { return n.remainder(x,8f64); }
pub fn normal(v:r.Point)->r.Point {
    let size=m.hypot_all([v.x,v.y,v.z]);
    let k=if size>0f64 { size } else { 1f64 };
    return r.point(v.x/k,v.y/k,v.z/k);
}
pub fn valid_sprite(w:f64,h:f64)->Bool { return !(w>7f64 || h>6f64); }
pub fn fits(at:f64,size:f64)->Bool { return !(at+size>64f64); }
pub fn edge_table(up:f64,a:f64,side:f64,b:f64,down:f64,c:f64,every:f64,share:f64)->List<f64> {
    return [up,a,side,b,down,c,every,share];
}
pub fn ramp_length(size:f64,off:Bool)->f64 {
    return m.min(8f64,size)+(if off { 16f64 } else { 0f64 });
}
pub fn code(kind:String)->f64 {
    if kind=="masonry" { return 1f64; }
    if kind=="planks" { return 2f64; }
    if kind=="tiles" { return 3f64; }
    if kind=="lawn" { return 4f64; }
    if kind=="leaves" { return 5f64; }
    if kind=="thatch" { return 6f64; }
    if kind=="turf" { return 7f64; }
    if kind=="water" { return 8f64; }
    if kind=="needles" { return 9f64; }
    if kind=="rock" { return 10f64; }
    return 0f64;
}
fn hash(c:r.Point,seed:f64)->f64 { return p.hash(c.x,c.y,c.z,seed); }
fn grid(v:r.Point,width:f64)->r.Point { return r.point(floor(v.x/width),floor(v.y/width),floor(v.z/width)); }
fn squared(v:r.Point)->f64 { return r.dot(v,v); }
record Candidate { key:f64,d2:f64,center:r.Point,cell:r.Point, }
pub fn candidate(v:r.Point,k:f64,every:f64,detail:f64)->Candidate {
    let g=every*(1f64/detail)/2f64;
    let c=grid(v,g);
    let key=((k*4096f64+c.x+2048f64)*4096f64+c.y+2048f64)*4096f64+c.z+2048f64;
    let h=r.scale(r.point(c.x+0.2f64+0.6f64*hash(c,1f64),c.y+0.2f64+0.6f64*hash(c,2f64),c.z+0.2f64+0.6f64*hash(c,3f64)),g);
    return Candidate{key:key,d2:squared(r.sub(v,h)),center:h,cell:c};
}
pub fn anchor(v:r.Point,norm:r.Point,h:r.Point,c:r.Point,k:f64,detail:f64,i:f64,ramp:f64,lit:f64)->List<f64> {
    let dd=r.dot(r.sub(h,v),norm);
    let a=r.sub(h,r.scale(norm,dd));
    let pixel=1f64/detail;
    let q=if squared(r.sub(a,v))>pixel*pixel { v } else { a };
    return [q.x,q.y,q.z,i,norm.x,norm.y,norm.z,hash(c,811f64+k),k,ramp-1f64,lit,hash(c,977f64)];
}
pub fn level(px:f64,fp:f64)->f64 {
    if !n.truthy(fp) { return px; }
    return px*m.pow(2f64,n.round(m.log2(fp/px)));
}
record Leaf { key:f64,band:f64, }
pub fn leaf(v:r.Point,norm:r.Point,t:f64,sun:r.Point,px:f64,cluster:f64,seed:f64,mix:f64,gain:f64,count:f64)->Leaf {
    let size=cluster*px;
    let site=p.worley(v.x,v.y,v.z,size,seed,seed+1f64,seed+2f64).position;
    let c=grid(site,size);
    let delta=normal(r.sub(v,site));
    let blended=normal(r.add(r.scale(norm,1f64-mix),r.scale(delta,mix)));
    let light=t+gain*(m.max(0f64,r.dot(blended,sun))-m.max(0f64,r.dot(norm,sun)));
    let key=(c.x+50000f64)*1e10f64+(c.y+50000f64)*1e5f64+(c.z+50000f64);
    return Leaf{key:key,band:p.band(light,count)};
}
record View { axes:r.Matrix,eye:r.Point,ortho:Bool,oh:f64,asp:f64,tp:f64,w:f64,h:f64,x:f64,y:f64, }
fn project(v:r.Point,view:View)->r.Point {
    let d=r.apply(view.axes,r.sub(v,view.eye));
    let cb=if n.truthy(-d.z) { -d.z } else { 1e-6f64 };
    let u=if view.ortho { d.x/(view.oh*view.asp) } else { d.x/cb*(view.tp/view.asp) };
    let vpos=if view.ortho { d.y/view.oh } else { d.y/cb*view.tp };
    return r.point((u+1f64)*0.5f64*view.w-0.5f64,(vpos+1f64)*0.5f64*view.h-0.5f64,0f64);
}
fn visible(v:r.Point,g:r.Point,level:r.Point,seed:f64,marks:f64,mc:f64,ma:f64,view:View,masks:List<f64>)->Bool {
    if !p.shown(g,level.x,level.y,seed,true) { return false; }
    var atom:r.Point=g;
    var l:f64=level.x;
    for i in 0..6 {
        if l> -2f64 { atom=p.descend(atom,l,seed,true); l=l-1f64; }
    }
    if hash(atom,seed+5f64)>marks { return false; }
    let q=r.scale(r.point(atom.x+0.15f64+0.7f64*hash(atom,seed),
        atom.y+0.15f64+0.7f64*hash(atom,seed+1f64),atom.z+0.15f64+0.7f64*hash(atom,seed+2f64)),ma);
    if squared(r.sub(q,v))>mc*mc*1.5f64 { return false; }
    let screen=project(q,view);
    let x=n.round(view.x-screen.x);
    let y=n.round(view.y-screen.y);
    if m.abs(x)>2f64 || y<0f64 || y>2f64 { return false; }
    let id=n.uint32(floor(hash(atom,seed+6f64)*f64_from_u32(length(masks))));
    return n.bit_and(n.unsigned_right(masks.at_or(id,0f64),y*5f64+x+2f64),1f64)!=0f64;
}
// Every mark on this cluster selects the same adjacent ramp entry, so
// visibility can stop at the first hit.
pub fn marked(v:r.Point,px:f64,fp:f64,mark:f64,seed:f64,marks:f64,view:View,masks:List<f64>)->Bool {
    let level=p.nest(px,fp);
    let mc=mark*px*m.pow(2f64,level.x);
    let ma=mark*px*0.25f64;
    let center=grid(v,mc);
    var hit:Bool=false;
    for slot in 0..27 {
        let k=floor(f64_from_u32(slot)/9f64);
        let j=floor(f64_from_u32(slot)/3f64)-3f64*k;
        let i=f64_from_u32(slot)-9f64*k-3f64*j;
        let g=r.add(center,r.point(i-1f64,j-1f64,k-1f64));
        hit=hit || visible(v,g,level,seed,marks,mc,ma,view,masks);
    }
    return hit;
}
pub fn adjacent(band:f64,size:f64)->f64 {
    let step=if band>=size/2f64 { -1f64 } else { 1f64 };
    return m.max(0f64,m.min(size-1f64,band+step));
}
