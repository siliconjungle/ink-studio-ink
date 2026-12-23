module StudioSplatsFootprints;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_number.ink" as js;

record Map2 { a:f64,b:f64,c:f64,d:f64,valid:Bool, }
fn product(p:Map2,a:f64,b:f64,c:f64,d:f64)->Map2 {
    return Map2{a:p.a*a+p.b*c,b:p.a*b+p.b*d,c:p.c*a+p.d*c,d:p.c*b+p.d*d,valid:true};
}
pub fn transform(p:Map2,a:f64,b:f64,c:f64)->Map2 {
    let s=sqrt(r.max(1e-16f64,a*c-b*b));
    let den=1.1774100225154747f64*s*sqrt(r.max(1e-16f64,a+c+2f64*s));
    return product(p,(c+s)/den,-b/den,-b/den,(a+s)/den);
}
pub fn frameTransform(p:Map2,ux:f64,uy:f64,vx:f64,vy:f64)->Map2 {
    let det=ux*vy-uy*vx;
    if !is_finite(det) || m.abs(det)<1e-10f64 {
        return Map2{a:0f64,b:0f64,c:0f64,d:0f64,valid:false};
    }
    return product(p,vy/det,-vx/det,-uy/det,ux/det);
}
pub fn carry(row:r.Point,axis:r.Point,scale:f64)->f64 { return scale*r.dot(row,axis); }
fn spin(angle:f64)->r.Matrix {
    let c=m.cos(angle);
    let s=m.sin(angle);
    return r.axes(r.point(c,0f64,s),r.point(0f64,1f64,0f64),r.point(-s,0f64,c));
}
record Pose { spinning:Bool,axes:r.Matrix,skinned:Bool,useRest:Bool,scale:f64, }
fn kindOf(flags:f64)->f64 { return flags-16f64*trunc(flags/16f64); }
fn skin(k:f64)->Bool { return k==12f64 || k==13f64; }
pub fn pose(flags:f64,rest:f64,time:f64,phase:f64,speed:f64,period:f64,growth:f64)->Pose {
    let bits=js.round(flags);
    let kind=kindOf(bits);
    let spinning=kind==5f64;
    let useRest=!skin(kind) && (js.uint32(bits) & 32768)==0 && skin(kindOf(js.round(rest)));
    var scale:f64=1f64;
    if (kind==2f64 || kind==3f64) && js.truthy(period) {
        let a=time*speed/period+phase;
        scale=(if kind==3f64 { 0.6f64 } else { 1f64 })+(a-floor(a))*growth;
    }
    return Pose{spinning:spinning,axes:if spinning { spin(time*speed) } else { r.diagonal(1f64,1f64,1f64) },
                skinned:skin(kind) || useRest,useRest:useRest,scale:scale};
}
pub fn carryPair(axes:r.Matrix,u:r.Point,v:r.Point,scale:f64,rotate:Bool)->List<f64> {
    let a=r.scale(if rotate { r.apply(axes,u) } else { u },scale);
    let b=r.scale(if rotate { r.apply(axes,v) } else { v },scale);
    return [a.x,a.y,a.z,b.x,b.y,b.z];
}

// Keep the tile on the host. Only four neighboring texels cross the ABI.
record Lookup { x:f64,y:f64,outside:Bool,distance:f64, }
pub fn locate(x:f64,y:f64)->Lookup {
    let radius=r.max(m.abs(x),m.abs(y));
    return Lookup{x:r.sat(x/3f64+0.5f64)*127f64,y:r.sat(y/3f64+0.5f64)*127f64,
                  outside:radius>1.5f64,distance:radius-1f64};
}
pub fn mapped(p:Map2,x:f64,y:f64)->Lookup { return locate(p.a*x+p.b*y,p.c*x+p.d*y); }
pub fn interpolate(x:f64,y:f64,a:f64,b:f64,c:f64,d:f64)->f64 {
    let u=x-floor(x);
    let v=y-floor(y);
    return (a*(1f64-u)+b*u)*(1f64-v)+(c*(1f64-u)+d*u)*v;
}
pub fn coverage(d:f64,s:f64)->f64 {
    if s==0f64 { return if d<=0f64 { 1f64 } else { 0f64 }; }
    let t=r.sat((d+s)/(2f64*s));
    return 1f64-t*t*(3f64-2f64*t);
}

