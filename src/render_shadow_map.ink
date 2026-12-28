module Studio.RenderShadowMap;
import "render_shadow_volume.ink" as shadow;
import "render_shadow_field.ink" as field;
import "render_volume_lighting.ink" as vol;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_math.ink" as math;

// render/moon-shadows.js (Slate e1d8ce65) consumes KIT.rendering.shadowVolume.
// Supply posed XYZ or XYZUV triangles. Spans are [first,count] pairs in
// vertex or index units. Caster ids are per vertex. Surface animation,
// including deck offsets, is already applied to the positions.
record Mesh {
    vertices:List<f64>,stride:u32,indices:List<u32>,spans:List<u32>,
    ids:List<u32>,dead:List<u32>,
}
record Cloud {dabs:List<vol.Caster>,first:u32,end:u32,scale:f64,}
record Target {volume:shadow.Volume,grid:shadow.Grid,paired:Bool,}
// Depth is the red channel actually bound to the ordinary receiver.
// On paired maps it holds the high byte. Clean taps restore both nibbles.
record Pixels {target:Target,depth:List<f64>,packed:List<u32>,}
record Pass {cache:field.Cache,filter:shadow.Filter,pixels:Pixels,redraw:Bool,}
record Rect {x:u32,y:u32,w:u32,h:u32,}
record Face {a:r.Point,b:r.Point,c:r.Point,area:f64,owner:u32,}
record Ellipse {p:r.Point,rx:f64,ry:f64,shear:f64,}

pub fn triangles(data:List<f64>)->Mesh {
    return Mesh{vertices:data,stride:3,indices:[],spans:[0,quot_or(length(data),3,0)],ids:[],dead:[]};
}
fn validGrid(v:shadow.Volume,grid:shadow.Grid)->Bool {
    let p=v.center;
    return grid.width>0 && grid.height>0 && grid.width<=2048 && grid.height<=2048 &&
        v.basis.valid && v.extent>0f64 && is_finite(v.extent) &&
        is_finite(p.x) && is_finite(p.y) && is_finite(p.z);
}
fn validSpans(pairs:List<u32>,limit:u32)->Bool {
    var first:u32=0;
    var count:Bool=false;
    var valid:Bool=true;
    for n in pairs {
        if count {valid=valid && first<=limit && n<=limit-first && rem_or(n,3,0)==0;}
        else {first=n;}
        count= !count;
    }
    return valid && !count;
}
fn validMesh(m:Mesh)->Bool {
    if m.stride!=3 && m.stride!=5 {return false;}
    let n=quot_or(length(m.vertices),m.stride,0);
    if n*m.stride!=length(m.vertices) || (length(m.ids)>0 && length(m.ids)!=n) {return false;}
    var valid:Bool=true;
    for i in m.indices {valid=valid && i<n;}
    for id in m.ids {valid=valid && id<256;}
    let limit=if length(m.indices)>0 {length(m.indices)} else {n};
    return valid && rem_or(limit,3,0)==0 && validSpans(m.spans,limit);
}
fn validCloud(c:Cloud)->Bool {
    return c.first<c.end && c.end<=length(c.dabs) && is_finite(c.scale);
}

fn bound(x:f64,n:u32)->u32 {
    return g.unsigned(g.clamp(x,0f64,f64_from_u32(n)));
}
fn bounds(grid:shadow.Grid,x0:f64,y0:f64,x1:f64,y1:f64)->Rect {
    let left=bound(-floor(0.5f64-x0),grid.width);
    let bottom=bound(-floor(0.5f64-y0),grid.height);
    let right=bound(floor(x1-0.5f64)+1f64,grid.width);
    let top=bound(floor(y1-0.5f64)+1f64,grid.height);
    if right<=left || top<=bottom {return Rect{x:0,y:0,w:0,h:0};}
    return Rect{x:left,y:bottom,w:right-left,h:top-bottom};
}
fn screen(q:r.Point,grid:shadow.Grid)->r.Point {
    return r.point((1f64+q.x)*0.5f64*f64_from_u32(grid.width),
        (1f64+q.y)*0.5f64*f64_from_u32(grid.height),(1f64-q.z)*0.5f64);
}
fn indexOf(m:Mesh,k:u32)->u32 {return m.indices.at_or(k,k);}
fn vanished(dead:List<u32>,id:u32)->Bool {
    return id!=0 && (dead.at_or(0,0)==id || dead.at_or(1,0)==id || dead.at_or(2,0)==id || dead.at_or(3,0)==id);
}
fn vertex(m:Mesh,t:Target,i:u32)->r.Point {
    if vanished(m.dead,m.ids.at_or(i,0)) {return screen(r.point(2f64,2f64,-2f64),t.grid);}
    let k=i*m.stride;
    let p=r.point(m.vertices.at_or(k,0f64),m.vertices.at_or(k+1,0f64),m.vertices.at_or(k+2,0f64));
    return screen(shadow.project(t.volume,p),t.grid);
}

