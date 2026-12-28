module Studio.LiveSurface;
import "rig.ink" as r;
import "geometry_profile.ink" as poly;
import "geometry_hermite.ink" as h;

record Spec {min:r.Point,max:r.Point,cell:f64,capacity:u32,}
record Grid {origin:r.Point,cell:f64,nx:u32,ny:u32,nz:u32,layer:u32,capacity:u32,}
record Brush {cut:Bool,p:r.Point,radii:r.Point,k:f64,}
record Packet {vertices:List<f32>,indices:List<u32>,count:u32,written:u32,}
fn uint(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(e)=>0);}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
pub fn liveSurfaceNet(s:Spec)->Result<Grid,String> {
    if !finite(s.min)||!finite(s.max)||!is_finite(s.cell)||s.cell<=0f64||s.capacity<1||s.capacity>250000 {
        return Err("Invalid live surface budget");
    }
    let d=r.sub(s.max,s.min);
    let x=ceil(d.x/s.cell)+3f64;
    let y=ceil(d.y/s.cell)+3f64;
    let z=ceil(d.z/s.cell)+3f64;
    if x<4f64||y<4f64||z<4f64||x*y*z>1500000f64 {return Err("Invalid live lattice bounds");}
    let o=r.sub(s.min,r.point(s.cell,s.cell,s.cell));
    return Ok(Grid{origin:o,cell:s.cell,nx:uint(x),ny:uint(y),nz:uint(z),layer:uint(x*y),capacity:s.capacity});
}
pub fn dab(p:r.Point,radii:r.Point,k:f64)->Brush {return Brush{cut:false,p:p,radii:radii,k:k};}
pub fn carve(p:r.Point,radii:r.Point,k:f64)->Brush {return Brush{cut:true,p:p,radii:radii,k:k};}

