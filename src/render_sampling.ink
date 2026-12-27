module Studio.RenderSampling;

// Bilinear clamp sampler for packed RGBA charts. Offsets are in words,
// coordinates in texels (first centre at zero). A caller may take the
// four loads from any bound atlas without rebinding or copying its data.
graphics {
    record LinearTap { addresses:Vec4<u32>, weights:Vec2<f32>, }
    fn linearTexels(base:u32,size:Vec2<f32>,at:Vec2<f32>)->LinearTap {
        let last=size-Vec2<f32>(1.0);
        let p=clamp(at,Vec2<f32>(0.0),last);
        let stride=u32(size.x);
        let x=u32(p.x);
        let r=min(x+1u,stride-1u);
        let top=base+stride*u32(p.y);
        let low=base+stride*min(u32(p.y)+1u,u32(size.y)-1u);
        return LinearTap(Vec4<u32>(top+x,top+r,low+x,low+r),fract(p));
    }
    fn rgbaChannels(word:u32)->Vec4<f32> {
        return Vec4<f32>(f32(word&255u),f32((word>>8u)&255u),f32((word>>16u)&255u),f32(word>>24u))/255.0;
    }
    fn linearRgba(words:Vec4<u32>,k:Vec2<f32>)->Vec4<f32> {
        let a=mix(rgbaChannels(words.x),rgbaChannels(words.y),k.x);
        let b=mix(rgbaChannels(words.z),rgbaChannels(words.w),k.x);
        return mix(a,b,k.y);
    }
    // log2(span / level) over one octave. The approximation and f32
    // operand order match the existing trilinear surface shader.
    fn octaveBlend(span:f32,level:f32)->f32 {
        let q=(span-level)/(span+level);
        let s=q*q;
        return 2.8853901*q*(1.0+s*(0.33333333+0.2*s));
    }
    // Principal axis of a chart's UV Jacobian, in texels per pixel.
    // xy is the displacement between taps, z the residual isotropic
    // footprint, w the sample count. Resolve axis ties before normalising.
    fn anisotropicFootprint(x:Vec2<f32>,y:Vec2<f32>,limitTaps:f32)->Vec4<f32> {
        let xx=dot(x,x);
        let yy=dot(y,y);
        let xy=dot(x,y);
        let gap=length(Vec2<f32>(xx-yy,2.0*xy));
        let major=(xx+yy+gap)*0.5;
        let minor=max(1.0,(xx+yy-gap)*0.5);
        let width=sqrt(major);
        if major<=minor {return Vec4<f32>(0.0,0.0,width,1.0);}
        var axis=Vec2<f32>(major-yy,xy);
        if yy>xx {axis=Vec2<f32>(xy,major-xx);}
        let weights=normalize(axis);
        let taps=min(max(1.0,floor(limitTaps)),-floor(-sqrt(major/minor)));
        let stepUV=(weights.x*x+weights.y*y)/taps;
        return Vec4<f32>(stepUV,max(sqrt(minor),width/taps),taps);
    }
    fn firstAnisotropicTap(st:Vec2<f32>,foot:Vec4<f32>)->Vec2<f32> {
        return st-0.5*(foot.w-1.0)*foot.xy;
    }
}
