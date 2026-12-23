module StudioSceneGraph;
import "rig.ink" as r;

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
pub fn attempts(limit:f64,amount:f64,count:f64)->f64 { return r.min(limit,-floor(-(amount*count))); }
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
