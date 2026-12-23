module StudioLightingMaterials;

pub fn valid(value:f64,lo:f64,hi:f64)->Bool {
    return is_finite(value) && value>=lo && value<=hi;
}
pub fn channel(value:f64)->f64 { return value/255f64; }
pub fn taps(x:f64,y:f64,scale:f64)->List<f64> {
    let left=floor(x/scale)*scale;
    let top=floor(y/scale)*scale;
    return [left+0.25f64*scale,left+0.75f64*scale,top+0.25f64*scale,top+0.75f64*scale];
}
fn dot(a:List<f64>,x:f64,y:f64,z:f64)->f64 {
    return a.at_or(0,0f64)*x+a.at_or(1,0f64)*y+a.at_or(2,0f64)*z;
}
pub fn affine(row:List<f64>,x:f64,y:f64,z:f64)->f64 {
    return dot(row,x,y,z)+row.at_or(3,0f64);
}
fn lower(a:f64,b:f64)->f64 { return if a<b { a } else { b }; }
pub fn offset(position:f64,origin:f64)->f64 { return position-origin; }
pub fn projection(dx:f64,dy:f64,dz:f64,u:List<f64>,v:List<f64>,normal:List<f64>,
                  reach:f64,weight:f64,feather:f64)->f64 {
    let x=dot(u,dx,dy,dz);
    let y=dot(v,dx,dy,dz);
    let depth=dot(normal,dx,dy,dz);
    let edge=lower(lower(x,1f64-x),lower(y,1f64-y));
    if edge<0f64 || depth>reach || depth< -reach { return 0f64; }
    return if feather>0f64 { weight*lower(1f64,edge/feather) } else { weight };
}
pub fn projected(value:f64,target:f64,weight:f64)->f64 {
    return value+(target-value)*weight;
}
pub fn pigment(rgb:u32,packed:Bool)->List<f64> {
    let a=channel(f64_from_u32(wrapping_shr(rgb,16) & 255));
    let b=channel(f64_from_u32(wrapping_shr(rgb,8) & 255));
    let c=channel(f64_from_u32(rgb & 255));
    return if packed { [c,b,a] } else { [a,b,c] };
}

fn dielectric(ior:f64)->f64 {
    let ratio=(ior-1f64)/(ior+1f64);
    return ratio*ratio;
}
fn rough(value:f64)->f64 { return if value<0.001f64 { 0.001f64 } else { value }; }
fn mix(a:f64,b:f64,weight:f64)->f64 { return a+(b-a)*weight; }
fn tint(r:f64,g:f64,b:f64,values:List<f64>,weight:f64)->List<f64> {
    return [mix(r,values.at_or(0,0f64),weight),mix(g,values.at_or(1,0f64),weight),
            mix(b,values.at_or(2,0f64),weight)];
}

record Finish {
    average:f64, dielectricF0:f64, transmission:f64, coverage:f64,
    diffuse:List<f64>, roughness:List<f64>, specular:List<f64>, strength:f64,
    reflectionF0:f64, reflectionStrength:f64,
    sky:List<f64>, horizon:List<f64>, ground:List<f64>,
    coatRoughness:f64, coatStrength:f64,
}
pub fn finish(along:f64,across:f64,ior:f64,metal:f64,transmission:f64,
              color:List<f64>,coat:f64,coatIor:f64,coatRough:f64)->Finish {
    let average=(along+across)/2f64;
    let base=dielectric(ior);
    let through=transmission*(1f64-metal);
    let gain=1f64-0.6f64*metal;
    let strength=(sqrt(base)*(1f64-metal)+0.96f64*metal)*(1f64-0.55f64*average);
    let reflection=if base>0f64 || metal>0f64 {
        (0.22f64+0.5f64*metal)*(1f64-0.65f64*average)
    } else { 0f64 };
    return Finish{
        average:average,dielectricF0:base,transmission:through,coverage:1f64-through,
        diffuse:[gain,gain,gain],roughness:[rough(along),rough(across)],
        specular:tint(1f64,1f64,1f64,color,metal),strength:strength,
        reflectionF0:base+(1f64-base)*metal*0.85f64,reflectionStrength:reflection,
        sky:tint(0.6f64,0.78f64,0.97f64,color,metal*0.8f64),
        horizon:tint(0.86f64,0.91f64,0.97f64,color,metal*0.8f64),
        ground:tint(0.21f64,0.23f64,0.28f64,color,metal*0.65f64),
        coatRoughness:rough(coatRough),
        coatStrength:coat*sqrt(dielectric(coatIor))*(1f64-0.35f64*coatRough)
    };
}

// Optical splat stride is twelve, with negative RGB for absent scattering color.
pub fn profile(absorption:f64,scattering:f64,reflection:f64,thickness:f64,
               scatter:List<f64>,scale:f64,mirror:List<f64>,coverage:f64)->List<f64> {
    return [absorption,scattering,reflection,thickness,
            scatter.at_or(0,-1f64),scatter.at_or(1,-1f64),scatter.at_or(2,-1f64),scale,
            mirror.at_or(0,1f64),mirror.at_or(1,1f64),mirror.at_or(2,1f64),coverage];
}