record Span {lo:u32,hi:u32,}
record Field {values:Buffer<f32>,rows:Buffer<Span>,}
fn blank(g:Grid)->Span {return Span{lo:g.nx,hi:0};}
pub fn reset(g:Grid)->Field {
    return Field{values:buffer_fill(g.layer*g.nz,f32_from_f64(10f64)),rows:buffer_fill(g.ny*g.nz,blank(g))};
}
fn merge(a:Span,b:Span)->Span {
    return Span{lo:if a.lo<b.lo {a.lo} else {b.lo},hi:if a.hi>b.hi {a.hi} else {b.hi}};
}
fn span(c:f64,d:f64,n:u32)->Span {
    return Span{lo:uint(r.min(f64_from_u32(n),r.max(1f64,ceil(c-d)))),hi:uint(r.min(f64_from_u32(n-2),floor(c+d)))};
}
fn range(s:Span)->List<u32> {
    if s.hi<s.lo {return [];}
    return poly.indices(s.hi-s.lo+1);
}
record Stroke {c:r.Point,a:r.Point,small:f64,band:f64,cut:Bool,k:f64,}
fn stroke(g:Grid,b:Brush,small:f64)->Stroke {
    let a=r.point(g.cell/b.radii.x,g.cell/b.radii.y,g.cell/b.radii.z);
    let c=r.scale(r.sub(b.p,g.origin),1f64/g.cell);
    return Stroke{c:c,a:a,small:small,band:1f64+(b.k+1.5f64*g.cell)/small,cut:b.cut,k:b.k};
}
fn blend(s:Stroke,prior:f32,dx:f64,d2:f64)->f32 {
    let d=s.small*(sqrt(dx*dx+d2)-1f64);
    let a=if s.cut {-f64_from_f32(prior)} else {f64_from_f32(prior)};
    let diff=d-a;
    let t=r.max(0f64,s.k-r.max(diff,-diff));
    let v=r.min(a,d)-t*t*(0.25f64/s.k);
    return f32_from_f64(if s.cut {-v} else {v});
}
fn row(g:Grid,f:Field,s:Stroke,j:u32,d2:f64)->Field {
    let xs=span(s.c.x,sqrt(r.max(0f64,s.band*s.band-d2))/s.a.x,g.nx);
    if xs.lo>xs.hi {return f;}
    let bounds=merge(f.rows.at_or(j,blank(g)),Span{lo:xs.lo-1,hi:xs.hi});
    var data:Buffer<f32>=f.values;
    for offset in range(xs) {
        let x=xs.lo+offset;
        let i=j*g.nx+x;
        let dx=(f64_from_u32(x)-s.c.x)*s.a.x;
        let prior=data.at_or(i,f32_from_f64(10f64));
        data=data.set(i,blend(s,prior,dx,d2));
    }
    return Field{values:data,rows:f.rows.set(j,bounds)};
}
fn plane(g:Grid,f:Field,s:Stroke,z:u32)->Field {
    let dz=(f64_from_u32(z)-s.c.z)*s.a.z;
    let ys=span(s.c.y,sqrt(r.max(0f64,s.band*s.band-dz*dz))/s.a.y,g.ny);
    var next:Field=f;
    for offset in range(ys) {
        let y=ys.lo+offset;
        let dy=(f64_from_u32(y)-s.c.y)*s.a.y;
        next=row(g,next,s,z*g.ny+y,dz*dz+dy*dy);
    }
    return next;
}
pub fn paint(g:Grid,f:Field,b:Brush)->Field {
    let small=r.min(b.radii.x,r.min(b.radii.y,b.radii.z));
    if !finite(b.p)||!finite(b.radii)||!is_finite(b.k)||small<=0f64||b.k<=0f64 {return f;}
    let s=stroke(g,b,small);
    let zs=span(s.c.z,s.band/s.a.z,g.nz);
    var next:Field=f;
    for offset in range(zs) {next=plane(g,next,s,zs.lo+offset);}
    return next;
}
record Raster {values:List<f32>,rows:List<Span>,}
fn read(f:Raster,i:u32)->f64 {return f64_from_f32(f.values.at_or(i,f32_from_f64(10f64)));}
fn corners(g:Grid,f:Raster,i:u32)->List<f64> {
    let j=i+g.layer;
    return [read(f,i),read(f,i+1),read(f,i+g.nx),read(f,i+g.nx+1),
        read(f,j),read(f,j+1),read(f,j+g.nx),read(f,j+g.nx+1)];
}
fn v(a:List<f64>,i:u32)->f64 {return a.at_or(i,0f64);}
fn gradient(a:List<f64>)->r.Point {
    let x=v(a,1)-v(a,0)+v(a,3)-v(a,2)+v(a,5)-v(a,4)+v(a,7)-v(a,6);
    let y=v(a,2)-v(a,0)+v(a,3)-v(a,1)+v(a,6)-v(a,4)+v(a,7)-v(a,5);
    let z=v(a,4)-v(a,0)+v(a,5)-v(a,1)+v(a,6)-v(a,2)+v(a,7)-v(a,3);
    let d=sqrt(x*x+y*y+z*z);
    return r.scale(r.point(x,y,z),if d>0f64 {1f64/d} else {1f64});
}
fn crossing(e:h.Edge,t:f64)->r.Point {
    let x=if e.axis==0 {t} else {f64_from_u32(e.from&1)};
    let y=if e.axis==1 {t} else {f64_from_u32(wrapping_shr(e.from,1)&1)};
    let z=if e.axis==2 {t} else {f64_from_u32(wrapping_shr(e.from,2))};
    return r.point(x,y,z);
}
fn center(samples:List<f64>,edges:List<h.Edge>)->r.Point {
    var sum:r.Point=r.zero();
    var n:f64=0f64;
    for e in edges {
        let a=v(samples,e.from);
        let b=v(samples,e.to);
        if (a<0f64)!=(b<0f64) {
            sum=r.add(sum,crossing(e,a/(a-b)));
            n=n+1f64;
        }
    }
    return r.point(sum.x/n,sum.y/n,sum.z/n);
}
record Output {vertices:Buffer<f32>,indices:Buffer<u32>,ids:Buffer<u32>,count:u32,}
fn append(data:Buffer<f32>,p:r.Point)->Buffer<f32> {
    return data.push(f32_from_f64(p.x)).push(f32_from_f64(p.y)).push(f32_from_f64(p.z));
}
fn quad(data:Buffer<u32>,p:u32,a:u32,back:u32,b:u32,inside:Bool)->Buffer<u32> {
    let q=if inside {a} else {b};
    let last=if inside {b} else {a};
    return data.push(p).push(q).push(back).push(p).push(back).push(last);
}
fn emit(g:Grid,o:Output,i:u32,s:List<f64>,edges:List<h.Edge>)->Output {
    if o.count>=g.capacity {return Output{..o,count:g.capacity+1};}
    let base=r.point(f64_from_u32(rem_or(i,g.nx,0)),f64_from_u32(quot_or(rem_or(i,g.layer,0),g.nx,0)),f64_from_u32(quot_or(i,g.layer,0)));
    let p=r.add(g.origin,r.scale(r.add(base,center(s,edges)),g.cell));
    let vertices=append(append(o.vertices,p),gradient(s));
    // Quad neighbours lie in this layer or the preceding one.
    let size=2*g.layer;
    let ids=o.ids.set(rem_or(i,size,0),o.count);
    let inside=v(s,0)<0f64;
    var data:Buffer<u32>=o.indices;
    if inside!=(v(s,1)<0f64) {data=quad(data,o.count,ids.at_or(rem_or(i-g.nx,size,0),0),ids.at_or(rem_or(i-g.nx-g.layer,size,0),0),ids.at_or(rem_or(i-g.layer,size,0),0),inside);}
    if inside!=(v(s,2)<0f64) {data=quad(data,o.count,ids.at_or(rem_or(i-g.layer,size,0),0),ids.at_or(rem_or(i-g.layer-1,size,0),0),ids.at_or(rem_or(i-1,size,0),0),inside);}
    if inside!=(v(s,4)<0f64) {data=quad(data,o.count,ids.at_or(rem_or(i-1,size,0),0),ids.at_or(rem_or(i-1-g.nx,size,0),0),ids.at_or(rem_or(i-g.nx,size,0),0),inside);}
    return Output{vertices:vertices,indices:data,ids:ids,count:o.count+1};
}
fn mixed(g:Grid,f:Raster,i:u32)->Bool {
    let inside=read(f,i)<0f64;
    let j=i+g.layer;
    if inside!=(read(f,i+1)<0f64)||inside!=(read(f,i+g.nx)<0f64)||inside!=(read(f,i+g.nx+1)<0f64) {return true;}
    if inside!=(read(f,j)<0f64)||inside!=(read(f,j+1)<0f64) {return true;}
    return inside!=(read(f,j+g.nx)<0f64)||inside!=(read(f,j+g.nx+1)<0f64);
}
fn scan(g:Grid,f:Raster,o:Output,j:u32,edges:List<h.Edge>)->Output {
    let a=merge(f.rows.at_or(j,blank(g)),f.rows.at_or(j+1,blank(g)));
    let b=merge(f.rows.at_or(j+g.ny,blank(g)),f.rows.at_or(j+g.ny+1,blank(g)));
    let bounds=merge(a,b);
    var next:Output=o;
    for offset in range(bounds) {
        let i=j*g.nx+bounds.lo+offset;
        if next.count<=g.capacity && mixed(g,f,i) {
            // Match the live mesher: reject the first excess vertex
            // before writing either the vertex or its adjacent quads.
            if next.count==g.capacity {
                next=Output{..next,count:g.capacity+1};
            } else {
                next=emit(g,next,i,corners(g,f,i),edges);
            }
        }
    }
    return next;
}
// Mesh is a read in Slate's live API. Keep both the signed distances
// and the occupied row spans so a subsequent dab or carve can continue
// from the displayed field, even if the last preview exceeded its budget.
record Edit {grid:Grid,raster:Raster,}
pub fn capture(g:Grid,f:Field)->Edit {
    return Edit{grid:g,raster:Raster{values:f.values.freeze(),rows:f.rows.freeze()}};
}
pub fn resume(edit:Edit)->Field {
    return Field{values:buffer(edit.raster.values),rows:buffer(edit.raster.rows)};
}
pub fn preview(edit:Edit)->Result<Packet,String> {
    let g=edit.grid;
    let raster=edit.raster;
    let edges=h.edges();
    let ys=poly.indices(g.ny-1);
    var out:Output=Output{vertices:Buffer.empty(),indices:Buffer.empty(),ids:buffer_fill(2*g.layer,0),count:0};
    for z in poly.indices(g.nz-1) {
        if out.count<=g.capacity {
            for y in ys {
                if out.count<=g.capacity {out=scan(g,raster,out,z*g.ny+y,edges);}
            }
        }
    }
    if out.count>g.capacity {return Err("Live surface vertex budget exhausted");}
    let indices=out.indices.freeze();
    return Ok(Packet{vertices:out.vertices.freeze(),indices:indices,count:out.count,written:length(indices)});
}
pub fn mesh(g:Grid,f:Field)->Result<Packet,String> {
    return preview(capture(g,f));
}
pub fn update(g:Grid,commands:List<Brush>)->Result<Packet,String> {
    if length(commands)==0 {return Ok(Packet{vertices:[],indices:[],count:0,written:0});}
    var field:Field=reset(g);
    for b in commands {field=paint(g,field,b);}
    return mesh(g,field);
}