// Split the intersection at the JS array boundary. TypedArray.map rounds
// each coordinate before the next dot product in the public API.
pub fn rayTime(u:r.Point,v:r.Point,delta:r.Point,direction:r.Point)->f64 {
    let n=r.cross(u,v);
    let den=r.dot(n,direction);
    let b=r.dot(u,v);
    if m.abs(den)<1e-12f64 || r.dot(u,u)*r.dot(v,v)-b*b<=1e-20f64 { return -1f64; }
    return r.dot(n,delta)/den;
}
pub fn planeUV(u:r.Point,v:r.Point,delta:r.Point)->List<f64> {
    let a=r.dot(u,u);
    let b=r.dot(u,v);
    let c=r.dot(v,v);
    let det=a*c-b*b;
    let du=r.dot(delta,u);
    let dv=r.dot(delta,v);
    return [(c*du-b*dv)/det,(a*dv-b*du)/det];
}

record View { axes:r.Matrix,offset:r.Point,width:f64,height:f64,tangent:f64,
              near:f64,variance:f64,ortho:Bool,snap:Bool, }
record Projection { valid:Bool,x:f64,y:f64, }
fn miss()->Projection { return Projection{valid:false,x:0f64,y:0f64}; }
fn projectedAxis(axis:r.Point,z:r.Point,coordinate:f64,size:f64,f:f64,iz:f64,ortho:Bool)->r.Point {
    let bound=1.3f64*size/(2f64*f);
    let t=if ortho { 0f64 } else { r.max(-bound,r.min(bound,coordinate*iz))/iz };
    return r.add(r.scale(axis,f*iz),r.scale(z,f*t*iz*iz));
}
fn pixel(value:f64,snap:Bool)->f64 { return if snap { floor(value)+0.5f64 } else { value }; }
pub fn project(style:Map2,cov:r.Matrix,center:r.Point,origin:r.Point,direction:r.Point,
               view:View,framed:Bool,first:r.Point,second:r.Point)->Projection {
    let c=r.add(r.apply(view.axes,center),view.offset);
    let o=r.add(r.apply(view.axes,origin),view.offset);
    let d=r.apply(view.axes,direction);
    if c.z>=-view.near || m.abs(d.z)<1e-10f64 { return miss(); }
    let t=(c.z-o.z)/d.z;
    if t<0f64 { return miss(); }
    let f=view.height/(2f64*view.tangent);
    let iz=if view.ortho { 1f64 } else { -1f64/c.z };
    let u=projectedAxis(view.axes.x,view.axes.z,c.x,view.width,f,iz,view.ortho);
    let v=projectedAxis(view.axes.y,view.axes.z,c.y,view.height,f,iz,view.ortho);
    let a=r.dot(u,r.apply(cov,u))+view.variance;
    let b=r.dot(u,r.apply(cov,v));
    let h=r.dot(v,r.apply(cov,v))+view.variance;
    if a*h-b*b<=0f64 { return miss(); }
    let p=if framed { frameTransform(style,r.dot(u,first),r.dot(v,first),r.dot(u,second),r.dot(v,second)) }
          else { transform(style,a,b,h) };
    if !p.valid { return miss(); }
    let x=view.width*0.5f64+f*(o.x+t*d.x)*iz-pixel(view.width*0.5f64+f*c.x*iz,view.snap);
    let y=view.height*0.5f64+f*(o.y+t*d.y)*iz-pixel(view.height*0.5f64+f*c.y*iz,view.snap);
    return Projection{valid:true,x:p.a*x+p.b*y,y:p.c*x+p.d*y};
}
