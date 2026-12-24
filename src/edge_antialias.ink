module Studio.EdgeAntialias;

// Ink Studio rendering/edge-antialias. Work in the actual displayed RGB
// space, before UI compositing. The 0.88-pixel reconstruction fits inside
// the Sobel neighbourhood, so both linear samples can reuse those 9 texels.
graphics {
    fn edgePixel(source:Texture2D<f32>,at:Vec2<i32>,lo:Vec2<i32>,hi:Vec2<i32>)->Vec3<f32> {
        return textureLoad(source,clamp(at,lo,hi),0).xyz;
    }
    fn edgeAxis(gx:Vec3<f32>,gy:Vec3<f32>)->Vec2<f32> {
        let energy=gx*gx+gy*gy;
        if energy.z>max(energy.x,energy.y) {return Vec2<f32>(gx.z,gy.z);}
        if energy.x>energy.y {return Vec2<f32>(gx.x,gy.x);}
        return Vec2<f32>(gx.y,gy.y);
    }
    fn edgeColor(source:Texture2D<f32>,pixel:Vec2<i32>,lo:Vec2<i32>,hi:Vec2<i32>)->Vec3<f32> {
        let center=edgePixel(source,pixel,lo,hi);
        let dx=Vec2<i32>(1,0);
        let dy=Vec2<i32>(0,1);
        let n=edgePixel(source,pixel+dy,lo,hi);
        let s=edgePixel(source,pixel-dy,lo,hi);
        let e=edgePixel(source,pixel+dx,lo,hi);
        let w=edgePixel(source,pixel-dx,lo,hi);
        let light=max(center,max(max(n,s),max(e,w)));
        let dark=min(center,min(min(n,s),min(e,w)));
        let spread=light-dark;
        let contrast=max(spread.x,max(spread.y,spread.z));
        if contrast<0.045 {return center;}
        let nw=edgePixel(source,pixel-dx+dy,lo,hi);
        let ne=edgePixel(source,pixel+dx+dy,lo,hi);
        let sw=edgePixel(source,pixel-dx-dy,lo,hi);
        let se=edgePixel(source,pixel+dx-dy,lo,hi);
        let gx=ne+2.0*e+se-nw-2.0*w-sw;
        let gy=nw+2.0*n+ne-sw-2.0*s-se;
        let normal=edgeAxis(gx,gy);
        let strength=length(normal);
        if strength<0.15 {return center;}
        let axis=abs(normal);
        let diagonal=min(axis.x,axis.y)/max(axis.x,axis.y);
        let weight=0.83*diagonal*smoothstep(0.045,0.15,contrast);
        if weight<0.025 {return center;}
        // The two opposite samples always use the same unsigned weights.
        let d=axis*(0.88/strength);
        var corners=ne+sw;
        if normal.x*normal.y<0.0 {corners=nw+se;}
        let across=mix(mix(center,0.5*(e+w),d.x),mix(0.5*(n+s),0.5*corners,d.x),d.y);
        return mix(center,across,weight);
    }
}
