module StudioSceneGraph;
import "rig.ink" as r;
import "geometry_mesh.ink" as mesh;
import "geometry_grid.ink" as grid;
import "noise.ink" as noise;
import "portscene_raised.ink" as predicates;
import "portscene_sdf.ink" as sdf;
import "geometry_math.ink" as geo;
import "geometry_profile.ink" as profile;
import "js_math.ink" as math;

pub fn sdfPrimitive(kind:String,d:r.Point,rounding:f64)->sdf.Plan { return sdf.primitive(kind,d,rounding); }
pub fn sdfTransform(plan:sdf.Plan,pose:r.Transform)->sdf.Plan { return sdf.transform(plan,pose); }
pub fn sdfBound(plan:sdf.Plan)->sdf.Plan { return sdf.bound(plan); }
pub fn sdfTag(plan:sdf.Plan,paint:sdf.Paint)->sdf.Plan { return sdf.tag(plan,paint); }
pub fn sdfCombine(plans:List<sdf.Plan>,kind:String)->sdf.Plan { return sdf.combine(plans,kind); }
pub fn sdfEvaluate(plan:sdf.Plan,p:r.Point)->sdf.Hit { return sdf.evaluate(plan,p); }
pub fn sdfCatalog(labels:List<String>,fallback:String)->List<String> { return sdf.catalog(labels,fallback); }
pub fn sdfCharge(remaining:f64,work:f64)->f64 { return remaining-work; }
pub fn sceneLayers(definition:List<u32>,parameters:List<u32>,seed:u32,time:u32)->predicates.Layers {
    return predicates.sceneLayers(definition,parameters,seed,time);
}
pub fn knitCourse(row:f64,columns:u32,loop:List<r.Point>)->List<r.Point> {
    var knots:Buffer<r.Point>=Buffer.empty();
    for i in profile.indices(columns) {
        for v in loop {knots=knots.push(r.point(f64_from_u32(i)+v.x,row+v.y,v.z));}
    }
    return knots.push(r.point(f64_from_u32(columns),row+0.05f64,0f64)).freeze();
}
pub fn knitPoints(path:List<List<f64>>,columns:f64,rows:f64,radius:f64)->List<List<f64>> {
    return path.map(fn(p)=>predicates.knitPoint(p,columns,rows,radius));
}
pub fn station(u:f64,v:f64,w:f64,h:f64)->r.Point {return r.point((u-0.5f64)*w,(v-0.5f64)*h,0f64);}
pub fn yarnPoint(p:r.Point,n:r.Point,height:f64,lift:f64)->r.Point {return r.add(p,r.scale(n,height+lift));}
pub fn textileUV(i:f64,n:f64)->f64 {return (i+0.5f64)/n;}
pub fn stitchKnots(u:f64,v:f64,dx:f64,dy:f64,columns:f64,rows:f64,length:f64,radius:f64,arch:f64,samples:u32)->List<r.Point> {
    let scale=length/(2f64*math.hypot(dx,dy));
    let du=dx*scale/columns;
    let dv=dy*scale/rows;
    return profile.indices(samples+1).map(fn(i)=>stitchPoint(u,v,du,dv,radius,arch,f64_from_u32(i)/f64_from_u32(samples)));
}
fn stitchPoint(u:f64,v:f64,du:f64,dv:f64,radius:f64,arch:f64,t:f64)->r.Point {
    return r.point(u+du*(2f64*t-1f64),v+dv*(2f64*t-1f64),radius*(0.26f64+arch*geo.sin(r.pi()*t)));
}
pub fn weavePath(path:List<r.Point>,mx:f64,my:f64,width:f64,height:f64,flatness:f64)->List<r.Point> {
    return path.map(fn(p)=>r.point(r.sat((p.x+mx)/width),r.sat((p.y+my)/height),p.z*flatness));
}

