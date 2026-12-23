module StudioTransport;
import "js_math.ink" as m;

record Conductance {a:u32,b:u32,value:f64,}
record Capacity {minCapacity:f64,maxCapacity:f64,growth:f64,loss:f64,scale:f64,}
record Trial {value:f64,useX:Bool,}
record Triangle {a:List<f64>,b:List<f64>,c:List<f64>,bx:f64,by:f64,cx:f64,cy:f64,area:f64,shift:f64,}
record Scan {width:u32,first:u32,end:u32,w:f64,h:f64,}
record Pixel {p:u32,z:f64,u:f64,v:f64,texel:f64,}
record Weights {r:f64,s:f64,t:f64,}

fn barycentric(tri:Triangle,x:u32,y:u32)->Weights {
    let dx=f64_from_u32(x)+0.5f64-tri.a.at_or(0,0f64);
    let dy=f64_from_u32(y)+0.5f64-tri.a.at_or(1,0f64);
    let s=(dx*tri.cy-dy*tri.cx)/tri.area;
    let t=(tri.bx*dy-tri.by*dx)/tri.area;
    return Weights{r:1f64-s-t,s:s,t:t};
}
fn interpolate(tri:Triangle,w:Weights,i:u32)->f64 {
    return w.r*tri.a.at_or(i,0f64)+w.s*tri.b.at_or(i,0f64)+w.t*tri.c.at_or(i,0f64);
}
fn pixel(tri:Triangle,scan:Scan,w:Weights,p:u32,z:f64)->Pixel {
    let u=m.max(0f64,m.min(1f64,z*interpolate(tri,w,3)));
    let v=z*interpolate(tri,w,4)-tri.shift;
    let tx=m.min(scan.w-1f64,floor(u*scan.w));
    let ty=m.min(scan.h-1f64,floor((v-floor(v))*scan.h));
    return Pixel{p:p,z:z,u:u,v:v,texel:(ty*scan.w+tx)*4f64};
}
pub fn scanline(tri:Triangle,scan:Scan,y:u32)->List<Pixel> {
    var out:Buffer<Pixel>=Buffer.empty();
    var x:u32=scan.first;
    for tick in buffer_fill(scan.end-scan.first,0).freeze() {
        let w=barycentric(tri,x,y);
        if w.r>=-0.000000001f64 && w.s>=-0.000000001f64 && w.t>=-0.000000001f64 {
            let z=1f64/interpolate(tri,w,2);
            if z>0f64 {out=out.push(pixel(tri,scan,w,y*scan.width+x,z));}
        }
        x=x+1;
    }
    return out.freeze();
}
pub fn spriteRow(scan:Scan,row:u32,left:f64,top:f64,w:f64,h:f64)->List<Pixel> {
    var out:Buffer<Pixel>=Buffer.empty();
    var x:u32=scan.first;
    let v=(f64_from_u32(row)+0.5f64-top)/h;
    for tick in buffer_fill(scan.end-scan.first,0).freeze() {
        let u=(f64_from_u32(x)+0.5f64-left)/w;
        let texel=(floor(v*scan.h)*scan.w+floor(u*scan.w))*4f64;
        out=out.push(Pixel{p:row*scan.width+x,z:0f64,u:u,v:v,texel:texel});
        x=x+1;
    }
    return out.freeze();
}

pub fn laplacian(edges:List<Conductance>,input:List<f64>)->List<f64> {
    var out:Buffer<f64>=buffer_fill(length(input),0f64);
    for edge in edges {
        let flow=edge.value*(input.at_or(edge.a,0f64)-input.at_or(edge.b,0f64));
        let a=out.at_or(edge.a,0f64)+flow;
        let b=out.at_or(edge.b,0f64)-flow;
        out=out.set(edge.a,a);
        out=out.set(edge.b,b);
    }
    return out.freeze();
}
fn adapt(old:f64,p:Capacity,flow:f64,exponent:f64,dt:f64)->f64 {
    let use=m.pow(m.min(1f64,m.abs(flow)/p.scale),exponent);
    let strengthening=p.growth*use;
    let speed=strengthening+p.loss;
    if speed==0f64 {return old;}
    let target=p.minCapacity+(p.maxCapacity-p.minCapacity)*(strengthening/speed);
    let value=old+(target-old)*(0f64-m.expm1((0f64-speed)*dt));
    return m.min(p.maxCapacity,m.max(p.minCapacity,value));
}
pub fn capacities(edges:List<Capacity>,old:List<f64>,flow:List<f64>,exponent:f64,dt:f64)->List<f64> {
    return edges.map_indexed(fn(i)=>fn(e)=>adapt(old.at_or(i,0f64),e,flow.at_or(i,0f64),exponent,dt));
}

// Upwind solution of the two-axis Eikonal stencil. When either neighbor is
// unavailable, the one-sided solution and its predecessor remain unchanged.
pub fn update(u:f64,v:f64,dx:f64,dz:f64,speed:f64,coupled:Bool)->Trial {
    let left=u+dx/speed;
    let right=v+dz/speed;
    let value=m.min(left,right);
    let wx=1f64/(dx*dx);
    let wz=1f64/(dz*dz);
    let weights=wx+wz;
    let diff=u-v;
    let half=wx*wz/weights*diff*diff;
    let slowness=1f64/speed;
    let room=slowness*slowness-half;
    if coupled && room>=0f64 {
        let trial=m.min(u,v)+(if diff>0f64 {wx} else {wz})*m.abs(diff)/weights+sqrt(room/weights);
        if trial>=m.max(u,v) {return Trial{value:m.min(value,trial),useX:u<=v};}
    }
    return Trial{value:value,useX:left<=right};
}
fn lerp(a:List<f64>,b:List<f64>,t:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+(b.at_or(i,x)-x)*t);
}
pub fn samples(a:List<f64>,b:List<f64>,n:u32)->List<List<f64>> {
    return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>lerp(a,b,f64_from_u32(i)/f64_from_u32(n)));
}
pub fn inside(rings:List<List<List<f64>>>,x:f64,y:f64)->Bool {
    var odd:Bool=false;
    for ring in rings {
        var i:u32=0;
        for a in ring {
            i=rem_or(i+1,length(ring),0);
            let b=ring.at_or(i,a);
            let ax=a.at_or(0,0f64);
            let ay=a.at_or(1,0f64);
            let bx=b.at_or(0,0f64);
            let by=b.at_or(1,0f64);
            if (ay>y)!=(by>y) && x<ax+(y-ay)*(bx-ax)/(by-ay) {odd=!odd;}
        }
    }
    return odd;
}
