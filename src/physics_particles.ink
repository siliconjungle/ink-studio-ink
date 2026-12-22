module StudioPhysicsParticles;
import "rig.ink" as r;
import "geometry_math.ink" as g;

fn face(i:f64,j:f64,k:f64,u:f64,v:f64)->f64 {
    return r.mix(r.mix(g.hash(i,j,k),g.hash(i+1f64,j,k),u),
        r.mix(g.hash(i,j+1f64,k),g.hash(i+1f64,j+1f64,k),u),v);
}
pub fn noise3(x:f64,y:f64,z:f64)->f64 {
    let i=floor(x);
    let j=floor(y);
    let k=floor(z);
    let u=r.smooth(x-i);
    let v=r.smooth(y-j);
    return r.mix(face(i,j,k,u,v),face(i,j,k+1f64,u,v),r.smooth(z-k));
}
pub fn curl_value(first:r.Point,second:r.Point,third:r.Point,speed:f64)->r.Point {
    return r.scale(r.point(third.y-second.z,first.z-third.x,second.x-first.y),speed/0.2f64);
}
pub fn curl(x0:f64,y0:f64,z0:f64,t:f64,scale:f64,speed:f64)->r.Point {
    let x=x0*scale;
    let y=y0*scale;
    let z=z0*scale+t*0.13f64;
    let a=x+5f64;
    let b=y+17f64;
    let c=z+31f64;
    let e=0.1f64;
    let first=r.point(0f64,noise3(a,y+e,z)-noise3(a,y-e,z),noise3(a,y,z+e)-noise3(a,y,z-e));
    let second=r.point(noise3(x+e,b,z)-noise3(x-e,b,z),0f64,noise3(x,b,z+e)-noise3(x,b,z-e));
    let third=r.point(noise3(x+e,y,c)-noise3(x-e,y,c),noise3(x,y+e,c)-noise3(x,y-e,c),0f64);
    return curl_value(first,second,third,speed);
}
pub fn vortex(p:r.Point,center:r.Point,axis:r.Point,strength:f64,radius:f64)->r.Point {
    let v=r.sub(p,center);
    let q=g.mad(v,axis,-r.dot(v,axis));
    let d=g.len(q);
    let k=(strength*r.exp_negative(-d/radius))/(d+0.2f64);
    return r.sub(r.scale(r.cross(axis,q),k),r.scale(r.scale(q,0.3f64),k));
}
pub fn sink(p:r.Point,center:r.Point,strength:f64)->r.Point {
    let v=r.sub(center,p);
    return r.scale(g.divide(v,g.len(v)+0.3f64),strength);
}
pub fn around(flow:r.Point,gradient:r.Point,d:f64,margin:f64)->r.Point {
    let n=g.norm(gradient,r.point(0f64,1f64,0f64));
    let into=r.dot(flow,n);
    let k=1f64-r.sat(d/margin);
    let v=if into<0f64 { r.sub(flow,r.scale(r.scale(n,into),k)) } else { flow };
    return if d<0.05f64 {g.mad(v,n,1.5f64)} else {v};
}
pub fn ball(angle:f64,y:f64,speed:f64)->r.Point {
    let radius=sqrt(1f64-y*y);
    return r.scale(r.point(g.cos(angle)*radius,y,g.sin(angle)*radius),speed);
}
pub fn radial(angle:f64,speed:f64,y:f64)->r.Point {
    return r.point(g.cos(angle)*speed,y,g.sin(angle)*speed);
}
pub fn falling(v:r.Point,gravity:f64,h:f64)->r.Point {return r.point(v.x,v.y-gravity*h,v.z);}
pub fn velocity(v:r.Point,w:r.Point,ride:f64,drag:f64,h:f64)->r.Point {
    let q=if ride==0f64 {v} else {g.lerp(v,w,r.min(1f64,ride*h*6f64))};
    return r.scale(q,r.max(0f64,1f64-drag*h));
}
record Floor {hit:Bool,hide:Bool,y:f64,v:r.Point,}
pub fn land(y:f64,v:r.Point,floor:f64,bounce:f64)->Floor {
    return Floor{hit:y<floor,hide:y<floor && bounce<0f64,y:r.max(floor,y),
        v:r.point(v.x*0.6f64,-v.y*bounce,v.z*0.6f64)};
}
record Mark {size:f64,slot:f64,axis:r.Point,span:f64,}
pub fn mark(u:f64,size:f64,grow:f64,fade:f64,colors:u32,v:r.Point,streak:f64)->Mark {
    let scale=if fade>0f64 && u>1f64-fade {(1f64-u)/fade} else {1f64};
    let width=size*(1f64+grow*u)*scale;
    let n=f64_from_u32(colors);
    let speed=g.len(v);
    let axis=if speed>0.001f64 {r.scale(v,1f64/speed)} else {r.point(0f64,1f64,0f64)};
    return Mark{size:width,slot:r.min(n-1f64,floor(u*n)),axis:axis,span:width+speed*streak};
}

// Descending intersections only. A particle that reaches a receiver on
// its exact expiry tick is gone before the impact is observable.
pub fn crossing(from:f64,to:f64,level:f64,radius:f64)->f64 {
    if from<=to {return -1f64;}
    let at=(from-(level+radius))/(from-to);
    return if at>=0f64 && at<=1f64 {at} else {-1f64};
}
pub fn landing(gap:f64,vy:f64,gravity:f64,life:f64)->f64 {
    if gap==0f64 && vy==0f64 && gravity>0f64 {return 0f64;}
    let disc=vy*vy+2f64*gravity*gap;
    if disc<=0f64 {return -1f64;}
    let speed=sqrt(disc);
    let at=if vy<0f64 {2f64*gap/(speed-vy)} else {if gravity>0f64 {(vy+speed)/gravity} else {-1f64}};
    return if at>=0f64 && at<life {at} else {-1f64};
}
pub fn trajectory(p:r.Point,v:r.Point,gravity:f64,age:f64)->r.Point {
    let q=g.mad(p,v,age);
    return r.point(q.x,q.y-0.5f64*gravity*age*age,q.z);
}