pub fn facing2(a:List<f64>,b:List<f64>,c:List<f64>)->f64 {
    return predicates.orient(a,b,c);
}
pub fn incircle(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->f64 {
    return predicates.circle(a,b,c,d);
}
pub fn mean3(a:f64,b:f64,c:f64)->f64 { return (a+b+c)/3f64; }
pub fn voxelTriangles(count:u32)->List<List<u32>> {
    var out:Buffer<List<u32>>=Buffer.empty();
    for i in profile.indices(count) {
        let n=i*4;
        out=out.push([n,n+1,n+2]).push([n,n+2,n+3]);
    }
    return out.freeze();
}
pub fn occupancy(samples:List<f64>,iso:f64)->List<u32> {
    return samples.map(fn(d)=>if d<=iso {1} else {0});
}
pub fn blockFace(index:f64)->f64 {return floor(index/2f64);}
pub fn packedBytes(rgb:r.Point)->f64 {return rgb.x*65536f64+rgb.y*256f64+rgb.z;}
pub fn paperBackground(rgb:r.Point)->f64 {return floor(rgb.x)*65536f64+floor(rgb.y)*256f64+rgb.z;}
pub fn reliefCount(lo:f64,hi:f64,cell:f64)->f64 {return 0f64-floor(0f64-(hi-lo+2f64*cell)/cell);}
pub fn reliefLevel(level:f64,distance:f64)->f64 {return level-(-distance);}
pub fn sheetTriangles(total:f64,count:f64,cap:f64,solid:Bool)->f64 {
    if solid {return total+(cap*2f64+count*2f64);}
    return total+cap;
}
record Ring { points:List<profile.UV>,area:f64,valid:Bool, }
fn close2(a:profile.UV,b:profile.UV)->Bool {return math.hypot(a.x-b.x,a.y-b.y)<1e-9f64;}
pub fn ringData(points:List<profile.UV>,size:u32)->Ring {
    let zero=profile.uv(0f64,0f64);
    let count=if close2(points.at_or(0,zero),points.at_or(size-1,zero)) {size-1} else {size};
    var out:Buffer<profile.UV>=Buffer.empty();
    var sum:f64=0f64;
    var valid:Bool=count>=3;
    for i in profile.indices(count) {
        let a=points.at_or(i,zero);
        let b=points.at_or(rem_or(i+1,count,0),zero);
        valid=valid && !close2(a,b);
        sum=sum+a.x*b.y-a.y*b.x;
        out=out.push(a);
    }
    return Ring{points:out.freeze(),valid:valid && geo.abs(sum/2f64)>=1e-9f64,area:sum/2f64};
}
fn inRing(points:List<profile.UV>,p:profile.UV)->Bool {
    let first=points.at_or(0,p);
    var last:profile.UV=first;
    var hit:Bool=false;
    for a in points {
        if crosses(p.x,p.y,a.x,a.y,last.x,last.y) {hit= !hit;}
        last=a;
    }
    return hit!=crosses(p.x,p.y,first.x,first.y,last.x,last.y);
}
pub fn reverseRings(rings:List<Ring>)->List<Bool> {
    let indexed=rings.map_indexed(fn(i)=>fn(row)=>i);
    var reverse:Buffer<Bool>=Buffer.empty();
    for i in indexed {
        let empty=Ring{points:[],area:0f64,valid:false};
        let ring=rings.at_or(i,empty);
        let p=ring.points.at_or(0,profile.uv(0f64,0f64));
        var ccw:Bool=true;
        for j in indexed {
            if i!=j && inRing(rings.at_or(j,empty).points,p) {ccw= !ccw;}
        }
        reverse=reverse.push((ring.area>0f64)!=ccw);
    }
    return reverse.freeze();
}
pub fn packed(rgb:r.Point)->f64 { return (byte(rgb.x)*256f64+byte(rgb.y))*256f64+byte(rgb.z); }
pub fn colorDistance(a:r.Point,b:r.Point)->f64 {
    let d=r.sub(a,b);
    return r.dot(d,d);
}
pub fn rampSlot(level:f64,count:f64)->f64 {
    return r.min(r.max(floor(level*count),0f64),count-1f64);
}
pub fn facetChannel(a:f64,b:f64,c:f64)->f64 { return (a+b+c)*255f64/3f64; }
pub fn addArea(total:f64,length:f64)->f64 { return total+0.5f64*length; }
record Bake { work:f64, triangles:f64, cells:f64, }
pub fn bakeCost(total:Bake,facets:Bool,indices:f64,area:f64,resolution:f64,cells:f64)->Bake {
    let count=indices/3f64;
    let work=if facets { count } else { area/(0.8f64*(resolution*resolution)) };
    let n=cells+7f64;
    let cost=if facets { 0f64 } else { n*n*n };
    return Bake{work:total.work+work,triangles:total.triangles+count,cells:total.cells+cost};
}
pub fn bakeAllowed(total:Bake)->Bool {
    return total.work<=220000f64 && total.triangles<=180000f64 && total.cells<=12000000f64;
}
pub fn sceneRadius(distance:f64)->f64 { return r.max(0.5f64,distance/2f64); }
pub fn sceneDistance(radius:f64)->f64 { return r.max(1f64,radius*3.65f64); }
// Interleave the authored coverage plane in bounded batches. Channel
// coercion follows Uint8Array assignment at the JavaScript boundary.
pub fn packFrame(rgb:List<u32>,alpha:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for a in alpha {
        out=out.push(rgb.at_or(i,0)).push(rgb.at_or(i+1,0)).push(rgb.at_or(i+2,0)).push(a);
        i=i+3;
    }
    return out.freeze();
}
pub fn crosses(x:f64,y:f64,ax:f64,ay:f64,bx:f64,by:f64)->Bool {
    return (ay>y)!=(by>y) && x<(bx-ax)*(y-ay)/(by-ay)+ax;
}

pub fn seedFor(units:List<u32>,seed:u32)->u32 {
    return foldl(units,seed,fn(c)=>fn(h)=>(h^c)*16777619);
}
pub fn draw(seed:u32,index:u32)->f64 { return noise.fraction(noise.random_word(seed,index)); }
pub fn gridCoordinates(x:u32,y:u32,n:u32)->List<f64> { return grid.coordinates(x,y,0,n); }
pub fn gridTriangles(x:u32,n:u32)->List<u32> { return grid.triangles(x,0,n,false); }
pub fn validFace(ids:List<f64>,size:f64)->Bool {
    return foldl(ids,true,fn(i)=>fn(ok)=>ok && i>=0f64 && i<size && floor(i)==i);
}
pub fn weld(points:List<r.Point>)->mesh.Indexed { return mesh.weld(points); }
pub fn centroid(vertices:List<r.Point>,size:f64)->r.Point {
    return r.scale(foldl(vertices,r.zero(),fn(p)=>fn(sum)=>r.add(sum,p)),1f64/size);
}
pub fn faceCross(a:r.Point,b:r.Point,c:r.Point)->r.Point {
    return r.cross(r.sub(b,a),r.sub(c,a));
}
pub fn outward(n:r.Point,at:r.Point,center:r.Point)->Bool {
    return r.dot(n,r.sub(at,center))>=0f64;
}
pub fn planeOffset(n:r.Point,p:r.Point)->f64 { return r.dot(n,p); }
pub fn scale(v:r.Point,s:f64)->r.Point { return r.scale(v,s); }
pub fn cutCenter(points:List<r.Point>,size:f64)->r.Point {
    return foldl(points,r.zero(),fn(v)=>fn(sum)=>r.add(sum,r.scale(v,1f64/size)));
}
pub fn average(points:List<r.Point>,size:f64)->r.Point {
    return divide(foldl(points,r.zero(),fn(v)=>fn(sum)=>r.add(sum,v)),size);
}
record ClipVertex { p:r.Point, uv:r.Point, n:r.Point, }
record EdgeTest { inside:Bool, crossing:Bool, t:f64, }
pub fn edgeTest(a:r.Point,b:r.Point,n:r.Point,d:f64)->EdgeTest {
    let da=r.dot(n,a)-d;
    let db=r.dot(n,b)-d;
    let inside=da<=1e-7f64;
    let crossing=inside!=(db<=1e-7f64);
    return EdgeTest{inside:inside,crossing:crossing,t:if crossing { r.sat(da/(da-db)) } else { 0f64 }};
}
fn lerp(a:r.Point,b:r.Point,t:f64)->r.Point { return r.add(a,r.scale(r.sub(b,a),t)); }
pub fn cut(a:ClipVertex,b:ClipVertex,t:f64)->ClipVertex {
    return ClipVertex{p:lerp(a.p,b.p,t),uv:lerp(a.uv,b.uv,t),n:lerp(a.n,b.n,t)};
}
pub fn project(p:r.Point,center:r.Point,x:r.Point,y:r.Point)->r.Point {
    let q=r.sub(p,center);
    return r.point(r.dot(q,x),r.dot(q,y),0f64);
}
pub fn cutAxis(n:r.Point)->r.Point {
    let refAxis=if n.x > -0.8f64 && n.x<0.8f64 { r.identity().x } else { r.identity().y };
    return r.cross(refAxis,n);
}

fn curve(a:f64,b:f64,t:f64)->f64 {
    let s=1f64-t;
    return t*(3f64*s*s*a+3f64*s*t*b+t*t);
}
pub fn bezier(x1:f64,y1:f64,x2:f64,y2:f64,progress:f64)->f64 {
    var t:f64=progress;
    var active:Bool=true;
    var solved:Bool=false;
    for i in 0..8 {
        if active {
            let s=1f64-t;
            let err=curve(x1,x2,t)-progress;
            if err > -1e-4f64 && err<1e-4f64 { solved=true; active=false; }
            else {
                let slope=3f64*(s*s*x1+2f64*s*t*(x2-x1)+t*t*(1f64-x2));
                t=t-err/slope;
                active=t>0f64 && t<1f64;
            }
        }
    }
    if solved { return curve(y1,y2,t); }
    var lo:f64=0f64;
    var hi:f64=1f64;
    for i in 0..24 {
        t=(lo+hi)*0.5f64;
        if curve(x1,x2,t)<progress { lo=t; } else { hi=t; }
    }
    return curve(y1,y2,t);
}
pub fn progress(a:f64,b:f64,t:f64)->f64 { return (t-a)/(b-a); }
pub fn blendKey(a:f64,b:f64,t:f64)->f64 { return (1f64-t)*a+t*b; }
pub fn smoothKey(t:f64)->f64 { return t*t*(3f64-2f64*t); }
pub fn enclosed(vertices:List<r.Point>,face:List<r.Point>,n:r.Point,offset:f64)->Bool {
    let eps=1e-7f64*10f64;
    let inside=foldl(vertices,true,fn(p)=>fn(ok)=>ok && r.dot(n,p)<=offset+eps);
    return inside && foldl(face,true,fn(p)=>fn(ok)=>ok && within(r.dot(n,p)-offset,-eps,eps));
}
pub fn planeInside(n:r.Point,p:r.Point,offset:f64)->Bool { return r.dot(n,p)<offset-1e-7f64; }
fn rotate(axis:r.Point,c:f64,s:f64)->r.Matrix {
    let t=1f64-c;
    let x=axis.x;
    let y=axis.y;
    let z=axis.z;
    return r.axes(r.point(t*x*x+c,t*x*y-s*z,t*x*z+s*y),
        r.point(t*x*y+s*z,t*y*y+c,t*y*z-s*x),r.point(t*x*z-s*y,t*y*z+s*x,t*z*z+c));
}
pub fn rotation(c:r.Point,s:r.Point)->r.Matrix {
    let basis=r.identity();
    let xy=r.multiply(rotate(basis.y,c.y,s.y),rotate(basis.x,c.x,s.x));
    return r.multiply(rotate(basis.z,c.z,s.z),xy);
}
pub fn localAxes(c:r.Point,s:r.Point,size:r.Point)->r.Matrix {
    return r.multiply(rotation(c,s),r.diagonal(size.x,size.y,size.z));
}
fn product(a:r.Point,b:r.Point)->r.Point { return r.point(a.x*b.x,a.y*b.y,a.z*b.z); }
pub fn facetWorld(axes:r.Matrix,at:r.Point,cell:r.Point,p:r.Point)->r.Point {
    return r.add(at,r.apply(axes,product(p,cell)));
}
pub fn facetLocal(axes:r.Matrix,at:r.Point,cell:r.Point,p:r.Point)->r.Point {
    let q=r.apply(r.transpose(axes),r.sub(p,at));
    return r.point(q.x/cell.x,q.y/cell.y,q.z/cell.z);
}
pub fn facetNormal(axes:r.Matrix,cell:r.Point,n:r.Point)->r.Point {
    return product(r.apply(r.transpose(axes),n),cell);
}

record Facet { id:u32, indices:List<u32>, normal:r.Point, center:r.Point, area:f64, }
pub fn compileFacets(points:List<r.Point>,faces:List<List<u32>>)->List<Facet> {
    var out:Buffer<Facet>=Buffer.empty();
    var id:u32=0;
    for ids in faces {
        let a=points.at_or(ids.at_or(0,0),r.zero());
        let b=points.at_or(ids.at_or(1,0),r.zero());
        let c=points.at_or(ids.at_or(2,0),r.zero());
        let cross=faceCross(a,b,c);
        let length=geo.len(cross);
        if length>1e-12f64 {
            let center=r.scale(r.add(a,r.add(b,c)),1f64/3f64);
            out=out.push(Facet{id:id,indices:ids,center:center,normal:r.scale(cross,1f64/length),area:length/2f64});
        }
        id=id+1;
    }
    return out.freeze();
}
pub fn facetGroup(p:r.Point,quant:f64,spatial:Bool)->r.Point {
    let q=divide(p,quant);
    if spatial {return r.point(floor(q.x),floor(q.y),floor(q.z));}
    return r.point(rounded(q.x),rounded(q.y),rounded(q.z));
}
fn tintChannel(v:f64,gain:f64)->f64 {return r.max(0f64,r.min(255f64,rounded(v*gain)));}
pub fn facetTint(n:r.Point,light:r.Point,ambient:f64,steps:f64,emissive:Bool,variation:f64,hash:u32,rgb:r.Point)->r.Point {
    let dot=r.max(0f64,r.dot(n,light));
    let tone=if steps==1f64 {0.5f64} else {rounded(dot*(steps-1f64))/(steps-1f64)};
    let lighting=if emissive {1f64} else {ambient+(1f64-ambient)*tone};
    let gain=lighting*(1f64-variation+2f64*variation*(f64_from_u32(wrapping_shr(hash,8))/16777215f64));
    return r.point(tintChannel(rgb.x,gain),tintChannel(rgb.y,gain),tintChannel(rgb.z,gain));
}
record PaletteState { ids:Map<u32,u32>, count:u32, slots:Buffer<u32>, first:Buffer<u32>, }
record PaletteEntry { key:u32, index:u32, }
fn assignMaterial(state:PaletteState,item:PaletteEntry)->PaletteState {
    let id=state.ids.get_or(item.key,state.count);
    let slots=state.slots.push(id);
    if id<state.count {return PaletteState{..state,slots:slots};}
    return PaletteState{ids:state.ids.set(item.key,id),count:id+1,slots:slots,first:state.first.push(item.index)};
}
record Palette { slots:List<u32>, first:List<u32>, }
pub fn facetPalette(colors:List<r.Point>)->Palette {
    let items=colors.map_indexed(fn(i)=>fn(c)=>PaletteEntry{index:i,key:geo.unsigned(c.x*65536f64+c.y*256f64+c.z)});
    let init=PaletteState{ids:Map.empty(),count:0,slots:Buffer.empty(),first:Buffer.empty()};
    let p=foldl(items,init,fn(item)=>fn(s)=>assignMaterial(s,item));
    return Palette{slots:p.slots.freeze(),first:p.first.freeze()};
}

record Domain { min:r.Point,max:r.Point, }
pub fn lattice(axes:r.Matrix,origin:r.Point,size:r.Point,lo:r.Point,hi:r.Point)->Domain {
    let first=facetLocal(axes,origin,size,lo);
    var low:r.Point=first;
    var high:r.Point=first;
    for i in 1..8 {
        let p=r.point(if (i&1)==0 {lo.x} else {hi.x},if (i&2)==0 {lo.y} else {hi.y},if (i&4)==0 {lo.z} else {hi.z});
        let q=facetLocal(axes,origin,size,p);
        low=r.point(lower(low.x,q.x),lower(low.y,q.y),lower(low.z,q.z));
        high=r.point(upper(high.x,q.x),upper(high.y,q.y),upper(high.z,q.z));
    }
    return Domain{min:low,max:high};
}
record Volume { min:r.Point,dims:r.Point,cells:f64, }
pub fn volume(domain:Domain)->Volume {
    let a=domain.min;
    let b=domain.max;
    let lo=r.point(floor(a.x),floor(a.y),floor(a.z));
    let dims=r.sub(r.point(0f64-floor(0f64-b.x),0f64-floor(0f64-b.y),0f64-floor(0f64-b.z)),lo);
    return Volume{min:lo,dims:dims,cells:dims.x*dims.y*dims.z};
}
record Site { index:u32, world:r.Point, }
pub fn sites(axes:r.Matrix,origin:r.Point,size:r.Point,volumeInfo:Volume,box:Domain,start:u32,count:u32)->List<Site> {
    let w=geo.unsigned(volumeInfo.dims.x);
    let h=geo.unsigned(volumeInfo.dims.y);
    var out:Buffer<Site>=Buffer.empty();
    for j in profile.indices(count) {
        let i=start+j;
        let row=quot_or(i,w,0);
        let p=r.point(f64_from_u32(rem_or(i,w,0)),f64_from_u32(rem_or(row,h,0)),f64_from_u32(quot_or(row,h,0)));
        let local=r.add(r.add(p,volumeInfo.min),r.point(0.5f64,0.5f64,0.5f64));
        let q=facetWorld(axes,origin,size,local);
        if within(q.x,box.min.x,box.max.x) && within(q.y,box.min.y,box.max.y) && within(q.z,box.min.z,box.max.z) {
            out=out.push(Site{index:i,world:q});
        }
    }
    return out.freeze();
}
pub fn combineFrames(a:r.Transform,b:r.Transform)->r.Transform {
    return r.Transform{axes:r.multiply(a.axes,b.axes),offset:r.place(a,b.offset)};
}
pub fn rasterShape(w:f64,h:f64,channels:f64,size:f64)->Bool {
    return w>0f64 && h>0f64 && w*h<=9007199254740991f64 && channels>=1f64 && channels<=4f64 && w*h*channels==size;
}

pub fn within(n:f64,lo:f64,hi:f64)->Bool { return n>=lo && n<=hi; }
pub fn channel(n:f64)->f64 { return n/255f64; }
pub fn countFor(size:f64,width:f64)->f64 { return size*width; }
pub fn rebase(index:f64,base:f64)->f64 { return index+base; }
pub fn fits(vertices:f64,added:f64,indices:f64,more:f64,materials:f64,extra:f64)->Bool {
    return vertices+added<=250000f64 && indices+more<=1500000f64 && materials+extra<=65535f64;
}
pub fn triangles(total:f64,corners:f64)->f64 { return total+corners-2f64; }
pub fn width(lo:f64,hi:f64)->f64 { return hi-lo; }
pub fn center(lo:f64,hi:f64)->f64 { return (hi+lo)/2f64; }
pub fn lower(a:f64,b:f64)->f64 {
    if a==0f64 && b==0f64 { return -(-a + -b); }
    return r.min(a,b);
}
pub fn upper(a:f64,b:f64)->f64 {
    if a==0f64 && b==0f64 { return a+b; }
    return r.max(a,b);
}
pub fn delta(a:r.Point,b:r.Point)->r.Point { return r.sub(a,b); }
record Plane { n:r.Point,offset:f64, }
record Shell { error:String,corners:List<r.Point>, }
fn badShell(message:String)->Shell {return Shell{error:message,corners:[]};}
fn magnitude(p:r.Point)->f64 {return math.hypot_all([p.x,p.y,p.z]);}
fn roundedPoint(p:r.Point)->r.Point {return r.point(math.fround(p.x),math.fround(p.y),math.fround(p.z));}
record Oriented { face:List<r.Point>,size:u32,n:r.Point,offset:f64,error:String, }
fn orientFace(points:List<r.Point>,ids:List<u32>,center:r.Point)->Oriented {
    var failure:String="";
    let vertices=ids.map(fn(index)=>points.at_or(index,r.zero()));
    let a=vertices.at_or(0,r.zero());
    let cross=faceCross(a,vertices.at_or(1,r.zero()),vertices.at_or(2,r.zero()));
    let size=magnitude(cross);
    if size<1e-7f64 {failure="Degenerate construction face";}
    let normal=normalize(cross,size);
    let flip=!outward(normal,a,center);
    let n=if flip {r.scale(normal,-1f64)} else {normal};
    let zero:u32=0;
    let len=foldl(ids,zero,fn(i)=>fn(total)=>total+1);
    let face=if flip {profile.indices(len).map(fn(i)=>vertices.at_or(len-1-i,r.zero()))} else {vertices};
    let start=face.at_or(0,r.zero());
    let offset=planeOffset(n,start);
    if failure=="" && !enclosed(points,face,n,offset) {failure="Construction faces must enclose a convex volume";}
    return Oriented{face:face,size:len,n:n,offset:offset,error:failure};
}
record Assembly { planes:List<Plane>,unique:u32,corners:Buffer<r.Point>,failure:String, }
fn fan(info:Oriented,buf:Buffer<r.Point>)->Buffer<r.Point> {
    let face=info.face;
    let start=face.at_or(0,r.zero());
    var corners:Buffer<r.Point>=buf;
    for i in profile.indices(info.size-2) {
        let b=face.at_or(i+1,r.zero());
        let c=face.at_or(i+2,r.zero());
        if magnitude(faceCross(start,b,c))>=1e-8f64*1e-8f64 {
            corners=corners.push(roundedPoint(start)).push(roundedPoint(b)).push(roundedPoint(c));
        }
    }
    return corners;
}
fn attach(s:Assembly,info:Oriented)->Assembly {
    if s.failure!="" {return s;}
    if info.error!="" {return Assembly{..s,failure:info.error};}
    let seen=foldl(s.planes,false,fn(p)=>fn(found)=>found || (magnitude(r.sub(p.n,info.n))<1e-7f64 && math.abs(p.offset-info.offset)<1e-7f64));
    let corners=fan(info,s.corners);
    if seen {return Assembly{..s,corners:corners};}
    let plane=Plane{n:info.n,offset:info.offset};
    return Assembly{planes:s.planes.concat([plane]),unique:s.unique+1,corners:corners,failure:""};
}
fn shell(points:List<r.Point>,count:u32,faces:List<List<u32>>)->Shell {
    let center=centroid(points,f64_from_u32(count));
    let initial=Assembly{planes:[],unique:0,corners:Buffer.empty(),failure:""};
    let state=foldl(faces,initial,fn(ids)=>fn(s)=>attach(s,orientFace(points,ids,center)));
    if state.failure!="" {return badShell(state.failure);}
    if state.unique<4 || !foldl(state.planes,true,fn(p)=>fn(ok)=>ok && planeInside(p.n,center,p.offset)) {
        return badShell("Construction pieces need nonzero enclosed volume");
    }
    return Shell{error:"",corners:state.corners.freeze()};
}
pub fn boxShell(center:r.Point,half:r.Point)->Shell {
    var vertices:Buffer<r.Point>=Buffer.empty();
    for z in [-1f64,1f64] {
        vertices=vertices.push(boxCorner(center,half,-1f64,-1f64,z)).push(boxCorner(center,half,1f64,-1f64,z))
            .push(boxCorner(center,half,1f64,1f64,z)).push(boxCorner(center,half,-1f64,1f64,z));
    }
    return shell(vertices.freeze(),8,[[0,3,2,1],[4,5,6,7],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7]]);
}
pub fn tubeShell(start:r.Point,end:r.Point,radius:f64,sides:u32)->Shell {
    let direction=r.sub(end,start);
    let axis=normalize(direction,magnitude(direction));
    let t=tangent(axis);
    let x=normalize(t,magnitude(t));
    let y=perpendicular(axis,x);
    let ids=profile.indices(sides);
    var vertices:Buffer<r.Point>=Buffer.empty();
    for p in [start,end] {
        for i in ids {
            let a=angle(f64_from_u32(i),f64_from_u32(sides));
            vertices=vertices.push(ring(p,x,y,radius,geo.cos(a),geo.sin(a)));
        }
    }
    var polygons:Buffer<List<u32>>=Buffer.empty();
    polygons=polygons.push(ids).push(ids.map(fn(i)=>i+sides));
    for i in ids {
        let j=if i+1==sides {0} else {i+1};
        polygons=polygons.push([i,j,j+sides,i+sides]);
    }
    return shell(vertices.freeze(),sides*2,polygons.freeze());
}
pub fn boxCorner(center:r.Point,half:r.Point,x:f64,y:f64,z:f64)->r.Point {
    return r.add(center,r.apply(r.identity(),r.point(x*half.x,y*half.y,z*half.z)));
}
pub fn tangent(axis:r.Point)->r.Point {
    let up=if axis.y > -0.9f64 && axis.y < 0.9f64 { r.point(0f64,1f64,0f64) } else { r.point(1f64,0f64,0f64) };
    return r.cross(up,axis);
}
pub fn perpendicular(a:r.Point,b:r.Point)->r.Point { return r.cross(a,b); }
pub fn angle(i:f64,sides:f64)->f64 { return i*2f64*r.pi()/sides; }
pub fn ring(p:r.Point,x:r.Point,y:r.Point,radius:f64,c:f64,s:f64)->r.Point {
    return r.add(p,r.add(r.scale(x,radius*c),r.scale(y,radius*s)));
}
pub fn defaultFov()->f64 { return 38f64*r.pi()/180f64; }
pub fn lensRatio(sensor:f64,value:f64)->f64 { return sensor/2f64/value; }
pub fn consistent(a:f64,b:f64)->Bool { return a-b<1e-10f64 && b-a<1e-10f64; }
pub fn validFov(f:f64)->Bool { return f>0f64 && f<r.pi(); }
pub fn normalize(v:r.Point,length:f64)->r.Point {
    if length>1e-9f64 { return r.point(v.x/length,v.y/length,v.z/length); }
    return r.point(0f64,1f64,0f64);
}
pub fn determinant(m:r.Matrix)->f64 { return r.dot(m.x,r.cross(m.y,m.z)); }
fn divide(v:r.Point,d:f64)->r.Point { return r.point(v.x/d,v.y/d,v.z/d); }
pub fn normalMatrix(m:r.Matrix,d:f64)->r.Matrix {
    return r.axes(divide(r.cross(m.y,m.z),d),divide(r.cross(m.z,m.x),d),divide(r.cross(m.x,m.y),d));
}
pub fn position(t:r.Transform,p:r.Point)->r.Point { return r.place(t,p); }
pub fn direction(m:r.Matrix,n:r.Point)->r.Point { return r.apply(m,n); }

