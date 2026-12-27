module Studio.RigCompactTests;
import "../src/rig_compact.ink" as c;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

fn test_channel_endpoints_and_no_carry()->Bool {
    let v=c.read(c.pack(-0.83f64,0.7f64,0.9f64));
    let low=c.read(c.pack(1f64,-2f64,-0.75f64));
    return c.pack(0f64,0f64,0f64)==0 && c.pack(-0.5f64,-0.5f64,-0.25f64)==0x80200400 &&
        v.x== -0.5f64 && v.y==1023f64/2048f64 && v.z==511f64/2048f64 &&
        low.x==1023f64/2048f64 && low.y== -0.5f64 && low.z== -0.25f64;
}
// Pinned SlateFormRig transforms after two seconds on Pearl Shoals.
// Expected vertices use unquantized joint matrices, in sculpt units.
fn test_scaled_hood_inherits_the_head_turn()->Bool {
    let body=c.pack(-0.07668022098367207f64,0.1362596560697824f64,-0.020471267456540487f64);
    let hood=c.pack(0.03815967190742319f64,0.02297057674948811f64,0.05944820969551038f64);
    let shape=c.read(c.pack(-0.016546334997602833f64,-0.02206177999680378f64,0.2f64));
    let p=r.point(0.1f64,0.21f64,-0.16f64);
    let k=shape.y;
    let pin=r.point(0f64,0.052f64,-0.106f64);
    let scale=r.point(1f64+k,1f64-1.14f64*k,1f64+0.51f64*k);
    let child=c.joint(p,pin,hood,scale,1f64);
    let w=1f64+shape.x;
    let q=c.joint(child,r.point(0f64,-0.079f64,-0.003f64),body,r.point(w,1f64/w,w),1f64);
    return body==4119379811 && hood==511801422 &&
        m.dist(q,r.point(0.06744081461354502f64,0.21231243400801542f64,-0.18613846457244373f64))<0.0002f64 &&
        m.dist(c.joint(p,pin,hood,scale,0.35f64),m.lerp(p,child,0.35f64))<1e-9f64;
}
fn test_crest_turn_precedes_bell_contraction()->Bool {
    let one=r.point(1f64,1f64,1f64);
    let p=c.joint(r.point(0.056f64,0.464f64,0.036f64),r.point(0f64,0.319f64,0f64),557797213,one,1f64);
    let width=c.read(3862253408).x;
    let root=r.point(p.x*(1f64+width),0.5f64+p.y*(1f64-0.79f64*width),p.z*(1f64+width));
    return m.dist(c.joint(root,r.zero(),3951697948,one,1f64),
        r.point(0.08713366132396588f64,0.9957289124028507f64,0.022793198516178285f64))<0.00035f64;
}
// Squall's folded right arm at level zero. The tip comes back
// toward the shoulder, so a radial bind loses the terminal segment.
fn test_station_on_returning_arm()->Bool {
    let a=r.point(0.1729f64,-0.3672f64,0.1026f64);
    let b=r.point(0.2559f64,-0.3272f64,0.1405f64);
    let bend=r.point(0.3374f64,-0.264f64,0.154f64);
    let d=r.point(0.3431f64,-0.2196f64,0.078f64);
    let e=r.point(0.2454f64,-0.2746f64,0.0669f64);
    let bind=c.station(m.lerp(d,e,0.66f64),[a,b,bend,d,e]);
    let knot=c.station(e,[a,a,e]);
    return m.abs(bind.u-0.915f64)<1e-9f64 && bind.distance<1e-9f64 && knot.u==1f64;
}
// SlateOctopus arm 1, segment 13, placement 242 at two seconds.
fn test_shoulder_frame_preserves_bent_link_length()->Bool {
    let delta=r.point(0.00053f64,0.01658f64,-0.01292f64);
    let angles=r.point(0.02834533051166728f64,-0.06372596457666582f64,-0.0837238495775019f64);
    let q=c.chord(delta,2.3282917508335257f64,angles);
    let expected=r.point(0.0008260325848516593f64,0.015498521250580129f64,-0.01418510518868574f64);
    return m.dist(q,expected)<1e-9f64 && m.abs(r.dot(q,q)-r.dot(delta,delta))<1e-12f64;
}