// One D24 word plus front owner, followed (only on separate surfaces)
// by a D24 word for the nearest different owner. Strict LESS preserves
// the first draw on a tie. A closer face of the same owner never
// displaces the foreign layer. This folds the two depth passes into one.
fn insert(out:Buffer<u32>,t:Target,cell:u32,owner:u32,z:f64)->Buffer<u32> {
    if !(z>=0f64 && z<1f64) {return out;}
    let slot=if t.paired {2*cell} else {cell};
    let first=out.at_or(slot,16777215);
    let previous=first&16777215;
    let value=g.unsigned(floor(z*16777215f64+0.5f64));
    if !t.paired {
        if value<previous {return out.set(slot,value);}
        return out;
    }
    let different=owner!=wrapping_shr(first,24);
    if value<previous {
        let next=value|wrapping_shl(owner,24);
        if different {return out.set(slot,next).set(slot+1,previous);}
        return out.set(slot,next);
    }
    if different && value<out.at_or(slot+1,16777215) {return out.set(slot+1,value);}
    return out;
}
fn edge(a:r.Point,b:r.Point,x:f64,y:f64)->f64 {
    return (b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x);
}
// Light-space rows grow upward. Use half-open edges so adjacent
// triangles with opposite windings never double-claim a sample.
fn inside(k:f64,a:r.Point,b:r.Point)->Bool {
    return k>0f64 || (k==0f64 && (a.y>b.y || (a.y==b.y && a.x<b.x)));
}
fn sampleFace(out:Buffer<u32>,t:Target,f:Face,x:u32,y:u32)->Buffer<u32> {
    let u=f64_from_u32(x)+0.5f64;
    let v=f64_from_u32(y)+0.5f64;
    let a=edge(f.b,f.c,u,v);
    let b=edge(f.c,f.a,u,v);
    let c=edge(f.a,f.b,u,v);
    if !inside(a,f.b,f.c) || !inside(b,f.c,f.a) || !inside(c,f.a,f.b) {return out;}
    let z=(a*f.a.z+b*f.b.z+c*f.c.z)/f.area;
    return insert(out,t,y*t.grid.width+x,f.owner,z);
}
fn drawFace(out:Buffer<u32>,t:Target,f:Face)->Buffer<u32> {
    let left=r.min(f.a.x,r.min(f.b.x,f.c.x));
    let bottom=r.min(f.a.y,r.min(f.b.y,f.c.y));
    let right=r.max(f.a.x,r.max(f.b.x,f.c.x));
    let top=r.max(f.a.y,r.max(f.b.y,f.c.y));
    let b=bounds(t.grid,left,bottom,right,top);
    return repeat_until(b.w*b.h,out,fn(s)=>false,fn(i)=>fn(s)=>
        sampleFace(s,t,f,b.x+rem_or(i,b.w,0),b.y+quot_or(i,b.w,0)));
}
fn triangle(out:Buffer<u32>,m:Mesh,t:Target,k:u32)->Buffer<u32> {
    let a=vertex(m,t,indexOf(m,k));
    let b=vertex(m,t,indexOf(m,k+1));
    let last=indexOf(m,k+2);
    let c=vertex(m,t,last);
    let area=edge(a,b,c.x,c.y);
    if area==0f64 || !is_finite(area) {return out;}
    let owner=m.ids.at_or(last,0);
    if area<0f64 {return drawFace(out,t,Face{a:a,b:c,c:b,area: -area,owner:owner});}
    return drawFace(out,t,Face{a:a,b:b,c:c,area:area,owner:owner});
}
fn drawSpan(out:Buffer<u32>,m:Mesh,t:Target,first:u32,count:u32)->Buffer<u32> {
    return repeat_until(quot_or(count,3,0),out,fn(s)=>false,
        fn(i)=>fn(s)=>triangle(s,m,t,first+i*3));
}
fn drawMesh(out:Buffer<u32>,m:Mesh,t:Target)->Buffer<u32> {
    var pixels:Buffer<u32>=out;
    var first:u32=0;
    var count:Bool=false;
    for n in m.spans {
        if count {pixels=drawSpan(pixels,m,t,first,n);}
        else {first=n;}
        count= !count;
    }
    return pixels;
}

