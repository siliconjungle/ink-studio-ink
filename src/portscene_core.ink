module StudioSceneGraph;
import "rig.ink" as r;
import "geometry_mesh.ink" as mesh;
import "geometry_grid.ink" as grid;
import "noise.ink" as noise;
import "portscene_raised.ink" as predicates;

pub fn facing2(a:List<f64>,b:List<f64>,c:List<f64>)->f64 {
    return predicates.orient(a,b,c);
}
pub fn incircle(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->f64 {
    return predicates.circle(a,b,c,d);
}
pub fn mean3(a:f64,b:f64,c:f64)->f64 { return (a+b+c)/3f64; }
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
