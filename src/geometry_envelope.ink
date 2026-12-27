module StudioGeometryEnvelope;
import "rig.ink" as r;

// Static Y-up indexed mesh. Only the upward winding can support a point.
// Keep the triangle projection once for many local-space queries, including
// casts through cavities with more than one floor above the same (x,z).
record Face {
    a:r.Point, b:r.Point, c:r.Point,
    left:f64,right:f64,near:f64,far:f64,
    bx:f64,bz:f64,cx:f64,cz:f64,area:f64,
}
record Envelope {faces:List<Face>,}
fn low(a:f64,b:f64,c:f64)->f64 {return if a<b {if a<c {a} else {c}} else {if b<c {b} else {c}};}
fn high(a:f64,b:f64,c:f64)->f64 {return -low(-a,-b,-c);}

pub fn build(vertices:List<r.Point>,indices:List<u32>,epsilon:f64)->Envelope {
    var rows:Buffer<Face>=Buffer.empty();
    let size=length(vertices);
    var ia:u32=size;var ib:u32=size;var corner:u32=0;
    for ic in indices {
        if corner==0 {ia=ic;}
        if corner==1 {ib=ic;}
        if corner==2 && ia<size && ib<size && ic<size {
            let a=vertices.at_or(ia,r.zero());
            let b=vertices.at_or(ib,r.zero());
            let c=vertices.at_or(ic,r.zero());
            let bx=b.x-a.x;let bz=b.z-a.z;
            let cx=c.x-a.x;let cz=c.z-a.z;
            let area=bx*cz-bz*cx;
            if area<0f64 && area< -epsilon {
                rows=rows.push(Face{a:a,b:b,c:c,area:area,bx:bx,bz:bz,cx:cx,cz:cz,
                    left:low(a.x,b.x,c.x),right:high(a.x,b.x,c.x),
                    near:low(a.z,b.z,c.z),far:high(a.z,b.z,c.z)});
            }
        }
        corner=if corner==2 {0} else {corner+1};
    }
    return Envelope{faces:rows.freeze()};
}

pub fn height(field:Envelope,x:f64,z:f64)->Option<f64> {
    var best:f64=0f64;
    var found:Bool=false;
    for f in field.faces {
        if x>=f.left && x<=f.right && z>=f.near && z<=f.far {
            let u=((x-f.a.x)*f.cz-(z-f.a.z)*f.cx)/f.area;
            let v=((z-f.a.z)*f.bx-(x-f.a.x)*f.bz)/f.area;
            if u>=0f64 && v>=0f64 && u+v<=1f64 {
                let h=f.a.y*(1f64-u-v)+f.b.y*u+f.c.y*v;
                if !found || h>best {best=h;found=true;}
            }
        }
    }
    if found {return Some(best);}
    return None;
}