// The original caster shader projects the covariance onto the light
// plane, Cholesky factors it and discards outside the half-opacity disk.
// This differs from the screen-space projection used by the color pass.
fn ellipse(t:Target,d:vol.Caster,scale:f64)->Ellipse {
    let v=t.volume;
    let x=v.basis.right;
    let y=v.basis.up;
    let right=r.apply(d.cov,x);
    let rx=sqrt(r.max(0.000000001f64,r.dot(x,right)));
    let shear=r.dot(y,right)/rx;
    let ry=sqrt(r.max(0.000000001f64,r.dot(y,r.apply(d.cov,y))-shear*shear));
    let radius=sqrt(2f64*math.log(2f64*d.alpha))*g.abs(scale)/v.extent;
    let w=0.5f64*f64_from_u32(t.grid.width)*radius;
    let h=0.5f64*f64_from_u32(t.grid.height)*radius;
    return Ellipse{p:screen(shadow.project(v,d.position),t.grid),rx:w*rx,ry:h*ry,shear:h*shear};
}
fn sampleDisk(out:Buffer<u32>,t:Target,d:Ellipse,x:u32,y:u32)->Buffer<u32> {
    let u=(f64_from_u32(x)+0.5f64-d.p.x)/d.rx;
    let v=(f64_from_u32(y)+0.5f64-d.p.y-d.shear*u)/d.ry;
    if !(u*u+v*v<=1f64) {return out;}
    return insert(out,t,y*t.grid.width+x,0,d.p.z);
}
fn disk(out:Buffer<u32>,t:Target,d:vol.Caster,scale:f64)->Buffer<u32> {
    if d.alpha<1f64 || (d.tag&96)!=0 || scale==0f64 {return out;}
    let p=ellipse(t,d,scale);
    if !(p.p.z>=0f64 && p.p.z<1f64 && p.rx>0f64 && p.ry>0f64) {return out;}
    let h=sqrt(p.ry*p.ry+p.shear*p.shear);
    let b=bounds(t.grid,p.p.x-p.rx,p.p.y-h,p.p.x+p.rx,p.p.y+h);
    return repeat_until(b.w*b.h,out,fn(s)=>false,fn(i)=>fn(s)=>
        sampleDisk(s,t,p,b.x+rem_or(i,b.w,0),b.y+quot_or(i,b.w,0)));
}
fn drawCloud(out:Buffer<u32>,t:Target,c:Cloud)->Buffer<u32> {
    return repeat_until(c.end-c.first,out,fn(s)=>false,fn(i)=>fn(s)=>
        disk(s,t,c.dabs.at_or(i+c.first,vol.blankCaster()),c.scale));
}