// The donor search uses a bounded random walk in adjacent grid cells.
// Reject nearly collinear triangles using the relative squared area.
pub fn displacement(a:r.Point,b:r.Point,prev:r.Point,next:r.Point,lo:f64,hi:f64)->f64 {
    let offset=r.sub(next,prev);
    let d=r.dot(offset,offset);
    if d==0f64 || d<lo*lo || d>hi*hi { return 0f64; }
    let u=r.sub(a,next);
    let v=r.sub(b,next);
    let normal=r.cross(u,v);
    if r.dot(normal,normal)<=r.dot(u,u)*r.dot(v,v)*1e-16f64 { return 0f64; }
    return sqrt(d);
}
pub fn cell(n:f64,size:f64)->f64 { return floor(n/size); }
pub fn pick(start:f64,end:f64,dice:f64)->f64 { return start+floor(dice*(end-start)); }
pub fn attempts(limit:f64,amount:f64,count:f64)->f64 {
    let neg=0f64-amount*count;
    let whole=floor(neg);
    return r.min(limit,0f64-whole);
}
pub fn replaceCandidate(dice:f64,matches:f64)->Bool { return dice*matches<1f64; }

pub fn ordered(a:f64,b:f64)->Bool { return a<b; }
pub fn repeatAxis(n:f64,count:f64,spacing:f64,center:f64)->f64 {
    return center+(n-(count-1f64)/2f64)*spacing;
}
pub fn reflection(plane:f64)->f64 { return 2f64*plane; }
pub fn slicePoint(p:r.Point,dims:r.Point,step:r.Point,origin:r.Point,xAxis:Bool,yAxis:Bool)->r.Point {
    let x=(p.x+0.5f64-dims.x/2f64)*step.x;
    let y=(dims.y/2f64-p.y-0.5f64)*step.y;
    let z=(p.z+0.5f64-dims.z/2f64)*step.z;
    return orient(x,y,z,origin,xAxis,yAxis);
}
pub fn epsilon(radius:f64,w:f64,h:f64)->f64 {
    return r.min(0.0012f64,radius/r.max(w,h)*0.28f64);
}
pub fn focal(h:f64,tangent:f64,dist:f64)->f64 { return h/(2f64*tangent*dist); }
pub fn advance(distance:f64,sd:f64,eps:f64,stepScale:f64)->f64 {
    return distance+r.max(eps*0.3f64,r.max(sd,-sd)*stepScale);
}
pub fn rayPoint(origin:r.Point,heading:r.Point,at:f64)->r.Point {
    return r.add(origin,r.scale(heading,at));
}
pub fn ambientBin(level:f64,steps:f64)->f64 { return rounded(r.sat(level)*steps); }
pub fn sunFacing(normal:r.Point,heading:r.Point)->f64 { return r.max(0f64,r.dot(normal,heading)); }
record Lighting { heading:r.Point, facing:f64, reach:f64, }
pub fn localLight(normal:r.Point,delta:r.Point,distance:f64,eps:f64,line:Bool,emitter:r.Point,twoSided:Bool)->Lighting {
    let heading=r.scale(delta,1f64/distance);
    let incidence= -r.dot(emitter,heading);
    let orientation=if twoSided { r.max(incidence,-incidence) } else { r.max(0f64,incidence) };
    let cosine=r.dot(normal,heading);
    let facing=if line { cosine } else { cosine*orientation };
    return Lighting { heading:heading, facing:facing, reach:distance-eps*2f64, };
}
pub fn gain(facing:f64,distance:f64,radius:f64,intensity:f64)->f64 {
    let falloff=1f64-distance/radius;
    return facing*(falloff*falloff)*intensity;
}
pub fn shade(level:f64,pigment:f64,steps:f64)->f64 {
    let resolved=if steps>0f64 { rounded(r.sat(level)*steps)/steps } else { r.sat(level) };
    return rounded(255f64*r.sat(pigment*(0.23f64+resolved*1.05f64)));
}
pub fn pixel(x:f64,y:f64,w:f64,h:f64)->f64 { return (h-1f64-y)*w+x; }
pub fn cornerKey(a:f64,b:f64,c:f64,w:f64,h:f64)->f64 {
    return (c*(h+1f64)+b)*(w+1f64)+a;
}
pub fn voxel(p:r.Point,dims:r.Point,step:r.Point,origin:r.Point,xAxis:Bool,yAxis:Bool)->r.Point {
    let v=r.sub(p,r.scale(dims,0.5f64));
    let x=v.x*step.x;
    let y=v.y*step.y;
    let z=v.z*step.z;
    return orient(x,y,z,origin,xAxis,yAxis);
}
fn orient(x:f64,y:f64,z:f64,origin:r.Point,xAxis:Bool,yAxis:Bool)->r.Point {
    if xAxis { return r.add(r.point(z,y,-x),origin); }
    if yAxis { return r.add(r.point(x,z,-y),origin); }
    return r.add(r.point(x,y,z),origin);
}
pub fn ratio(a:f64,b:f64)->f64 { return a/b; }
pub fn textureV(y:f64,h:f64)->f64 { return 1f64-y/h; }
fn rounded(n:f64)->f64 {
    let integral=floor(n);
    if n-integral>=0.5f64 { return integral+1f64; }
    return integral;
}
pub fn byte(n:f64)->f64 { return rounded(n*255f64); }
pub fn boneDistance(x:f64,y:f64,u:f64,v:f64,a:f64,b:f64)->f64 {
    let dx=a-u;
    let dy=b-v;
    let d=dx*dx+dy*dy;
    let along=if d>0f64 { r.sat(((x-u)*dx+(y-v)*dy)/d) } else { 0f64 };
    let px=x-u-dx*along;
    let py=y-v-dy*along;
    return px*px+py*py;
}
pub fn influence(s:f64,d:f64)->f64 { return 1f64/(s*s+d); }
pub fn offset(t:r.Transform,p:r.Point,translation:r.Point)->r.Point {
    return r.add(translation,r.sub(p,r.place(t,p)));
}
pub fn blend(sum:r.Point,t:r.Transform,p:r.Point,weight:f64)->r.Point {
    return r.add(sum,r.scale(r.place(t,p),weight));
}
pub fn poseValid(angle:f64,x:f64,y:f64,scale:f64)->Bool {
    return within(angle,-1e6f64,1e6f64) && within(x,-1e6f64,1e6f64) && within(y,-1e6f64,1e6f64) && within(scale,0.001f64,100f64);
}
