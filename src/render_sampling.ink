module Studio.RenderSampling;

// Reconstruct a single missing depth sample only between two agreeing
// nearer neighbours. Return 1 for the positive tap, 2 for negative, 0 for
// the original. Rebirth's native post pass tests vertical before horizontal.
fn gapTap(center:f64,a:f64,b:f64)->u32 {
    let gap=center-choose(a>b,a,b);
    let spread=choose(a>b,a-b,b-a);
    if center<= -0.5f64 || a<= -0.5f64 || b<= -0.5f64 || gap<=0.004f64 || spread>=0.6f64*gap {return 0;}
    return choose(a<b,1,2);
}

// Bilinear clamp sampler for packed RGBA charts. Offsets are in words,
// coordinates in texels (first centre at zero). A caller may take the
// four loads from any bound atlas without rebinding or copying its data.
graphics {
    // Return the signed unit step on the caller's axis. Equal depths use
    // the negative tap, as in render/shaders.js holeFill.
    fn depthGapStep(center:f32,a:f32,b:f32)->i32 {
        let gap=center-max(a,b);
        if min(center,min(a,b))> -0.5 && gap>0.004 && abs(a-b)<0.6*gap {
            return select(-1,1,a<b);
        }
        return 0;
    }

    // Three taps for a triangle strip ordered TL, TR, BL, BR. xyz are
    // weights. w selects TL (0) or BR (3) opposite the shared TR–BL edge.
    // Useful when each corner needs a separate chart or seam lookup.
    fn triangleWeights(p:Vec2<f32>)->Vec4<f32> {
        if p.x+p.y>1.0 {return Vec4<f32>(p.x+p.y-1.0,1.0-p.y,1.0-p.x,3.0);}
        return Vec4<f32>(1.0-p.x-p.y,p.x,p.y,0.0);
    }

    // Match a terrain grid split from its lower left to upper right.
    // Corners are top-left, top-right, bottom-left and bottom-right.
    // The last two components are partials in cell coordinates. Carrying
    // these alongside the value keeps LOD and normal mapping consistent
    // inside a branch, where screen-space derivatives may be undefined.
    fn triangleSample(v:Vec4<f32>,p:Vec2<f32>)->Vec3<f32> {
        if p.x+p.y<=1.0 {
            let slope=Vec2<f32>(v.y-v.x,v.z-v.x);
            return Vec3<f32>(v.x+dot(p,slope),slope);
        }
        let slope=Vec2<f32>(v.w-v.z,v.w-v.y);
        return Vec3<f32>(v.w+dot(p-Vec2<f32>(1.0),slope),slope);
    }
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
    // Two neighbouring pixels in a little-endian RGB24 image span at
    // most three words. The last word is needed only on byte phase 3.
    // Supply one guard word at the end if unconditionally fetching three.
    fn rgb24Word(base:u32,pixel:u32)->u32 {return base+((3u*pixel)>>2u);}
    // Lossless 8 by 8 RGB blocks. Each block stores three minima and
    // three bit widths. Subtracting green before packing keeps gradients
    // small and remains invertible for saturated colours via byte wrap.
    // The producer appends two guard words for constant blocks at EOF.
    record RgbBlock { word:u32, shift:u32, base:u32, widths:Vec3<u32>, }
    fn rgbBlock(header:Vec2<u32>,pixel:u32)->RgbBlock {
        let widths=Vec3<u32>((header.x>>24u)&15u,header.x>>28u,header.y>>28u);
        let at=(widths.x+widths.y+widths.z)*pixel;
        return RgbBlock((header.y&0x0fffffffu)+(at>>5u),at&31u,header.x,widths);
    }
    fn blockRgb24(q:RgbBlock,words:Vec2<u32>)->Vec3<f32> {
        // Splitting the left shift avoids a shift by 32 on word boundaries.
        let code=(words.x>>q.shift)|((words.y<<1u)<<(31u-q.shift));
        let lo=q.base;
        let g=(lo&255u)+(code&((1u<<q.widths.x)-1u));
        let red=((lo>>8u)&255u)+((code>>q.widths.x)&((1u<<q.widths.y)-1u));
        let blue=((lo>>16u)&255u)+((code>>(q.widths.x+q.widths.y))&((1u<<q.widths.z)-1u));
        return Vec3<f32>(f32((red+g+128u)&255u),f32(g),f32((blue+g+128u)&255u))/255.0;
    }
    // Single RGB tap in a sparse chart. The final pixel starts at phase 1
    // on a 16-square tile. Callers may supply zero for b on phases 0 and 1.
    fn rgb24Pixel(a:u32,b:u32,pixel:u32)->u32 {
        let shift=((pixel*3u)&3u)*8u;
        var color=a>>shift;
        if shift>=16u {color=color|(b<<(32u-shift));}
        return color&16777215u;
    }
    // Directory address and tile-local pixel for row-major 16x16 pages.
    // The virtual stride is in texels and must be a multiple of 16.
    fn tile16(base:u32,stride:u32,pixel:u32)->Vec2<u32> {
        let x=pixel%stride;
        let y=pixel/stride;
        return Vec2<u32>(base+(y>>4u)*(stride>>4u)+(x>>4u),((y&15u)<<4u)+(x&15u));
    }
    fn rgb24Pair(words:Vec3<u32>,pixel:u32)->Vec2<u32> {
        let phase=(pixel*3u)&3u;
        var pair=Vec2<u32>(words.x,(words.x>>24u)|(words.y<<8u));
        if phase==1u {pair=Vec2<u32>(words.x>>8u,words.y);}
        if phase==2u {pair=Vec2<u32>((words.x>>16u)|(words.y<<16u),words.y>>8u);}
        if phase==3u {pair=Vec2<u32>((words.x>>24u)|(words.y<<8u),(words.y>>16u)|(words.z<<16u));}
        return pair&Vec2<u32>(16777215u);
    }
    // Clamp a chart within a wider sheet, with no bleed onto adjacent
    // charts. Keep two horizontal taps in range even at the far edge.
    // For a one-pixel-wide sheet use linearTexels with single loads.
    record RgbSpan { first:u32, second:u32, weights:Vec2<f32>, }
    fn chartSpan(stride:u32,origin:Vec2<u32>,size:Vec2<u32>,at:Vec2<f32>)->RgbSpan {
        let last=size-Vec2<u32>(1u);
        let p=clamp(at,Vec2<f32>(0.0),Vec2<f32>(last));
        let q=min(Vec2<u32>(p),Vec2<u32>(last.x-1u,last.y));
        let a=origin.x+q.x+stride*(origin.y+q.y);
        return RgbSpan(a,a+select(0u,stride,q.y<last.y),p-Vec2<f32>(q));
    }
    fn linearRgb24(a:Vec3<u32>,b:Vec3<u32>,span:RgbSpan)->Vec3<f32> {
        return linearRgba(Vec4<u32>(rgb24Pair(a,span.first),rgb24Pair(b,span.second)),span.weights).xyz;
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
