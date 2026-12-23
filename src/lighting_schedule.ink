module StudioLightSchedule;
import "rig.ink" as r;

fn smooth(a:f64,b:f64,x:f64)->f64 {
    let u=r.min(1f64,r.max(0f64,(x-a)/(b-a)));
    return u*u*(3f64-2f64*u);
}
pub fn gain(daylight:f64)->f64 { return 1f64-smooth(0.16f64,0.58f64,daylight); }
pub fn intensity(value:f64,automatic:Bool,dusk:f64)->f64 {
    if automatic { return value*dusk; }
    return value;
}
pub fn weight(power:f64,radius:f64,distance:f64)->f64 { return power*radius/(4f64+distance); }
pub fn contribution(delta:r.Point,distance:f64,radius:f64,power:f64,oriented:Bool,normal:r.Point)->f64 {
    if distance>=radius { return 0f64; }
    let facing=if oriented { smooth(-0.07f64,0.25f64,r.dot(delta,normal)) } else { 1f64 };
    let falloff=1f64-distance/radius;
    return falloff*falloff*power*facing;
}
pub fn accumulate(color:r.Point,tint:r.Point,amount:f64)->r.Point {
    return r.add(color,r.scale(tint,amount));
}
record Transfer { gain:f64, color:r.Point, }
pub fn transfer(power:f64,color:r.Point)->Transfer {
    return Transfer { gain:1f64+0.65f64*power, color:r.scale(color,0.25f64), };
}

// Splat relighting compares the live radiance with the baked illumination.
pub fn direct(normal:r.Point,direction:r.Point,power:f64)->f64 {
    return r.max(0f64,r.dot(normal,direction))*power;
}
pub fn lamp(normal:r.Point,p:r.Point,at:r.Point,reach:f64,reach2:f64,power:f64)->f64 {
    let delta=r.sub(at,p);
    let d2=r.dot(delta,delta);
    if d2>=reach2 { return 0f64; }
    let d=sqrt(d2);
    let facing=if d<1e-7f64 { 1f64 } else { r.max(0f64,r.dot(normal,delta)/d) };
    let falloff=1f64-d/reach;
    return falloff*falloff*facing*power;
}
pub fn factor(ambient:f64,baked:f64,referenceColor:f64,live:f64,sun:f64,tint:f64,localLight:f64,strength:f64)->f64 {
    let before=ambient+baked*referenceColor;
    let after=live+sun*tint+localLight;
    return 1f64+strength*(r.min(4f64,r.max(0f64,sqrt(after/before)))-1f64);
}
