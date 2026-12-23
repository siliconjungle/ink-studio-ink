module StudioLens;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_trig.ink" as t;
import "js_number.ink" as n;
import "js_math.ink" as numeric;

record Band {near:f64,far:f64,radius:f64,feather:f64,}
record Bands {ordered:List<Band>,overlap:Bool,}
pub fn orderBands(bands:List<Band>)->Bands {
    var out:Buffer<Band>=Buffer.empty();
    var last:f64=-1f64;
    var end:f64=-1f64;
    var overlap:Bool=false;
    for item in bands {
        var best:Band=Band{near:f64_from_bits(9218868437227405312),far:0f64,radius:0f64,feather:0f64};
        for band in bands {
            if band.near>last && band.near<best.near {best=band;}
        }
        if !is_finite(best.near) || best.near<end {overlap=true;}
        last=best.near;
        end=best.far;
        out=out.push(best);
    }
    return Bands{ordered:out.freeze(),overlap:overlap};
}
pub fn normalized(x:f64)->Bool {return x>=0f64 && x<=1f64;}
pub fn interval(a:f64,b:f64,lo:f64,hi:f64)->Bool {return a>=lo && b<=hi && a<=b;}
pub fn bound(x:f64,a:f64,b:f64)->f64 {return r.max(a,r.min(b,x));}
pub fn wrap(yaw:f64,w:f64,a:f64,b:f64)->f64 {return yaw+(bound(w,a,b)-w);}
pub fn pixels(height:f64,tangent:f64,d:f64,grid:f64)->f64 {return height/(2f64*tangent*d*grid);}
pub fn snap(axis:r.Point,anchor:r.Point,offset:f64,ppu:f64)->f64 {
    let pos=r.dot(anchor,axis)+offset;
    return offset+(n.round(pos*ppu)/ppu-pos);
}
pub fn target(at:r.Point,yaw:f64,pitch:f64,d:f64,fov:f64,u:f64,v:f64,aspect:f64)->r.Point {
    let h=d*t.tan(fov/2f64);
    let sy=t.sin(yaw);
    let cy=t.cos(yaw);
    let sp=t.sin(pitch);
    let right=r.point(cy,0f64,-sy);
    let up=r.point(-sp*sy,t.cos(pitch),-sp*cy);
    return r.add(r.add(at,r.scale(right,(0.5f64-u)*2f64*h*aspect)),r.scale(up,(v-0.5f64)*2f64*h));
}
fn unit(a:r.Point)->Bool {return m.abs(r.dot(a,a)-1f64)<1e-4f64;}
pub fn valid(a:r.Point,b:r.Point,c:r.Point)->Bool {
    return unit(a) && unit(b) && unit(c) && m.abs(r.dot(a,b))<1e-4f64 &&
        m.abs(r.dot(a,c))<1e-4f64 && m.abs(r.dot(b,c))<1e-4f64 && r.dot(r.cross(a,b),c)>0.9999f64;
}
pub fn negativeDot(a:r.Point,b:r.Point)->f64 {return -r.dot(a,b);}
pub fn move(p:r.Point,axis:r.Point,d:f64)->r.Point {return r.add(p,r.scale(axis,d));}
pub fn turn(v:r.Point,rotation:r.Point,angle:f64)->r.Point {
    let axis=if angle==0f64 {r.point(0f64,0f64,1f64)} else {m.divide(rotation,angle)};
    let c=t.cos(angle);
    let sideways=r.cross(axis,v);
    return move(r.add(r.scale(v,c),r.scale(sideways,t.sin(angle))),axis,r.dot(axis,v)*(1f64-c));
}
pub fn orbit(yaw:f64,pitch:f64,d:f64,at:r.Point)->r.Transform {
    let sy=t.sin(yaw);
    let cy=t.cos(yaw);
    let cp=t.cos(pitch);
    let sign=if cp<0f64 {-1f64} else {1f64};
    let back=r.point(cp*sy,t.sin(pitch),cp*cy);
    let right=r.point(sign*cy,0f64,-sign*sy);
    return r.Transform {axes:r.axes(right,r.cross(back,right),back),offset:move(at,back,d)};
}
pub fn frameAngle(tangent:f64)->f64 {return 2f64*t.atan(tangent);}
pub fn nearClip(d:f64)->f64 {return r.max(0.4f64,0.15f64*d);}
pub fn setback(radius:f64)->f64 {return 2f64*radius+4f64;}
pub fn viewPoint(axes:r.Matrix,p:r.Point,offset:r.Point)->r.Point {
    let q=r.add(r.apply(axes,p),offset);
    return r.point(q.x,q.y,-q.z);
}
record Pair {x:f64,y:f64,}
pub fn project(x:f64,y:f64,z:f64,w:f64,h:f64,focal:f64)->Pair {
    let k=focal/z;
    return Pair{x:w*0.5f64+x*k,y:h*0.5f64-y*k};
}
record Ray {origin:r.Point,direction:r.Point,axial:f64,}
pub fn ray(axes:r.Matrix,eye:r.Point,x:f64,y:f64,w:f64,h:f64,focal:f64,ortho:Bool)->Ray {
    let u=(x-w/2f64)/focal;
    let v=(y-h/2f64)/focal;
    let offset=r.add(r.scale(axes.x,u),r.scale(axes.y,v));
    if ortho {return Ray{origin:r.add(eye,offset),direction:r.scale(axes.z,-1f64),axial:1f64};}
    let k=1f64/numeric.hypot_all([u,v,1f64]);
    return Ray{origin:eye,direction:r.scale(r.sub(offset,axes.z),k),axial:k};
}

// Framing rectangles have exclusive far edges. Guides are pixel centered.
pub fn safe(size:f64,margin:f64)->Pair {
    let inset=floor(size*margin);
    return Pair{x:inset,y:size-inset};
}
pub fn guide(size:f64,source:f64,a:f64,b:f64)->Pair {
    let scale=size/source;
    let start=r.min(size-0.5f64,a*scale+0.5f64);
    return Pair{x:start,y:r.max(start,b*scale-0.5f64)};
}
pub fn center(size:f64)->r.Point {
    let half=size/2f64;
    return r.point(r.max(0f64,half-4f64),half,r.min(size,half+4f64));
}
pub fn third(size:f64,index:f64)->f64 {return size*(index/3f64);}
pub fn include(a:f64,b:f64,p:f64)->Pair {return Pair{x:r.min(a,p),y:r.max(b,p+1f64)};}
pub fn radius(z:f64,a:f64,b:f64,blur:f64,feather:f64)->f64 {
    if feather==0f64 {return blur;}
    return blur*bound(r.min(z-a,b-z)/feather,0f64,1f64);
}
pub fn accumulate(sum:r.Point,color:r.Point,weight:f64)->r.Point {return move(sum,color,weight);}
pub fn mean(sum:r.Point,total:f64)->r.Point {return m.divide(sum,total);}
pub fn error(color:r.Point,average:r.Point)->f64 {
    let delta=r.sub(color,average);
    return r.dot(delta,delta);
}
pub fn rounded(p:r.Point)->r.Point {return r.point(n.round(p.x),n.round(p.y),n.round(p.z));}
