module Studio.RenderShadowVolume;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_math.ink" as math;

// Each row is one world-space axis. Upload right, up and light as three
// columns when the shader uses transpose(matrix) * (point - center).
record Basis { valid:Bool, right:r.Point, up:r.Point, light:r.Point, }
record Volume { center:r.Point, extent:f64, basis:Basis, }
record Box { valid:Bool, first:u32, count:u32, center:r.Point, radius:r.Point, }
record Bounds { lo:r.Point, hi:r.Point, }

pub fn absent()->Basis {
    return Basis{valid:false,right:r.zero(),up:r.zero(),light:r.zero()};
}
pub fn axes(direction:r.Point)->Basis {
    if !(direction.y>0f64 && is_finite(direction.x) && is_finite(direction.y) && is_finite(direction.z)) {
        return absent();
    }
    let light=g.divide(direction,g.len(direction));
    let pole=if g.abs(light.y)<0.99f64 {r.point(0f64,1f64,0f64)} else {r.point(0f64,0f64,-1f64)};
    let horizontal=r.cross(pole,light);
    let right=g.divide(horizontal,g.len(horizontal));
    return Basis{valid:true,right:right,up:r.cross(light,right),light:light};
}
fn drift(a:r.Point,b:r.Point)->f64 {
    let d=r.sub(a,b);
    return 3f64*r.dot(d,d);
}
pub fn withinTexel(previous:Basis,proposed:Basis,size:u32,tolerance:f64)->Bool {
    if !previous.valid || !proposed.valid || !(tolerance>0f64) {return false;}
    let limit=2f64*tolerance/f64_from_u32(size);
    let bound=limit*limit;
    return drift(proposed.right,previous.right)<=bound && drift(proposed.up,previous.up)<=bound &&
        drift(proposed.light,previous.light)<=bound;
}
fn snap(center:r.Point,axis:r.Point,texel:f64)->r.Point {
    let projected=r.dot(center,axis);
    let x=projected/texel;
    let low=floor(x);
    let nearest=if x-low>=0.5f64 {low+1f64} else {low};
    return r.scale(axis,nearest*texel-projected);
}
// Pass the last rendered basis, never a discarded proposal.
pub fn volume(center:r.Point,extent:f64,previous:Basis,proposed:Basis,size:u32,tolerance:f64,stable:Bool)->Volume {
    let b=if withinTexel(previous,proposed,size,tolerance) {previous} else {proposed};
    let texel=2f64*extent/f64_from_u32(size);
    let origin=if stable {r.add(r.add(center,snap(center,b.right,texel)),snap(center,b.up,texel))} else {center};
    return Volume{center:origin,extent:extent,basis:b};
}
pub fn project(v:Volume,p:r.Point)->r.Point {
    let b=v.basis;
    return g.divide(r.apply(r.axes(b.right,b.up,b.light),r.sub(p,v.center)),v.extent);
}

fn expand(box:Bounds,data:List<f64>,i:u32)->Bounds {
    let x=data.at_or(i,0f64);
    let y=data.at_or(i+1,0f64);
    let z=data.at_or(i+2,0f64);
    return Bounds{lo:r.point(math.min(box.lo.x,x),math.min(box.lo.y,y),math.min(box.lo.z,z)),
        hi:r.point(math.max(box.hi.x,x),math.max(box.hi.y,y),math.max(box.hi.z,z))};
}
// offset and end index scalar components. first and count are draw units.
pub fn envelope(points:List<f64>,offset:u32,end:u32,stride:u32,first:u32,count:u32,pad:f64)->Box {
    let invalid=Box{valid:false,first:first,count:count,center:r.zero(),radius:r.zero()};
    if stride<3 || end>length(points) || end<=offset || !is_finite(pad) || pad<0f64 {return invalid;}
    let n=g.unsigned(floor(f64_from_u32(end-offset)/f64_from_u32(stride)));
    if n*stride!=end-offset {return invalid;}
    let p=r.point(points.at_or(offset,0f64),points.at_or(offset+1,0f64),points.at_or(offset+2,0f64));
    let bounds=repeat_until(n,Bounds{lo:p,hi:p},fn(b)=>false,fn(j)=>fn(b)=>expand(b,points,offset+stride*j));
    return Box{valid:true,first:first,count:count,center:r.scale(r.add(bounds.lo,bounds.hi),0.5f64),
        radius:r.add(r.scale(r.sub(bounds.hi,bounds.lo),0.5f64),r.point(pad,pad,pad))};
}
fn inside(axis:r.Point,d:r.Point,radius:r.Point,extent:f64)->Bool {
    let reach=r.dot(r.point(g.abs(axis.x),g.abs(axis.y),g.abs(axis.z)),radius);
    // JS rejects only a proven separation. A nonfinite source vertex
    // leaves this axis inconclusive, just like the original Math.min/max.
    return !(g.abs(r.dot(axis,d))>extent+reach+0.002f64);
}
pub fn inLight(box:Box,v:Volume)->Bool {
    if !box.valid {return false;}
    if !v.basis.valid {return true;}
    let d=r.sub(box.center,v.center);
    return inside(v.basis.right,d,box.radius,v.extent) && inside(v.basis.up,d,box.radius,v.extent) &&
        inside(v.basis.light,d,box.radius,v.extent);
}
// modes parallel boxes: negative disables, one forces, missing means automatic.
// Result is the flat first,count stream, preserving input draw order.
pub fn runs(boxes:List<Box>,v:Volume,modes:List<f64>)->List<u32> {
    var spans:Buffer<u32>=Buffer.empty();
    var used:u32=0;
    var i:u32=0;
    for box in boxes {
        let mode=modes.at_or(i,0f64);
        if box.valid && !(mode<0f64) && (mode==1f64 || inLight(box,v)) {
            if used>=2 && spans.at_or(used-2,0)+spans.at_or(used-1,0)==box.first {
                let combined=spans.at_or(used-1,0)+box.count;
                spans=spans.set(used-1,combined);
            } else {
                spans=spans.push(box.first).push(box.count);
                used=used+2;
            }
        }
        i=i+1;
    }
    return spans.freeze();
}

