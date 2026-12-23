module StudioPortPixelLook;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "rig.ink" as r;

// Keep the initial dot product in binary64. Reducing each product to a
// machine word early changes which child is chosen for distant cells.
fn hash(x:f64,y:f64,z:f64,s:f64)->f64 {
    let h=n.uint32(x*374761393f64+y*668265263f64+z*1440662683f64+s*1274126177f64);
    let a=word_narrow_u64_to_u32(word_widen_u32_to_u64(h ^ wrapping_shr(h,13))*1274126177);
    let b=word_narrow_u64_to_u32(word_widen_u32_to_u64(a ^ wrapping_shr(a,16))*2246822519);
    return f64_from_u32(b ^ wrapping_shr(b,13))/4294967296f64;
}
record Cell { distance:f64,position:r.Point, }
pub fn worley(x:f64,y:f64,z:f64,cell:f64,s:f64,t:f64,u:f64)->Cell {
    let gx=x/cell;
    let gy=y/cell;
    let gz=z/cell;
    var best:f64=1e9f64;
    var pos:r.Point=r.zero();
    for slot in 0..27 {
        let k=floor(f64_from_u32(slot)/9f64);
        let j=floor(f64_from_u32(slot)/3f64)-3f64*k;
        let i=f64_from_u32(slot)-9f64*k-3f64*j;
        let a=floor(gx)+(i-1f64);
        let b=floor(gy)+(j-1f64);
        let c=floor(gz)+(k-1f64);
        let px=a+0.15f64+0.7f64*hash(a,b,c,s);
        let py=b+0.15f64+0.7f64*hash(a,b,c,t);
        let pz=c+0.15f64+0.7f64*hash(a,b,c,u);
        let delta=r.point(px-gx,py-gy,pz-gz);
        let d=r.dot(delta,delta);
        if d<best { best=d; pos=r.point(px,py,pz); }
    }
    return Cell{distance:sqrt(best),position:r.scale(pos,cell)};
}
fn key(p:r.Point,volume:Bool)->f64 { return if volume { p.x+7f64*p.z } else { p.x }; }
fn child(p:r.Point,level:f64,seed:f64,volume:Bool)->r.Point {
    let count=if volume { 8f64 } else { 4f64 };
    let bits=floor(hash(key(p,volume),p.y,level,seed)*count);
    return r.point(n.bit_and(bits,1f64),n.bit_and(floor(bits/2f64),1f64),floor(bits/4f64));
}
pub fn shown(p:r.Point,level:f64,fade:f64,seed:f64,volume:Bool)->Bool {
    let parent=r.point(floor(p.x/2f64),floor(p.y/2f64),floor(p.z/2f64));
    let q=child(parent,21f64+level,seed,volume);
    let diff=r.sub(p,r.scale(parent,2f64));
    return (diff.x==q.x && diff.y==q.y && diff.z==q.z) || hash(key(p,volume),p.y,41f64+level,seed)>=fade;
}
pub fn descend(p:r.Point,level:f64,seed:f64,volume:Bool)->r.Point {
    return r.add(r.scale(p,2f64),child(p,20f64+level,seed,volume));
}
pub fn nest(size:f64,fp:f64)->r.Point {
    let value=m.max(-2f64,m.min(4f64,m.log2(m.max(fp,1e-6f64)/size)));
    return r.point(floor(value),value-floor(value),0f64);
}
pub fn keep(detail:f64,fp:f64)->f64 { return m.min(1f64,(0.25f64*(1f64/detail))/m.max(1e-6f64,fp)); }
pub fn unfold(a:f64,b:f64)->r.Point {
    let y=1f64-m.abs(a)-m.abs(b);
    let x=if y<0f64 { (1f64-m.abs(b))*(if a>=0f64 { 1f64 } else { -1f64 }) } else { a };
    let z=if y<0f64 { (1f64-m.abs(a))*(if b>=0f64 { 1f64 } else { -1f64 }) } else { b };
    let length=m.hypot_all([x,y,z]);
    let k=if length>0f64 { length } else { 1f64 };
    return r.point(x/k,y/k,z/k);
}
pub fn band(t:f64,count:f64)->f64 { return m.max(0f64,m.min(count-1f64,floor(t*count))); }

pub fn bayer(x:f64,y:f64)->f64 {
    let ranks:List<f64>=[0f64,8f64,2f64,10f64,12f64,4f64,14f64,6f64,3f64,11f64,1f64,9f64,15f64,7f64,13f64,5f64];
    return (ranks.at_or((n.uint32(x)&3)+(n.uint32(y)&3)*4,0f64)+0.5f64)/16f64;
}
fn weight(k:f64)->f64 {
    if k==0f64 { return 0.30f64; }
    if k==1f64 { return 0.55f64; }
    if k==2f64 { return 0.15f64; }
    return m.nan();
}
pub fn distance(total:f64,x:f64,y:f64,k:f64)->f64 { return total+(x-y)*(x-y)*weight(k); }
pub fn shade(v:f64)->f64 { return v*0.64f64; }
pub fn luma(total:f64,v:f64,k:f64)->f64 { return total+v*weight(k); }
pub fn outline(v:f64,light:f64)->f64 { return m.min(1f64,v*m.max(1f64,0.12f64/m.max(light,0.001f64))); }
pub fn brightness(x:f64,y:f64,z:f64)->f64 { return x*0.30f64+y*0.55f64+z*0.15f64; }
pub fn normalized(v:f64,cutoff:f64)->f64 { return (v-cutoff)/(1f64-cutoff); }
fn cycle_coord(x:f64,w:f64)->f64 { return n.remainder(n.remainder(x,w)+w,w); }
pub fn tile(x:f64,y:f64,w:f64,h:f64)->f64 { return cycle_coord(y,h)*w+cycle_coord(x,w); }
pub fn tone(v:f64,a:f64,b:f64,rank:f64,amount:f64,low:f64)->r.Point {
    let share=(v-a)/(b-a);
    let threshold=0.5f64+(rank-0.5f64)*amount;
    return r.point(share,threshold,if share>=threshold { low+1f64 } else { low });
}
pub fn valid_index(i:f64,count:f64)->Bool { return i>=0f64 && i<count && floor(i)==i && i<=9007199254740991f64; }
pub fn stop(name:String,count:f64,fallback:f64)->f64 {
    if name=="shadow" { return 0f64; }
    if name=="midtone" { return floor((count-1f64)/2f64); }
    if name=="highlight" { return count-1f64; }
    return fallback;
}
