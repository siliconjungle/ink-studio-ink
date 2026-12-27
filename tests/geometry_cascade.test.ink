module TestStudioGeometryCascade;
import "../src/geometry_cascade.ink" as c;
import "../src/js_math.ink" as m;

fn close(a:f64,b:f64)->Bool {return m.abs(a-b)<0.00000001f64;}
fn test_lip_rejects_short_drops_shallow_slopes_and_coincident_handles()->Bool {
    let edge=c.lip(0.6f64,-0.8f64,2f64);
    return close(edge.u,0.6f64) && close(edge.v,-0.8f64) && edge.drop==2f64 &&
        c.lip(0f64,0.0009f64,12f64).drop==0f64 && c.lip(0f64,1.01f64,2f64).drop==0f64 &&
        c.lip(0.3f64,0.4f64,1.99f64).drop==0f64;
}
fn test_signed_flow_components_round_before_length()->Bool {
    return close(c.speed(0.012445907856286074f64,0.9999225466893087f64,1.358f64),1.359464795884763f64) &&
        close(c.speed(0f64,-1f64,1.44f64),1.44140625f64) && close(c.speed(0f64,1f64,1.46f64),1.4609375f64);
}
fn arc(drop:f64,scale:f64,rows:u32,run:f64)->Bool {
    let line=c.profile(drop,scale);
    var last:c.Node=line.at_or(0,c.node(0f64,0f64,0f64));
    var distance:f64=0f64;
    for q in line {
        let x=q.d-last.d;
        let y=q.h-last.h;
        distance=distance+sqrt(x*x+y*y)*choose(scale>0f64,scale,1f64);
        last=q;
    }
    return length(line)==rows && close(distance,run);
}
// Every 53rd vertex of the original SlateLayout.cascade.
fn test_two_veil_drops_and_lost_river_rolled_toe()->Bool {
    return arc(11.91796875f64,0f64,47,13.196112289726516f64) &&
        arc(14.318359375f64,0f64,55,15.596503298253893f64) &&
        arc(3.77291125f64,1.12f64,27,5.712495242387744f64);
}
