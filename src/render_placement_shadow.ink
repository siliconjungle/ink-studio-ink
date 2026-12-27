module Studio.RenderPlacementShadow;

// The casting pass uses four oblique side planes, independently of
// camera yaw. Cache their normal lengths and the snapped origin per pane.
record CasterFrame {x:f64,z:f64,half:f64,sx:f64,sz:f64,nx:f64,nz:f64,}
pub fn caster_frame(x:f64,z:f64,extent:f64,pixels:f64,sx:f64,sz:f64)->CasterFrame {
    let step=extent/pixels;
    return CasterFrame{x:floor(x/step+0.5f64)*step,z:floor(z/step+0.5f64)*step,
        half:extent*0.5f64,sx:sx,sz:sz,nx:sqrt(1f64+sx*sx),nz:sqrt(1f64+sz*sz)};
}
pub fn caster_sphere(frame:CasterFrame,x:f64,y:f64,z:f64,radius:f64)->Bool {
    let dx=x+frame.sx*y-frame.x;
    let dz=z+frame.sz*y-frame.z;
    return choose(dx<0f64,-dx,dx)<=frame.half+radius*frame.nx &&
        choose(dz<0f64,-dz,dz)<=frame.half+radius*frame.nz;
}

// A snapped oblique light camera, packed into a square atlas. The packed
// depth is base-255 (high byte plus fraction); filter before comparison.
// Each view owns a complete rectangle, including the clamp-to-edge taps.
graphics {
    record PlacementLamp {
        origin:Vec2<f32>, inverseExtent:f32, shear:Vec2<f32>,
        tile:Vec2<f32>, side:f32, atlas:f32,
    }
    // SlateEditPaint keeps the blue end of the day key in occluded
    // areas. Apply this before albedo, room exposure or specular glints.
    fn placementDirect(gain:f32,visible:f32)->Vec3<f32> {
        let diffuse=mix(Vec3<f32>(0.746,0.751,0.834),Vec3<f32>(1.144,1.096,1.02),gain);
        return mix(diffuse*Vec3<f32>(0.773,0.79,0.893),diffuse,visible);
    }
    fn placementLamp(focus:Vec2<f32>,extent:f32,shear:Vec2<f32>,atlas:f32,grid:u32,seat:u32)->PlacementLamp {
        let side=atlas/f32(grid);
        let stepSize=extent/side;
        let origin=floor(focus/stepSize+Vec2<f32>(0.5))*stepSize;
        let tile=Vec2<f32>(f32(seat%grid),f32(seat/grid))*side;
        return PlacementLamp(origin,1.0/extent,shear,tile,side,atlas);
    }
    fn placementPlane(p:Vec3<f32>,lamp:PlacementLamp)->Vec2<f32> {
        return (p.xz+lamp.shear*p.y-lamp.origin)*lamp.inverseExtent;
    }
    fn placementClip(st:Vec2<f32>,height:f32,lamp:PlacementLamp)->Vec4<f32> {
        let pixel=lamp.tile+lamp.side*(st+Vec2<f32>(0.5));
        let clip=pixel*(2.0/lamp.atlas)-Vec2<f32>(1.0);
        return Vec4<f32>(clip.x,-clip.y,1.0-height,1.0);
    }
    fn placementEncode(height:f32)->Vec4<f32> {
        let h=255.0*clamp(height,0.000001,0.99999);
        return Vec4<f32>(floor(h)/255.0,fract(h),0.0,1.0);
    }
    fn placementTap(chart:Texture2D<f32>,pixel:Vec2<f32>,lamp:PlacementLamp)->f32 {
        let last=Vec2<f32>(lamp.side-1.0);
        let local=clamp(pixel,Vec2<f32>(0.0),last);
        let a=Vec2<i32>(lamp.tile+floor(local));
        let b=min(a+Vec2<i32>(1),Vec2<i32>(lamp.tile+last));
        let k=fract(local);
        let top=mix(textureLoad(chart,a,0).xy,textureLoad(chart,Vec2<i32>(b.x,a.y),0).xy,k.x);
        let low=mix(textureLoad(chart,Vec2<i32>(a.x,b.y),0).xy,textureLoad(chart,b,0).xy,k.x);
        let pair=mix(top,low,k.y);
        return pair.x+pair.y/255.0;
    }
    fn placementShade(chart:Texture2D<f32>,lamp:PlacementLamp,st:Vec2<f32>,height:f32,
            bias:Vec2<f32>,edge:f32)->f32 {
        let margin=0.5-max(abs(st.x),abs(st.y));
        if margin<=0.0 {return 1.0;}
        let pixel=(st+Vec2<f32>(0.5))*lamp.side-Vec2<f32>(0.5);
        let a=placementTap(chart,pixel+Vec2<f32>(-0.91,0.35),lamp);
        let b=placementTap(chart,pixel+Vec2<f32>(0.29,0.95),lamp);
        let c=placementTap(chart,pixel+Vec2<f32>(0.916,-0.38),lamp);
        let d=placementTap(chart,pixel+Vec2<f32>(-0.21,-0.867),lamp);
        let sum=smoothstep(bias.x,bias.y,a-height)+smoothstep(bias.x,bias.y,b-height)
            +smoothstep(bias.x,bias.y,c-height)+smoothstep(bias.x,bias.y,d-height);
        return 1.0-0.25*sum*smoothstep(0.0,edge,margin);
    }
}
