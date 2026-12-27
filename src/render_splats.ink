module Studio.RenderSplats;

import "js_math.ink" as math;
import "rig.ink" as rig;
import "splats_frames.ink" as frames;

// Texture coordinates count RGBA texels. The source offset counts floats.
// A valid empty interval has no rectangles, distinct from an invalid range.
record Rectangle { x:u32, y:u32, width:u32, height:u32, offset:u32, }
record Upload { valid:Bool, rectangles:List<Rectangle>, }

fn rectangle(start:u32,width:u32,height:u32,rowWidth:u32)->Rectangle {
    return Rectangle{x:rem_or(start,rowWidth,0)*4,y:quot_or(start,rowWidth,0),
        width:width*4,height:height,offset:start*16};
}

pub fn upload(dataLength:u32,first:u32,last:u32,rowWidth:u32)->Upload {
    if rowWidth==0 || first>last || last>wrapping_shr(dataLength,4) {
        return Upload{valid:false,rectangles:[]};
    }
    var rects:Buffer<Rectangle>=Buffer.empty();
    var start:u32=first;
    let column=rem_or(first,rowWidth,0);
    if column!=0 && first<last {
        let room=rowWidth-column;
        let count=if last-first<room {last-first} else {room};
        rects=rects.push(rectangle(first,count,1,rowWidth));
        start=first+count;
    }
    let rows=quot_or(last-start,rowWidth,0);
    if rows>0 {
        rects=rects.push(rectangle(start,rowWidth,rows,rowWidth));
        start=start+rows*rowWidth;
    }
    if start<last {rects=rects.push(rectangle(start,last-start,1,rowWidth));}
    let out=rects.freeze();
    return Upload{valid:true,rectangles:out};
}

pub fn upload512(dataLength:u32,first:u32,last:u32)->Upload {
    return upload(dataLength,first,last,512);
}

record Conic { xx:f64, xy:f64, yy:f64, }
record Surface { alpha:f64, projection:f64, crisp:Bool, body:Bool, }
record Support { extent:f64, xx:f64, xy:f64, yx:f64, yy:f64, }
record Projection { valid:Bool, q:Conic, halfX:f64, halfY:f64, axes:Support, }

// Rows of the corner-to-pixel transform. Extent 8 retains the box.
fn box(x:f64,y:f64)->Support {
    return Support{extent:8f64,xx:x,xy:0f64,yx:0f64,yy:y};
}

fn radius(s:Surface)->f64 {
    if s.projection>1f64 {return 3f64;}
    let solid=s.crisp && s.alpha>=1f64 && !s.body && s.projection<=0f64;
    let threshold=if solid {0.374f64} else {0.00397f64};
    return math.min(3f64,sqrt(2f64*math.log(math.max(1f64,s.alpha/threshold))));
}

pub fn ellipse(q:Conic,s:Surface,halfX:f64,halfY:f64)->Support {
    let product=q.xx*q.yy;
    let det=product-q.xy*q.xy;
    if !(det>0.00000000000000000001f64) {return box(halfX,halfY);}
    let x=sqrt(q.yy/det);
    let y=sqrt(q.xx/det);
    let rad=radius(s);
    if !(x*rad<=halfX*1.0002f64 && y*rad<=halfY*1.0002f64) {return box(halfX,halfY);}
    let extent=rad*1.002f64+0.012f64*sqrt(q.xx+q.yy);
    let rho=-q.xy/sqrt(product);
    let c=sqrt(math.max(0f64,det/product));
    if y>x {return Support{extent:extent,xx:extent*(c*x),xy:extent*(rho*x),yx:0f64,yy:extent*y};}
    return Support{extent:extent,xx:extent*x,xy:0f64,yx:extent*(rho*y),yy:extent*(c*y)};
}

// The caller clips the camera point first. Only the Jacobian's slopes
// are clamped, so an offscreen centre can still contribute along an edge.
fn derivative(axis:rig.Point,back:rig.Point,v:f64,span:f64,focal:f64,iz:f64)->rig.Point {
    let limit=0.65f64*span/focal;
    let t=math.max(-limit,math.min(limit,v*iz))/iz;
    return rig.add(rig.scale(axis,focal*iz),rig.scale(back,focal*t*iz*iz));
}

