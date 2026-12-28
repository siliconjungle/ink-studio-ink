module Studio.PixelOneBit;
import "pixel_look.ink" as look;

// Match the display stage of OneBitGL. Screen coordinates use a top-left
// origin. Projected positions and rays are supplied in world coordinates.
pub fn effectiveAnchor(mode:String,anchor:String,ortho:Bool)->String {
    if mode!="blue-noise" && mode!="bayer" {return "screen";}
    if anchor=="surface" || (anchor=="direction" && !ortho) {return anchor;}
    return "screen";
}

// Source ranks are baked once. Keep the half-rank offsets as R32 floats,
// so the same texture works for both equal-area and surface-locked ink.
pub fn thresholds(pattern:String)->List<u32> {
    let s=look.Settings{..look.stipple(),pattern:pattern};
    return look.prepareTone(s).fold(fn(t)=>t.thresholds.map(fn(v)=>f32_bits(v)),fn(message)=>[]);
}

graphics {
    fn inkLuma(rgb:Vec3<f32>)->f32 {
        return dot(rgb,Vec3<f32>(0.30,0.59,0.11));
    }
    fn binaryInk(light:f32,threshold:f32,rank:f32)->f32 {
        let spread=1.4*min(threshold,1.0-threshold);
        return select(0.0,1.0,light>=threshold+(rank-0.5)*spread);
    }
    fn rankIndex(cell:Vec2<f32>,side:u32)->u32 {
        let span=f32(side);
        let k=floor(cell);
        let p=k-floor(k/span)*span;
        return u32(p.y)*side+u32(p.x);
    }
    fn directionCells(ray:Vec3<f32>,height:f32,projectionY:f32,side:u32)->Vec2<f32> {
        let tau=6.28318530718;
        let cells=height*projectionY/3.2;
        let tiles=max(1.0,round(cells*tau/f32(side)));
        // On Metal, atan2(x,-0) can put an axis-aligned ray on the
        // opposite meridian. Handle the two axes and poles explicitly.
        var longitude=0.0;
        if ray.z!=0.0 {longitude=atan2(ray.x,-ray.z)/tau;}
        else if ray.x!=0.0 {longitude=select(-0.25,0.25,ray.x>0.0);}
        let latitude=atan2(ray.y,max(length(ray.xz),0.000001));
        return Vec2<f32>(longitude*tiles*f32(side),-latitude*cells);
    }
    // A negative distance marks a missing depth sample. Choose the closer
    // neighbour at a silhouette and never estimate a plane across empty sky.
    fn nearerTangent(center:Vec4<f32>,lo:Vec4<f32>,hi:Vec4<f32>)->Vec3<f32> {
        if lo.w<0.0 && hi.w<0.0 {return Vec3<f32>(0.0);}
        if hi.w<0.0 || (lo.w>=0.0 && abs(lo.w-center.w)<abs(hi.w-center.w)) {
            return center.xyz-lo.xyz;
        }
        return hi.xyz-center.xyz;
    }
    fn surfaceCells(center:Vec4<f32>,dx:Vec3<f32>,dy:Vec3<f32>,back:Vec3<f32>,size:f32,screen:Vec2<f32>)->Vec2<f32> {
        if center.w<0.0 || size<=0.0 {return screen;}
        var n=abs(cross(dx,dy));
        if dot(n,n)<1e-14 {n=abs(back);}
        let cell=center.xyz/size;
        if n.y>n.x && n.y>n.z {return cell.xz;}
        if n.x>n.z {return cell.zy;}
        return cell.xy;
    }
}