record Grid { width:u32, height:u32, }
record Filter { strength:f64, radius:f64, bias:f64, sx:f64, sy:f64, }
// The ordinary depth receiver uses the source constant (0.065 by
// default), independently of the clean two-caster receiver bias.
pub fn receiver(strength:f64,radius:f64,bias:Option<f64>)->Result<Filter,String> {
    let b=bias.fold(fn(v)=>v,fn(u)=>0.065f64);
    if !is_finite(b) || b<0f64 {return Err("Invalid directional shadow bias");}
    return Ok(Filter{strength:strength,radius:radius,bias:b,sx:0f64,sy:0f64});
}
pub fn slope(f:Filter,basis:Basis,n:r.Point)->Filter {
    let z=r.dot(basis.light,n);
    let sign=if z==0f64 {0f64} else {choose(z>0f64,1f64,-1f64)};
    let k=sign/r.max(0.2f64,g.abs(z));
    return Filter{..f,sx:r.dot(basis.right,n)*k,sy:r.dot(basis.up,n)*k};
}
record Plane { y:f64, tolerance:f64, left:f64, nearZ:f64, right:f64, farZ:f64, }
record Pixel { x:f64,y:f64,u:f64,v:f64,depth:f64, }
fn axis(x:f64,n:u32)->f64 {return g.clamp(floor(x),0f64,f64_from_u32(n)-1f64);}
fn index(grid:Grid,x:f64,y:f64)->u32 {
    return g.unsigned(axis(y,grid.height))*grid.width+g.unsigned(axis(x,grid.width));
}
fn edge(q:r.Point)->f64 {return r.max(g.abs(q.x),r.max(g.abs(q.y),g.abs(q.z)));}
fn pixel(q:r.Point,extent:f64,grid:Grid,bias:f64)->Pixel {
    let u=0.5f64*q.x+0.5f64;
    let v=0.5f64*q.y+0.5f64;
    return Pixel{u:u,v:v,x:u*f64_from_u32(grid.width)-0.5f64,
        y:v*f64_from_u32(grid.height)-0.5f64,
        depth:0.5f64-0.5f64*q.z-bias/(2f64*extent)};
}
fn tap(data:List<f64>,grid:Grid,p:Pixel,f:Filter,dx:f64,dy:f64)->f64 {
    let w=f64_from_u32(grid.width);
    let h=f64_from_u32(grid.height);
    let u=p.u;
    let v=p.v;
    let x=axis((u+dx/w)*w,grid.width);
    let y=axis((v+dy/h)*h,grid.height);
    let delta=f.sx*((x+0.5f64)/w-u)+f.sy*((y+0.5f64)/h-v);
    return if p.depth+delta>data.at_or(index(grid,x,y),1f64) {1f64} else {0f64};
}
// Normalized row-major depths. q is the result of project(). Use bias
// 0.065 for the standard receiver; slope is depth per unit UV.
pub fn filtered(data:List<f64>,grid:Grid,q:r.Point,extent:f64,f:Filter)->f64 {
    if f.strength<=0f64 || edge(q)>=1f64 {return 1f64;}
    let p=pixel(q,extent,grid,f.bias);
    if f.radius<=0f64 {
        let z=data.at_or(index(grid,p.x+0.5f64,p.y+0.5f64),1f64);
        return if p.depth>z {1f64-f.strength} else {1f64};
    }
    let n=tap(data,grid,p,f,0f64,0f64)+tap(data,grid,p,f,f.radius,0f64)+tap(data,grid,p,f,-f.radius,0f64)
        +tap(data,grid,p,f,0f64,f.radius)+tap(data,grid,p,f,0f64,-f.radius);
    return 1f64-f.strength*0.2f64*n;
}
pub fn surface(data:List<f64>,grid:Grid,v:Volume,p:r.Point,f:Filter,plane:Plane)->f64 {
    let active=plane.tolerance>0f64;
    if active && (g.abs(p.y-plane.y)>plane.tolerance || p.x<plane.left || p.z<plane.nearZ ||
        p.x>plane.right || p.z>plane.farZ) {return 1f64;}
    let point=if active {r.point(p.x,plane.y,p.z)} else {p};
    return filtered(data,grid,project(v,point),v.extent,Filter{..f,sx:0f64,sy:0f64});
}