pub fn covariance(first:rig.Point,rest:rig.Point,cam:rig.Point,view:rig.Matrix,
    width:f64,height:f64,focal:f64,ortho:Bool)->Conic {
    let cov=frames.symmetric(first,rest);
    var dx:rig.Point=rig.scale(view.x,focal);
    var dy:rig.Point=rig.scale(view.y,focal);
    if !ortho {
        let iz=-1f64/cam.z;
        dx=derivative(view.x,view.z,cam.x,width,focal,iz);
        dy=derivative(view.y,view.z,cam.y,height,focal,iz);
    }
    let cx=rig.apply(cov,dx);
    return Conic{xx:rig.dot(dx,cx),xy:rig.dot(dy,cx),yy:rig.dot(dy,rig.apply(cov,dy))};
}

// Screen covariance J V C Vᵀ Jᵀ, before the pixel filter.
pub fn project(cov:Conic,dilate:f64,s:Surface,trim:Bool)->Projection {
    let a=cov.xx+dilate;
    let b=cov.xy;
    let c=cov.yy+dilate;
    let det=a*c-b*b;
    if !(det>0f64 && a>0f64) {
        return Projection{valid:false,q:Conic{xx:0f64,xy:0f64,yy:0f64},halfX:0f64,halfY:0f64,axes:box(0f64,0f64)};
    }
    let q=Conic{xx:c/det,xy:-b/det,yy:a/det};
    var x:f64=math.min(2048f64,3f64*sqrt(a));
    var y:f64=math.min(2048f64,3f64*sqrt(c));
    if s.crisp && trim && s.alpha>=1f64 && s.projection<=0f64 {
        let reach=sqrt(2f64*math.log(s.alpha/0.37f64));
        x=math.min(x,reach*sqrt(a)+0.75f64);
        y=math.min(y,reach*sqrt(c)+0.75f64);
    }
    return Projection{valid:true,q:q,halfX:x,halfY:y,axes:ellipse(q,s,x,y)};
}

pub fn gaussian(q:Conic,x:f64,y:f64,alpha:f64)->f64 {
    let power=-0.5f64*(q.xx*x*x+q.yy*y*y)-q.xy*x*y;
    if power>0f64 || power< -4.5f64 {return 0f64;}
    return alpha*math.exp(power);
}

pub fn opacity(g:f64,s:Surface,hard:Bool)->f64 {
    if s.projection>0f64 {return math.min(0.5f64,g)*s.projection;}
    var a:f64=math.min(0.99f64,g);
    if !s.body && s.crisp && s.alpha>=1f64 {
        let t=math.max(0f64,math.min(1f64,(g-0.38f64)/(0.62f64-0.38f64)));
        a=if hard {choose(g>0.5f64,1f64,0f64)} else {0.99f64*t*t*(3f64-2f64*t)};
    }
    return a*(1f64+s.projection);
}

