module Studio.RenderFrustum;

// Perspective half-spaces in eye coordinates. Pass the two projection
// scales and the lengths of their plane normals once per view. Clipping
// before the perspective divide also handles a centre behind the eye.
pub fn sphere(side:f64,up:f64,depth:f64,sx:f64,sy:f64,nx:f64,ny:f64,radius:f64)->Bool {
    let horizontal=choose(side<0f64,-side,side)*sx;
    let vertical=choose(up<0f64,-up,up)*sy;
    return depth+radius>=0f64 && horizontal<=depth+radius*nx && vertical<=depth+radius*ny;
}

// The same test with a guard band. A scaled normal length is an upper
// bound on sqrt(scale^2+band^2) when band>=1. It avoids taking two
// square roots per object, and can only admit extra edge candidates.
pub fn guarded(side:f64,up:f64,depth:f64,sx:f64,sy:f64,nx:f64,ny:f64,radius:f64,band:f64)->Bool {
    let pad=choose(band>1f64,band,1f64);
    return depth+radius>=0f64 && sphere(side,up,depth*pad,sx,sy,nx,ny,radius*pad);
}