fn encode(depth:f64)->u32 {return g.unsigned(floor(4095f64*depth+0.5f64));}
// Little-endian RGBA8: high bytes, shared low nibbles, front owner.
pub fn pack(front:f64,second:f64,owner:u32,nearest:f64)->u32 {
    let a=encode(front);
    let b=encode(if owner==0 {nearest} else {second});
    return wrapping_shr(a,4) | wrapping_shl(wrapping_shr(b,4),8) | wrapping_shl(a & 15,20) |
        wrapping_shl(b & 15,16) | wrapping_shl(owner,24);
}
pub fn packCell(front:List<f64>,second:f64,owner:u32,grid:Grid,x:u32,y:u32)->u32 {
    var nearest:f64=1f64;
    if owner==0 {
        for j in 0..5 {
            for i in 0..5 {
                let k=index(grid,f64_from_u32(x)+f64_from_u32(i)-2f64,f64_from_u32(y)+f64_from_u32(j)-2f64);
                nearest=r.min(nearest,front.at_or(k,1f64));
            }
        }
    }
    return pack(front.at_or(y*grid.width+x,1f64),second,owner,nearest);
}
fn back(word:u32)->f64 {
    return f64_from_u32((wrapping_shr(word,8) & 255)*16+(wrapping_shr(word,16) & 15))/4095f64;
}
pub fn foreignDepth(word:u32,owner:u32)->f64 {
    if owner!=0 && owner==wrapping_shr(word,24) {return back(word);}
    return f64_from_u32((word & 255)*16+(wrapping_shr(word,20) & 15))/4095f64;
}
fn smooth(x:f64)->f64 {
    let t=r.sat(x);
    return t*t*(3f64-2f64*t);
}
fn foreignTap(data:List<u32>,grid:Grid,x:f64,y:f64,threshold:f64,owner:u32,extent:f64)->f64 {
    let d=foreignDepth(data.at_or(index(grid,x,y),16777215),owner);
    return smooth((threshold-d)/(0.022f64/extent));
}
fn narrow(data:List<u32>,grid:Grid,p:Pixel,owner:u32,extent:f64,radius:f64)->f64 {
    let x=floor(p.x);
    let y=floor(p.y);
    let a=foreignTap(data,grid,x,y,p.depth,owner,extent);
    let b=foreignTap(data,grid,x+1f64,y,p.depth,owner,extent);
    let c=foreignTap(data,grid,x,y+1f64,p.depth,owner,extent);
    let d=foreignTap(data,grid,x+1f64,y+1f64,p.depth,owner,extent);
    let shade=r.mix(r.mix(a,b,p.x-x),r.mix(c,d,p.x-x),p.y-y);
    if radius<=1f64 {return shade;}
    let k=floor(radius+0.5f64);
    let u=floor(p.x+0.5f64);
    let v=floor(p.y+0.5f64);
    let total=foreignTap(data,grid,u+k,v,p.depth,owner,extent)+foreignTap(data,grid,u-k,v,p.depth,owner,extent)
        +foreignTap(data,grid,u,v+k,p.depth,owner,extent)+foreignTap(data,grid,u,v-k,p.depth,owner,extent);
    return r.mix(shade,0.25f64*total,0.37f64);
}
fn tent(data:List<u32>,grid:Grid,p:Pixel,owner:u32,extent:f64,f:Filter)->f64 {
    let radius=g.clamp(f.radius+0.35f64,1.5f64,2.7f64);
    let sx=f.sx/f64_from_u32(grid.width);
    let sy=f.sy/f64_from_u32(grid.height);
    var total:f64=0f64;
    var weight:f64=0f64;
    for j in 0..5 {
        let y=axis(floor(p.y+0.5f64)+f64_from_u32(j)-2f64,grid.height);
        let dy=y-p.y;
        let wy=r.max(0f64,1f64-g.abs(dy)/radius);
        for i in 0..5 {
            let x=axis(floor(p.x+0.5f64)+f64_from_u32(i)-2f64,grid.width);
            let dx=x-p.x;
            let w=wy*r.max(0f64,1f64-g.abs(dx)/radius);
            total=total+w*foreignTap(data,grid,x,y,p.depth+sy*dy+dx*sx,owner,extent);
            weight=weight+w;
        }
    }
    return total/r.max(weight,0.0001f64);
}
pub fn clean(data:List<u32>,grid:Grid,q:r.Point,extent:f64,f:Filter,owner:u32,wide:Bool)->f64 {
    let boundary=edge(q);
    if boundary>=1f64 {return 1f64;}
    let p=pixel(q,extent,grid,f.bias);
    let word=data.at_or(index(grid,p.x+0.5f64,p.y+0.5f64),16777215);
    if wrapping_shr(word,24)==0 && (wide || f.radius<2.5f64) {
        let limit=g.abs(f.sx)*2.5f64/f64_from_u32(grid.width)+g.abs(f.sy)*2.5f64/f64_from_u32(grid.height);
        if p.depth+limit+0.000002f64<back(word) {return 1f64;}
    }
    let fade=1f64-smooth((boundary-0.88f64)/0.12f64);
    let shade=if wide {tent(data,grid,p,owner,extent,f)} else {narrow(data,grid,p,owner,extent,f.radius)};
    return 1f64-f.strength*fade*shade;
}