graphics {
    // Nearest of sixteen equally spaced bearings. The input is the unit
    // pair (cosine, sine) from the current view. Reflect one quadrant to
    // avoid calculating an inverse tangent for every splat.
    fn splatBearing16(axis:Vec2<f32>)->u32 {
        let y=abs(axis.y);
        let sector=select(0u,1u,y>=0.195090322)+select(0u,1u,y>=0.555570233)
            +select(0u,1u,y>=0.831469612)+select(0u,1u,y>=0.980785280);
        let half=select(sector,8u-sector,axis.x<0.0);
        return select(half,16u-half,axis.y<0.0)&15u;
    }
    // Two low lanes share a word. One bit per row in the second plane
    // extends the index range to 131072 without a 32-bit table per view.
    fn splatIndex17(pair:u32,upper:u32,lane:u32)->u32 {
        let low=(pair>>((lane&1u)*16u))&65535u;
        return low|(((upper>>(lane&31u))&1u)<<16u);
    }
    // Packed actor streams store signed fixed-point coordinates and RGBA8.
    // The builder texture instead pairs RGB24 in t1.w with alpha in t0.w.
    fn splatPoint(words:Vec3<u32>,units:f32)->Vec3<f32> {
        return Vec3<f32>(f32(i32(words.x)),f32(i32(words.y)),f32(i32(words.z)))/units;
    }
    fn splatRGBA(word:u32)->Vec4<f32> {
        return Vec4<f32>(f32(word&255u),f32((word>>8u)&255u),f32((word>>16u)&255u),f32(word>>24u))/255.0;
    }
    fn splatColor(t0:Vec4<f32>,t1:Vec4<f32>)->Vec4<f32> {
        return Vec4<f32>(splatRGBA(u32(t1.w)).xyz,t0.w);
    }

    // t1.xyz = xx,xy,xz and t2.xyz = yy,yz,zz. The view vectors are
    // rows of the world-to-camera rotation, with back pointing to the eye.
    fn splatProduct(first:Vec3<f32>,rest:Vec3<f32>,v:Vec3<f32>)->Vec3<f32> {
        return Vec3<f32>(dot(first,v),dot(Vec3<f32>(first.y,rest.x,rest.y),v),dot(Vec3<f32>(first.z,rest.y,rest.z),v));
    }
    // KIT.deform.apply shape transport. The rows can include the
    // placement transform after the local Jacobian. Keep the six
    // independent entries in the same order as the source texture.
    record SplatShape {first:Vec3<f32>,rest:Vec3<f32>,}
    fn splatCarry(first:Vec3<f32>,rest:Vec3<f32>,a:Vec3<f32>,b:Vec3<f32>,c:Vec3<f32>)->SplatShape {
        let u=splatProduct(first,rest,a);
        let v=splatProduct(first,rest,b);
        let w=splatProduct(first,rest,c);
        return SplatShape(Vec3<f32>(dot(a,u),dot(b,u),dot(c,u)),Vec3<f32>(dot(b,v),dot(c,v),dot(c,w)));
    }
    fn splatCovariance(first:Vec3<f32>,rest:Vec3<f32>,cam:Vec3<f32>,
        right:Vec3<f32>,up:Vec3<f32>,back:Vec3<f32>,viewport:Vec2<f32>,focal:f32,ortho:Bool)->Vec3<f32> {
        var dx=right*focal;
        var dy=up*focal;
        if !ortho {
            let iz=-1.0/cam.z;
            let limit=0.65*viewport/focal;
            let slope=clamp(cam.xy*iz,-limit,limit)/iz;
            dx=right*(focal*iz)+back*(focal*slope.x*iz*iz);
            dy=up*(focal*iz)+back*(focal*slope.y*iz*iz);
        }
        let cx=splatProduct(first,rest,dx);
        return Vec3<f32>(dot(dx,cx),dot(dy,cx),dot(dy,splatProduct(first,rest,dy)));
    }

    record SplatProjection {q:Vec3<f32>,halfSize:Vec2<f32>,valid:Bool,}
    fn splatProject(cov:Vec3<f32>,dilate:f32,alpha:f32,projection:f32,crisp:f32,trim:Bool)->SplatProjection {
        let a=cov.x+dilate;
        let c=cov.z+dilate;
        let det=a*c-cov.y*cov.y;
        if !(det>0.0 && a>0.0) {
            return SplatProjection(Vec3<f32>(0.0,0.0,0.0),Vec2<f32>(0.0,0.0),false);
        }
        let sigma=sqrt(Vec2<f32>(a,c));
        var halfSize=min(3.0*sigma,Vec2<f32>(2048.0,2048.0));
        if crisp>0.5 && trim && alpha>=1.0 && projection<=0.0 {
            halfSize=min(halfSize,sqrt(2.0*log(alpha/0.37))*sigma+Vec2<f32>(0.75,0.75));
        }
        return SplatProjection(Vec3<f32>(c,-cov.y,a)/det,halfSize,true);
    }

    record SplatEllipse {extent:f32,axes:Vec4<f32>,}
    fn inkEllipse(q:Vec3<f32>,alpha:f32,projection:f32,crisp:f32,body:Bool,halfSize:Vec2<f32>)->SplatEllipse {
        let boxAxes=Vec4<f32>(halfSize.x,0.0,0.0,halfSize.y);
        let product=q.x*q.z;
        let det=product-q.y*q.y;
        if !(det>0.00000000000000000001) {return SplatEllipse(8.0,boxAxes);}
        let sigma=sqrt(q.zx/det);
        var threshold=0.00397;
        if crisp>0.5 && alpha>=1.0 && !body && projection<=0.0 {threshold=0.374;}
        var radius=3.0;
        if projection<=1.0 {radius=min(3.0,sqrt(2.0*log(max(1.0,alpha/threshold))));}
        if !(sigma.x*radius<=halfSize.x*1.0002 && sigma.y*radius<=halfSize.y*1.0002) {
            return SplatEllipse(8.0,boxAxes);
        }
        let extent=radius*1.002+0.012*sqrt(q.x+q.z);
        let rho=-q.y*inverseSqrt(product);
        let c=sqrt(max(0.0,det/product));
        var axes=Vec4<f32>(sigma.x,0.0,rho*sigma.y,c*sigma.y);
        if sigma.y>sigma.x {axes=Vec4<f32>(c*sigma.x,rho*sigma.x,0.0,sigma.y);}
        return SplatEllipse(extent,extent*axes);
    }
    fn splatOffset(axes:Vec4<f32>,corner:Vec2<f32>)->Vec2<f32> {
        return Vec2<f32>(dot(axes.xy,corner),dot(axes.zw,corner));
    }
    // A centrally symmetric footprint needs only the projected (+,+)
    // and (-,+) corners. Keep their original evaluation order. Subtracting
    // two large clip coordinates to recover a step would lose precision.
    record SplatFootprint {diagonals:Vec4<f32>,extent:f32,layer:f32,}
    record ProjectedSplat {
        center:Vec4<f32>,tint:Vec4<f32>,diagonals:Vec4<f32>,
        attributes:Vec4<f32>,extent:f32,
    }
    // Four full-precision vectors per card. Use this layout only when the caller
    // can recover attributes.w (the pane number) from the draw slot.
    // Keep extent signed so special shapes and empty cards round-trip.
    record StoredSplat {
        center:Vec4<f32>,tint:Vec4<f32>,diagonals:Vec4<f32>,payload:Vec4<f32>,
    }
    fn storeSplat(s:ProjectedSplat)->StoredSplat {
        return StoredSplat(s.center,s.tint,s.diagonals,Vec4<f32>(s.attributes.xyz,s.extent));
    }
    fn restoreSplat(card:StoredSplat,pane:u32)->ProjectedSplat {
        return ProjectedSplat(card.center,card.tint,card.diagonals,
            Vec4<f32>(card.payload.xyz,f32(pane)),card.payload.w);
    }
    fn splatDiagonals(axes:Vec4<f32>,extent:f32)->Vec4<f32> {
        return Vec4<f32>(splatOffset(axes,Vec2<f32>(extent,extent)),
            splatOffset(axes,Vec2<f32>(-extent,extent)));
    }
    // The caller supplies a signed strip corner, each component -1 or +1.
    fn splatCornerOffset(steps:Vec4<f32>,corner:Vec2<f32>)->Vec2<f32> {
        return select(steps.xy,steps.zw,corner.x!=corner.y)*corner.y;
    }
    fn splatClipCorner(s:ProjectedSplat,corner:Vec2<f32>)->Vec4<f32> {
        return s.center+Vec4<f32>(splatCornerOffset(s.diagonals,corner),0.0,0.0);
    }
    fn alignedSplat(center:Vec4<f32>,radius:Vec2<f32>,bias:f32,tint:Vec4<f32>,attributes:Vec4<f32>)->ProjectedSplat {
        return ProjectedSplat(Vec4<f32>(center.xy,center.z+bias,center.w),tint,
            Vec4<f32>(radius,-radius.x,radius.y),attributes,1.0);
    }
    fn emptySplat()->ProjectedSplat {
        return ProjectedSplat(Vec4<f32>(0.0),Vec4<f32>(0.0),Vec4<f32>(0.0),Vec4<f32>(0.0),0.0);
    }
    fn splatGaussian(q:Vec3<f32>,offset:Vec2<f32>,alpha:f32)->f32 {
        let power=-0.5*(q.x*offset.x*offset.x+q.z*offset.y*offset.y)-q.y*offset.x*offset.y;
        if power>0.0 || power< -4.5 {return 0.0;}
        return alpha*exp(power);
    }
    fn splatOpacity(g:f32,alpha:f32,projection:f32,crisp:f32,body:Bool,hard:Bool)->f32 {
        if projection>0.0 {return min(0.5,g)*projection;}
        var a=min(0.99,g);
        if !body && crisp>0.5 && alpha>=1.0 {
            a=0.99*smoothstep(0.38,0.62,g);
            if hard {
                a=0.0;
                if g>0.5 {a=1.0;}
            }
        }
        return a*(1.0+projection);
    }
}