// A submission owns one tape per actor. The game can evaluate the batch
// in its job system, then publish all slots together at a frame boundary.
record Stream {grids:List<Grid>,tapes:List<List<Brush>>,packets:List<Packet>,active:Bool,busy:Bool,ready:Bool,}
fn emptyPacket()->Packet {return Packet{vertices:[],indices:[],count:0,written:0};}
pub fn surfaceStream(specs:List<Spec>)->Result<Stream,String> {
    var grids:Buffer<Grid>=Buffer.empty();
    var valid:Bool=true;
    for s in specs {
        let grid=liveSurfaceNet(s);
        valid=valid&&grid.fold(fn(g)=>true,fn(e)=>false);
        let fallback=Grid{origin:r.zero(),cell:1f64,nx:4,ny:4,nz:4,layer:16,capacity:1};
        grids=grids.push(grid.fold(fn(g)=>g,fn(e)=>fallback));
    }
    if !valid {return Err("Invalid live surface stream specification");}
    return Ok(Stream{grids:grids.freeze(),tapes:[],packets:specs.map(fn(s)=>emptyPacket()),active:true,busy:false,ready:false});
}
fn quantize(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
fn packed(p:r.Point)->r.Point {return r.point(quantize(p.x),quantize(p.y),quantize(p.z));}
fn recordBrush(b:Brush)->Brush {
    return Brush{cut:b.cut,p:packed(b.p),radii:packed(b.radii),k:quantize(b.k)};
}
// An omitted trailing slot is a reset, never a stale actor. Busy or
// disposed streams ignore new submissions.
pub fn submit(s:Stream,tapes:List<List<Brush>>)->Stream {
    if !s.active||s.busy {return s;}
    let batch=s.grids.map_indexed(fn(i)=>fn(g)=>tapes.at_or(i,[]).map(fn(b)=>recordBrush(b)));
    return Stream{..s,tapes:batch,busy:true,ready:false};
}
pub fn evaluate(s:Stream)->Result<List<Packet>,String> {
    if !s.active||!s.busy {return Ok(s.packets);}
    return batch(s.grids,s.tapes);
}
// Direct capture keeps the author's doubles. Only the worker path passes
// through submit's Float32 recording before these same grids are evaluated.
pub fn batch(grids:List<Grid>,tapes:List<List<Brush>>)->Result<List<Packet>,String> {
    var out:Buffer<Packet>=Buffer.empty();
    var i:u32=0;
    var ok:Bool=true;
    for g in grids {
        if ok {
            let result=update(g,tapes.at_or(i,[]));
            ok=result.fold(fn(p)=>true,fn(e)=>false);
            out=out.push(result.fold(fn(p)=>p,fn(e)=>emptyPacket()));
        }
        i=i+1;
    }
    if !ok {return Err("Live surface vertex budget exhausted");}
    return Ok(out.freeze());
}
pub fn dispose(s:Stream)->Stream {return Stream{..s,active:false,busy:false,ready:false,tapes:[]};}
pub fn complete(s:Stream,result:Result<List<Packet>,String>)->Stream {
    if !s.active||!s.busy {return s;}
    return result.fold(fn(packets)=>if length(packets)==length(s.grids) {
        Stream{..s,tapes:[],packets:packets,busy:false,ready:true}
    } else {dispose(s)},fn(e)=>dispose(s));
}