// Resource-free shader library. The importing pass owns its depth texture
// or storage buffer. Texel coordinates use the same row order as q.xy.
graphics {
    fn shadowSpace(p:Vec3<f32>,centerExtent:Vec4<f32>,right:Vec3<f32>,up:Vec3<f32>,light:Vec3<f32>)->Vec3<f32> {
        let d=p-centerExtent.xyz;
        return Vec3<f32>(dot(right,d),dot(up,d),dot(light,d))/centerExtent.w;
    }
    // WebGPU clip depth is [0,1]. Flip Y when rendering to a top-origin map.
    fn shadowClip(q:Vec3<f32>)->Vec4<f32> {
        return Vec4<f32>(q.x,-q.y,0.5-0.5*q.z,1.0);
    }
    fn shadowSurface(p:Vec3<f32>,bounds:Vec4<f32>,plane:Vec2<f32>)->Vec4<f32> {
        if plane.y<=0.0 {return Vec4<f32>(p,1.0);}
        if abs(p.y-plane.x)>plane.y || p.x<bounds.x || p.z<bounds.y || p.x>bounds.z || p.z>bounds.w {
            return Vec4<f32>(p,0.0);
        }
        return Vec4<f32>(p.x,plane.x,p.z,1.0);
    }
    fn shadowReceiver(q:Vec3<f32>,extent:f32,bias:f32)->Vec4<f32> {
        let edge=max(max(abs(q.x),abs(q.y)),abs(q.z));
        return Vec4<f32>(q.x*0.5+0.5,q.y*0.5+0.5,0.5-0.5*q.z-bias/(2.0*extent),edge);
    }
    fn shadowCell(receiver:Vec4<f32>,grid:Vec2<f32>,offset:Vec2<f32>)->Vec2<f32> {
        let cell=floor((receiver.xy+offset/grid)*grid);
        return clamp(cell,Vec2<f32>(0.0,0.0),grid-Vec2<f32>(1.0,1.0));
    }
    fn shadowIndex(cell:Vec2<f32>,grid:Vec2<f32>)->u32 {
        return u32(cell.y)*u32(grid.x)+u32(cell.x);
    }
    fn shadowTap(receiver:Vec4<f32>,cell:Vec2<f32>,grid:Vec2<f32>,slope:Vec2<f32>,depth:f32)->f32 {
        let delta=(cell+Vec2<f32>(0.5,0.5))/grid-receiver.xy;
        if receiver.z+dot(slope,delta)>depth {return 1.0;}
        return 0.0;
    }
    // depths = +X, -X, +Y, -Y around the nearest sample.
    fn shadowTransmission(receiver:Vec4<f32>,grid:Vec2<f32>,slope:Vec2<f32>,radius:f32,strength:f32,
        centerDepth:f32,depths:Vec4<f32>)->f32 {
        if receiver.w>=1.0 || strength<=0.0 {return 1.0;}
        if radius<=0.0 {
            if receiver.z>centerDepth {return 1.0-strength;}
            return 1.0;
        }
        let c=shadowCell(receiver,grid,Vec2<f32>(0.0,0.0));
        let a=shadowCell(receiver,grid,Vec2<f32>(radius,0.0));
        let b=shadowCell(receiver,grid,Vec2<f32>(-radius,0.0));
        let d=shadowCell(receiver,grid,Vec2<f32>(0.0,radius));
        let e=shadowCell(receiver,grid,Vec2<f32>(0.0,-radius));
        let hits=shadowTap(receiver,c,grid,slope,centerDepth)+shadowTap(receiver,a,grid,slope,depths.x)
            +shadowTap(receiver,b,grid,slope,depths.y)+shadowTap(receiver,d,grid,slope,depths.z)
            +shadowTap(receiver,e,grid,slope,depths.w);
        return 1.0-strength*0.2*hits;
    }
    // Ordinary single-caster depth texture. The slope is a derivative
    // per UV unit, applied to the clamped cell center even at the border.
    fn shadowSlope(normal:Vec3<f32>,right:Vec3<f32>,up:Vec3<f32>,light:Vec3<f32>)->Vec2<f32> {
        let z=dot(light,normal);
        return Vec2<f32>(dot(right,normal),dot(up,normal))*sign(z)/max(0.20,abs(z));
    }
    fn shadowMapTap(map:Texture2D<f32>,rcv:Vec4<f32>,grid:Vec2<f32>,slope:Vec2<f32>,delta:Vec2<f32>)->f32 {
        let cell=shadowCell(rcv,grid,delta);
        return shadowTap(rcv,cell,grid,slope,textureLoad(map,Vec2<i32>(cell),0).x);
    }
    fn shadowFilteredTransmission(map:Texture2D<f32>,q:Vec3<f32>,slope:Vec2<f32>,
        extent:f32,bias:f32,radius:f32,strength:f32)->f32 {
        let rcv=shadowReceiver(q,extent,bias);
        if rcv.w>=1.0 || strength<=0.0 {return 1.0;}
        let grid=Vec2<f32>(textureDimensions(map));
        if radius<=0.0 {
            let cell=shadowCell(rcv,grid,Vec2<f32>(0.0));
            return select(1.0,1.0-strength,rcv.z>textureLoad(map,Vec2<i32>(cell),0).x);
        }
        let delta=Vec2<f32>(radius,0.0);
        let hits=shadowMapTap(map,rcv,grid,slope,Vec2<f32>(0.0))
            +shadowMapTap(map,rcv,grid,slope,delta)+shadowMapTap(map,rcv,grid,slope,-delta)
            +shadowMapTap(map,rcv,grid,slope,delta.yx)+shadowMapTap(map,rcv,grid,slope,-delta.yx);
        return 1.0-strength*0.2*hits;
    }
    fn shadowSurfaceTransmission(map:Texture2D<f32>,p:Vec3<f32>,bounds:Vec4<f32>,plane:Vec2<f32>,
        centerExtent:Vec4<f32>,right:Vec3<f32>,up:Vec3<f32>,light:Vec3<f32>,bias:f32,radius:f32,strength:f32)->f32 {
        if strength<=0.0 {return 1.0;}
        let adjusted=shadowSurface(p,bounds,plane);
        if adjusted.w==0.0 {return 1.0;}
        let q=shadowSpace(adjusted.xyz,centerExtent,right,up,light);
        return shadowFilteredTransmission(map,q,Vec2<f32>(0.0),centerExtent.w,bias,radius,strength);
    }
    // R32Uint stores both 12-bit depths contiguously. Keep the byte
    // adapter for RGBA8 textures shared with the original Studio API.
    fn shadowPair(front:f32,second:f32,owner:u32,nearest:f32)->u32 {
        let a=u32(front*4095.0+0.5);
        var b=u32(second*4095.0+0.5);
        if owner==0u {b=u32(nearest*4095.0+0.5);}
        return a|(b<<12u)|(owner<<24u);
    }
    fn shadowPairBytes(pair:u32)->u32 {
        let a=pair&4095u;
        let b=(pair>>12u)&4095u;
        return (a>>4u)|((b>>4u)<<8u)|((a&15u)<<20u)|((b&15u)<<16u)|(pair&0xff000000u);
    }
    fn shadowBytePair(word:u32)->u32 {
        let a=(word&255u)*16u+((word>>20u)&15u);
        let b=((word>>8u)&255u)*16u+((word>>16u)&15u);
        return a|(b<<12u)|(word&0xff000000u);
    }
    fn shadowPack(front:f32,second:f32,owner:u32,nearest:f32)->u32 {
        return shadowPairBytes(shadowPair(front,second,owner,nearest));
    }
    fn shadowPairBack(pair:u32)->f32 {
        return f32((pair>>12u)&4095u)/4095.0;
    }
    fn shadowBack(word:u32)->f32 {
        return shadowPairBack(shadowBytePair(word));
    }
    fn shadowPairForeign(pair:u32,owner:u32,threshold:f32,extent:f32)->f32 {
        var depth=f32(pair&4095u)/4095.0;
        if owner!=0u && (pair>>24u)==owner {depth=shadowPairBack(pair);}
        return smoothstep(0.0,0.022/extent,threshold-depth);
    }
    fn shadowForeign(word:u32,owner:u32,threshold:f32,extent:f32)->f32 {
        return shadowPairForeign(shadowBytePair(word),owner,threshold,extent);
    }
    fn shadowPairClear(pair:u32,receiver:Vec4<f32>,grid:Vec2<f32>,slope:Vec2<f32>,radius:f32,wide:bool)->bool {
        let limit=receiver.z+dot(abs(slope),Vec2<f32>(2.5,2.5)/grid)+0.000002;
        return receiver.w>=1.0 || ((pair>>24u)==0u && (wide || radius<2.5) && limit<shadowPairBack(pair));
    }
    fn shadowClear(word:u32,receiver:Vec4<f32>,grid:Vec2<f32>,slope:Vec2<f32>,radius:f32,wide:bool)->bool {
        return shadowPairClear(shadowBytePair(word),receiver,grid,slope,radius,wide);
    }
    // Supply four foreign taps in row-major order and the four axial taps
    // at the rounded filter radius when radius > 1.
    fn shadowNarrow(pixel:Vec2<f32>,taps:Vec4<f32>,surround:Vec4<f32>,radius:f32)->f32 {
        let t=fract(pixel);
        let shade=mix(mix(taps.x,taps.y,t.x),mix(taps.z,taps.w,t.x),t.y);
        if radius>1.0 {return mix(shade,0.25*dot(surround,Vec4<f32>(1.0,1.0,1.0,1.0)),0.37);}
        return shade;
    }
    // Sum xy for offsets [-2,2]^2, then divide x by max(y,0.0001).
    fn shadowTent(word:u32,owner:u32,receiver:Vec4<f32>,grid:Vec2<f32>,cell:Vec2<f32>,
        slope:Vec2<f32>,radius:f32,extent:f32)->Vec2<f32> {
        return shadowPairTent(shadowBytePair(word),owner,receiver,grid,cell,slope,radius,extent);
    }
    fn shadowPairTent(word:u32,owner:u32,receiver:Vec4<f32>,grid:Vec2<f32>,cell:Vec2<f32>,
        slope:Vec2<f32>,radius:f32,extent:f32)->Vec2<f32> {
        let d=cell-(receiver.xy*grid-Vec2<f32>(0.5,0.5));
        let span=clamp(radius+0.35,1.5,2.7);
        let w=max(0.0,1.0-abs(d.x)/span)*max(0.0,1.0-abs(d.y)/span);
        let stepDepth=slope/grid;
        let threshold=receiver.z+stepDepth.y*d.y+stepDepth.x*d.x;
        return Vec2<f32>(w*shadowPairForeign(word,owner,threshold,extent),w);
    }
    // Preserve the source depth at 24 bits until the two caster layers
    // have been reduced to the final 12 + 12 + 8 bit receiver texture.
    fn shadowChannels(word:u32)->Vec4<f32> {
        return unpack4x8unorm(word);
    }
    fn shadowLayer(z:f32,owner:u32)->Vec4<f32> {
        return shadowChannels(shadowDepthWord(z,owner));
    }
    fn shadowDepthWord(z:f32,owner:u32)->u32 {
        let encoded=min(16777215u,u32(clamp(z,0.0,1.0)*16777215.0+0.5));
        return encoded|(owner<<24u);
    }
    fn shadowWord(map:Texture2D<f32>,cell:Vec2<i32>)->u32 {
        return pack4x8unorm(textureLoad(map,cell,0));
    }
    fn shadowFirst(word:u32)->f32 {return f32(word&16777215u)/16777215.0;}

    // On a clear pixel the otherwise unused second depth carries the
    // minimum over its 5x5 footprint for a conservative one-tap exit.
    // Use RGBA8 UNORM operations on the exact bytes held by the layer.
    // The five columns are fixed. Keeping the row loop in shadowSample
    // preserves the order and rounding of the weighted sum on Metal.
    fn shadowMinimum(map:Texture2D<f32>,at:Vec2<i32>,top:Vec2<i32>,i:i32)->u32 {
        let cell=clamp(at+Vec2<i32>(i,0),Vec2<i32>(0),top);
        return shadowWord(map,cell)&16777215u;
    }
    fn shadowMinimumRow(map:Texture2D<f32>,at:Vec2<i32>,top:Vec2<i32>)->u32 {
        let left=min(shadowMinimum(map,at,top,-2),shadowMinimum(map,at,top,-1));
        let right=min(shadowMinimum(map,at,top,1),shadowMinimum(map,at,top,2));
        return min(min(left,right),shadowMinimum(map,at,top,0));
    }
    fn shadowCombine(primary:Texture2D<f32>,secondary:Texture2D<f32>,cell:Vec2<i32>)->Vec4<f32> {
        let first=shadowWord(primary,cell);
        let owner=first>>24u;
        let z=shadowFirst(first);
        let top=Vec2<i32>(textureDimensions(primary))-Vec2<i32>(1);
        var back=1.0;
        if owner==0u {
            var nearest=shadowMinimumRow(primary,cell+Vec2<i32>(0,-2),top);
            nearest=min(nearest,shadowMinimumRow(primary,cell+Vec2<i32>(0,-1),top));
            nearest=min(nearest,shadowMinimumRow(primary,cell,top));
            nearest=min(nearest,shadowMinimumRow(primary,cell+Vec2<i32>(0,1),top));
            nearest=min(nearest,shadowMinimumRow(primary,cell+Vec2<i32>(0,2),top));
            back=shadowFirst(nearest);
        } else {
            back=shadowFirst(shadowWord(secondary,cell));
        }
        return shadowChannels(shadowPack(z,back,owner,back));
    }
    fn shadowSplatTap(map:Texture2D<f32>,p:Vec2<i32>,top:Vec2<i32>,owner:u32,z:f32,extent:f32)->f32 {
        let word=shadowWord(map,clamp(p,Vec2<i32>(0),top));
        return shadowForeign(word,owner,z,extent);
    }
    fn shadowSplat(map:Texture2D<f32>,p:Vec2<f32>,top:Vec2<i32>,owner:u32,z:f32,
        extent:f32,radius:f32)->f32 {
        let base=Vec2<i32>(floor(p));
        let a=shadowSplatTap(map,base,top,owner,z,extent);
        let b=shadowSplatTap(map,base+Vec2<i32>(1,0),top,owner,z,extent);
        let c=shadowSplatTap(map,base+Vec2<i32>(0,1),top,owner,z,extent);
        let d=shadowSplatTap(map,base+Vec2<i32>(1,1),top,owner,z,extent);
        var ring=Vec4<f32>(0.0);
        if radius>1.0 {
            let at=Vec2<i32>(floor(p+Vec2<f32>(0.5)));
            let span=Vec2<i32>(i32(floor(radius+0.5)),0);
            ring=Vec4<f32>(shadowSplatTap(map,at+span,top,owner,z,extent),
                shadowSplatTap(map,at-span,top,owner,z,extent),
                shadowSplatTap(map,at+span.yx,top,owner,z,extent),
                shadowSplatTap(map,at-span.yx,top,owner,z,extent));
        }
        return shadowNarrow(p,Vec4<f32>(a,b,c,d),ring,radius);
    }
    // Projected mesh receivers use a slope-aware tent. Point strokes
    // instead bilinearly filter the nearest four texels and the outer ring.
    fn shadowSample(map:Texture2D<f32>,q:Vec3<f32>,slope:Vec2<f32>,owner:u32,wide:Bool,
        extent:f32,bias:f32,radius:f32,strength:f32)->f32 {
        let rcv=shadowReceiver(q,extent,bias);
        if rcv.w>=1.0 || strength<=0.0 {return 1.0;}
        let size=textureDimensions(map);
        let limit=Vec2<i32>(size)-Vec2<i32>(1);
        let grid=Vec2<f32>(size);
        let pixel=rcv.xy*grid-Vec2<f32>(0.5);
        let center=Vec2<i32>(floor(pixel+Vec2<f32>(0.5)));
        let sampleCenter=shadowWord(map,clamp(center,Vec2<i32>(0),limit));
        if shadowClear(sampleCenter,rcv,grid,slope,radius,wide) {return 1.0;}
        if !wide {
            let occluded=shadowSplat(map,pixel,limit,owner,rcv.z,extent,radius);
            return shadowClean(rcv,strength,occluded);
        }
        var sum=Vec2<f32>(0.0);
        for(var j= -2;j<=2;j=j+1) {
            {
                let cell=clamp(center+Vec2<i32>(-2,j),Vec2<i32>(0),limit);
                let word=shadowWord(map,cell);
                sum=sum+shadowTent(word,owner,rcv,grid,Vec2<f32>(cell),slope,radius,extent);
            }
            {
                let cell=clamp(center+Vec2<i32>(-1,j),Vec2<i32>(0),limit);
                let word=shadowWord(map,cell);
                sum=sum+shadowTent(word,owner,rcv,grid,Vec2<f32>(cell),slope,radius,extent);
            }
            {
                let cell=clamp(center+Vec2<i32>(0,j),Vec2<i32>(0),limit);
                let word=shadowWord(map,cell);
                sum=sum+shadowTent(word,owner,rcv,grid,Vec2<f32>(cell),slope,radius,extent);
            }
            {
                let cell=clamp(center+Vec2<i32>(1,j),Vec2<i32>(0),limit);
                let word=shadowWord(map,cell);
                sum=sum+shadowTent(word,owner,rcv,grid,Vec2<f32>(cell),slope,radius,extent);
            }
            {
                let cell=clamp(center+Vec2<i32>(2,j),Vec2<i32>(0),limit);
                let word=shadowWord(map,cell);
                sum=sum+shadowTent(word,owner,rcv,grid,Vec2<f32>(cell),slope,radius,extent);
            }
        }
        return shadowClean(rcv,strength,sum.x/max(sum.y,0.0001));
    }
    // Scalar R32Uint attachments. textureLoad returns the exact stored
    // word. The two texture types share the same filter and bias math.
    fn shadowRead(map:Texture2D<u32>,cell:Vec2<i32>)->u32 {
        return textureLoad(map,cell,0).x;
    }
    fn shadowMinWord(map:Texture2D<u32>,at:Vec2<i32>,top:Vec2<i32>,i:i32)->u32 {
        let cell=clamp(at+Vec2<i32>(i,0),Vec2<i32>(0),top);
        return shadowRead(map,cell)&16777215u;
    }
    fn shadowMinWordRow(map:Texture2D<u32>,at:Vec2<i32>,top:Vec2<i32>)->u32 {
        let left=min(shadowMinWord(map,at,top,-2),shadowMinWord(map,at,top,-1));
        let right=min(shadowMinWord(map,at,top,1),shadowMinWord(map,at,top,2));
        return min(min(left,right),shadowMinWord(map,at,top,0));
    }
    fn shadowCombineWords(primary:Texture2D<u32>,secondary:Texture2D<u32>,cell:Vec2<i32>)->u32 {
        let first=shadowRead(primary,cell);
        let owner=first>>24u;
        let z=shadowFirst(first);
        let top=Vec2<i32>(textureDimensions(primary))-Vec2<i32>(1);
        var back=1.0;
        if owner==0u {
            var nearest=shadowMinWordRow(primary,cell+Vec2<i32>(0,-2),top);
            nearest=min(nearest,shadowMinWordRow(primary,cell+Vec2<i32>(0,-1),top));
            nearest=min(nearest,shadowMinWordRow(primary,cell,top));
            nearest=min(nearest,shadowMinWordRow(primary,cell+Vec2<i32>(0,1),top));
            nearest=min(nearest,shadowMinWordRow(primary,cell+Vec2<i32>(0,2),top));
            back=shadowFirst(nearest);
        } else {
            back=shadowFirst(shadowRead(secondary,cell));
        }
        return shadowPair(z,back,owner,back);
    }
    fn shadowPairSplatTap(map:Texture2D<u32>,p:Vec2<i32>,top:Vec2<i32>,owner:u32,z:f32,extent:f32)->f32 {
        let word=shadowRead(map,clamp(p,Vec2<i32>(0),top));
        return shadowPairForeign(word,owner,z,extent);
    }
    fn shadowPairSplat(map:Texture2D<u32>,p:Vec2<f32>,top:Vec2<i32>,owner:u32,z:f32,
        extent:f32,radius:f32)->f32 {
        let base=Vec2<i32>(floor(p));
        let a=shadowPairSplatTap(map,base,top,owner,z,extent);
        let b=shadowPairSplatTap(map,base+Vec2<i32>(1,0),top,owner,z,extent);
        let c=shadowPairSplatTap(map,base+Vec2<i32>(0,1),top,owner,z,extent);
        let d=shadowPairSplatTap(map,base+Vec2<i32>(1,1),top,owner,z,extent);
        var ring=Vec4<f32>(0.0);
        if radius>1.0 {
            let at=Vec2<i32>(floor(p+Vec2<f32>(0.5)));
            let span=Vec2<i32>(i32(floor(radius+0.5)),0);
            ring=Vec4<f32>(shadowPairSplatTap(map,at+span,top,owner,z,extent),
                shadowPairSplatTap(map,at-span,top,owner,z,extent),
                shadowPairSplatTap(map,at+span.yx,top,owner,z,extent),
                shadowPairSplatTap(map,at-span.yx,top,owner,z,extent));
        }
        return shadowNarrow(p,Vec4<f32>(a,b,c,d),ring,radius);
    }
    fn shadowPairTap(map:Texture2D<u32>,at:Vec2<i32>,limit:Vec2<i32>,owner:u32,rcv:Vec4<f32>,grid:Vec2<f32>,
        slope:Vec2<f32>,radius:f32,extent:f32)->Vec2<f32> {
        let cell=clamp(at,Vec2<i32>(0),limit);
        return shadowPairTent(shadowRead(map,cell),owner,rcv,grid,Vec2<f32>(cell),slope,radius,extent);
    }
    // Keep row-major accumulation and the source filter's f32 grouping.
    fn shadowSampleWords(map:Texture2D<u32>,q:Vec3<f32>,slope:Vec2<f32>,owner:u32,wide:Bool,
        extent:f32,bias:f32,radius:f32,strength:f32)->f32 {
        let rcv=shadowReceiver(q,extent,bias);
        if rcv.w>=1.0 || strength<=0.0 {return 1.0;}
        let size=textureDimensions(map);
        let limit=Vec2<i32>(size)-Vec2<i32>(1);
        let grid=Vec2<f32>(size);
        let pixel=rcv.xy*grid-Vec2<f32>(0.5);
        let center=Vec2<i32>(floor(pixel+Vec2<f32>(0.5)));
        let sampleCenter=shadowRead(map,clamp(center,Vec2<i32>(0),limit));
        if shadowPairClear(sampleCenter,rcv,grid,slope,radius,wide) {return 1.0;}
        if !wide {
            let occluded=shadowPairSplat(map,pixel,limit,owner,rcv.z,extent,radius);
            return shadowClean(rcv,strength,occluded);
        }
        var sum=Vec2<f32>(0.0);
        for(var j= -2;j<=2;j=j+1) {
            sum=sum+shadowPairTap(map,center+Vec2<i32>(-2,j),limit,owner,rcv,grid,slope,radius,extent);
            sum=sum+shadowPairTap(map,center+Vec2<i32>(-1,j),limit,owner,rcv,grid,slope,radius,extent);
            sum=sum+shadowPairTap(map,center+Vec2<i32>(0,j),limit,owner,rcv,grid,slope,radius,extent);
            sum=sum+shadowPairTap(map,center+Vec2<i32>(1,j),limit,owner,rcv,grid,slope,radius,extent);
            sum=sum+shadowPairTap(map,center+Vec2<i32>(2,j),limit,owner,rcv,grid,slope,radius,extent);
        }
        return shadowClean(rcv,strength,sum.x/max(sum.y,0.0001));
    }
    fn shadowClean(receiver:Vec4<f32>,strength:f32,shade:f32)->f32 {
        return 1.0-strength*(1.0-smoothstep(0.88,1.0,receiver.w))*shade;
    }
}