fn depthAt(word:u32)->f64 {return f64_from_u32(word&16777215)/16777215f64;}
// The 5x5 minimum in packCell is separable. Share the horizontal
// reductions across all five rows of a complete render target.
fn five(data:List<f64>,i:u32,step:u32,x:u32,n:u32)->f64 {
    let a=if x>1 {data.at_or(i-2*step,1f64)} else {1f64};
    let b=if x>0 {data.at_or(i-step,1f64)} else {1f64};
    let d=if x+1<n {data.at_or(i+step,1f64)} else {1f64};
    let e=if x+2<n {data.at_or(i+2*step,1f64)} else {1f64};
    return r.min(data.at_or(i,1f64),r.min(r.min(a,b),r.min(d,e)));
}
fn pair(data:List<u32>,grid:shadow.Grid,rows:List<f64>,z:f64,i:u32)->u32 {
    let owner=wrapping_shr(data.at_or(2*i,0),24);
    let second=depthAt(data.at_or(2*i+1,16777215));
    if owner!=0 {return shadow.pack(z,second,owner,1f64);}
    let nearest=five(rows,i,grid.width,quot_or(i,grid.width,0),grid.height);
    return shadow.pack(z,second,owner,nearest);
}
fn finish(t:Target,data:List<u32>)->Pixels {
    if !t.paired {return Pixels{target:t,depth:data.map(fn(v)=>depthAt(v)),packed:[]};}
    let start:Buffer<f64>=Buffer.empty();
    let front=repeat_until(t.grid.width*t.grid.height,start,fn(s)=>false,fn(i)=>fn(s)=>
        s.push(depthAt(data.at_or(2*i,16777215)))).freeze();
    let w=t.grid.width;
    let rows=front.map_indexed(fn(i)=>fn(z)=>five(front,i,1,rem_or(i,w,0),w));
    let packed=front.map_indexed(fn(i)=>fn(z)=>pair(data,t.grid,rows,z,i));
    let red=packed.map(fn(w)=>f64_from_u32(w&255)/255f64);
    return Pixels{target:t,depth:red,packed:packed};
}
fn draw(t:Target,m:Mesh,c:Option<Cloud>)->Pixels {
    let step:u32=if t.paired {2} else {1};
    let out:Buffer<u32>=buffer_fill(t.grid.width*t.grid.height*step,16777215);
    let first=match c {Some(k)=>drawCloud(out,t,k),None=>out,};
    let data=drawMesh(first,m,t).freeze();
    return finish(t,data);
}
// A small custom target can be used for a single probe. The field
// controller below enforces the original 128 to 2048 resolution range.
pub fn raster(v:shadow.Volume,grid:shadow.Grid,m:Mesh,c:Option<Cloud>)->Result<Pixels,String> {
    if !validGrid(v,grid) {return Err("Invalid light grid");}
    if !validMesh(m) {return Err("Invalid shadow triangles, indices or caster ids");}
    if !c.fold(fn(k)=>validCloud(k),fn(unit)=>true) {return Err("Invalid range of posed shadow splats");}
    let separate=length(m.ids)>0 && c==None;
    return Ok(draw(Target{volume:v,grid:grid,paired:separate},m,c));
}

pub fn empty()->Pass {
    let v=shadow.Volume{center:r.zero(),extent:1f64,basis:shadow.absent()};
    let t=Target{volume:v,grid:shadow.Grid{width:0,height:0},paired:false};
    let f=shadow.Filter{strength:0f64,radius:0f64,bias:0f64,sx:0f64,sy:0f64};
    return Pass{cache:field.empty(),filter:f,redraw:false,pixels:Pixels{target:t,depth:[],packed:[]}};
}
fn cast(s:field.Surface,ids:List<u32>,dead:List<u32>,runs:List<u32>)->Mesh {
    let spans=if s.deckCount>0 {[s.castStart,s.deckCount].concat(runs)} else {runs};
    return Mesh{vertices:s.vertices,stride:5,indices:[],spans:spans,ids:ids,dead:dead};
}
fn submit(old:Pass,s:field.Surface,ids:List<u32>,m:field.Motion,p:field.Plan,grid:shadow.Grid)->Result<Pass,String> {
    let bias=if length(ids)>0 {p.bias} else {0.065f64};
    let f=shadow.Filter{strength:p.strength,radius:p.filter,bias:bias,sx:0f64,sy:0f64};
    if !p.redraw {return Ok(Pass{..old,filter:f,redraw:false});}
    let mesh=cast(s,ids,m.dead,p.spans);
    let pixels=raster(p.volume,grid,mesh,None)?;
    return Ok(Pass{cache:p.next,filter:f,redraw:true,pixels:pixels});
}
// Field geometry revisions cover both vertices and caster membership.
// A changed filter or a disabled frame retains the last valid target.
pub fn prepare(old:Pass,s:field.Surface,ids:List<u32>,l:field.Light,m:field.Motion)->Result<Pass,String> {
    let p=field.prepare(old.cache,s,l,m,false)?;
    return submit(old,s,ids,m,p,shadow.Grid{width:l.size,height:l.size});
}
// The plane receiver reads the bound texture with the standard constant
// bias. The separate body receiver uses the current light's receiverBias.
pub fn body(p:Pixels,f:shadow.Filter,world:r.Point,owner:u32,wide:Bool)->f64 {
    if f.strength<=0f64 || length(p.depth)==0 {return 1f64;}
    let v=p.target.volume;
    let q=shadow.project(v,world);
    if p.target.paired {return shadow.clean(p.packed,p.target.grid,q,v.extent,f,owner,wide);}
    return shadow.filtered(p.depth,p.target.grid,q,v.extent,f);
}
pub fn surface(p:Pixels,f:shadow.Filter,world:r.Point,plane:shadow.Plane)->f64 {
    if f.strength<=0f64 || length(p.depth)==0 {return 1f64;}
    return shadow.surface(p.depth,p.target.grid,p.target.volume,world,shadow.Filter{..f,bias:0.065f64},plane);
}
