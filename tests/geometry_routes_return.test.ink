module Studio.GeometryRoutesReturnTests;
import "../src/geometry_routes_return.ink" as t;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn box(a:f64,b:f64,c:f64,d:f64)->List<p.UV> {return [q(a,c),q(b,c),q(b,d),q(a,d)];}
fn start()->p.UV {return q(0f64,0f64);}
fn end()->p.UV {return q(3.05f64,0f64);}
fn first()->List<p.UV> {return [start(),q(1.05f64,0f64)];}
fn base()->t.Options {
    return t.Options{..t.defaults(1.5f64,1.5f64),toeExtension:1.5f64,clearance:0.04f64,maxLength:30f64};
}
fn opposing()->t.Options {
    return t.Options{..base(),maxLength:32f64,endApproach:Some([q(7f64,0f64),q(5.95f64,0f64)])};
}
fn unwrap(raw:Result<t.Outcome,String>)->t.Outcome {return raw.fold(fn(x)=>x,fn(err)=>t.none(err));}
fn path(exit:f64,side:f64,dest:p.UV)->List<p.UV> {
    return [start(),q(-1.54f64,0f64),q(-1.54f64,3.04f64*side),q(exit,3.04f64*side),q(exit,0f64),dest];
}
fn test_free_end()->Bool {
    let open=unwrap(t.fitReturn(first(),end(),base()));
    let wall=box(-0.9f64,3.8f64,-1.9f64,-4f64);
    let alternate=unwrap(t.fitReturn(first(),end(),t.Options{..base(),obstacles:[wall]}));
    return open.status=="ok" && open.points==path(4.59f64,-1f64,end()) && m.abs(open.length-15.29f64)<1e-12f64 &&
        alternate.status=="ok" && alternate.points==path(4.59f64,1f64,end()) && alternate.length==open.length;
}
fn test_opposing()->Bool {
    let pin=q(7f64,0f64);
    let shape=unwrap(t.fitReturn(first(),pin,opposing()));
    let obstruction=box(1f64,6f64,2f64,4f64);
    let alternate=unwrap(t.fitReturn(first(),pin,t.Options{..opposing(),obstacles:[obstruction]}));
    return shape.status=="ok" && shape.points==path(8.54f64,1f64,pin) && m.abs(shape.length-19.24f64)<1e-12f64 &&
        alternate.status=="ok" && alternate.points==path(8.54f64,-1f64,pin) && alternate.length==shape.length;
}
fn test_pins_and_lengths()->Bool {
    let pin=q(0.5f64,0f64);
    let opts=t.Options{..opposing(),endApproach:Some([pin,q(2f64,0f64)])};
    let blocked=unwrap(t.fitReturn(first(),pin,opts));
    let inside=unwrap(t.fitReturn(first(),q(0.6f64,0.2f64),base()));
    let single=unwrap(t.fitReturn(first(),end(),t.Options{..base(),maxLength:2f64}));
    let both=unwrap(t.fitReturn(first(),q(7f64,0f64),t.Options{..opposing(),maxLength:5f64}));
    return blocked.status=="blocked-pin" && inside.status=="blocked-pin" && single.status=="unreachable" &&
        both.status=="unreachable" && unwrap(t.fitReturn(first(),start(),base())).status=="blocked-pin";
}
fn test_direction_and_exits()->Bool {
    let rotated=unwrap(t.fitReturn([q(2f64,4f64),q(2f64,5.05f64)],q(2f64,7.05f64),base()));
    let behind=unwrap(t.fitReturn(first(),q(-3f64,1f64),base()));
    let aligned=unwrap(t.fitReturn(first(),q(-1.54f64,0f64),base()));
    let side=unwrap(t.fitReturn(first(),q(0.5f64,2f64),base()));
    return rotated.points==[q(2f64,4f64),q(2f64,2.46f64),q(5.04f64,2.46f64),q(5.04f64,8.59f64),q(2f64,8.59f64),q(2f64,7.05f64)] &&
        behind.points==[start(),q(-1.54f64,0f64),q(-3f64,1f64)] && aligned.points==[start(),q(-1.54f64,0f64)] &&
        side.points==[start(),q(-1.54f64,0f64),q(-1.54f64,3.54f64),q(0.5f64,3.54f64),q(0.5f64,2f64)];
}
fn test_corners()->Bool {
    let pin=q(6f64,3f64);
    let o=t.Options{..t.defaults(0.4f64,0.4f64),toeExtension:0.5f64,clearance:0.1f64};
    let head=[start(),q(1f64,0f64)];
    let bent=unwrap(t.fitReturn(head.concat([q(1f64,2f64)]),pin,o));
    let loop=head.concat([q(1f64,1f64),q(-2f64,1f64),q(-2f64,0f64)]);
    let blocked=unwrap(t.fitReturn(loop,pin,o));
    let second=t.Options{..o,endApproach:Some([pin,q(6f64,4f64)])};
    let joined=unwrap(t.fitReturn(head,pin,second));
    return bent.points==[start(),q(-0.5f64,0f64),q(-0.5f64,-0.9f64),q(1.9f64,-0.9f64),pin] &&
        blocked.status=="blocked-pin" && joined.points==[start(),q(-0.5f64,0f64),q(-0.5f64,0.9f64),q(6f64,2.5f64),pin] &&
        m.abs(joined.length-8.594027188471824f64)<1e-10f64;
}
fn test_blocked_leads()->Bool {
    let entrance=box(-1f64,-0.5f64,-0.25f64,0.25f64);
    let exit=box(3.3f64,3.4f64,-0.25f64,0.25f64);
    let left=unwrap(t.fitReturn(first(),end(),t.Options{..base(),obstacles:[entrance]}));
    let right=unwrap(t.fitReturn(first(),end(),t.Options{..base(),obstacles:[exit]}));
    let many=unwrap(t.fitReturn(first(),end(),t.Options{..base(),obstacles:buffer_fill(33,exit).freeze()}));
    return left.status=="blocked-pin" && right.status=="blocked-pin" && many.status=="budget";
}
fn test_invalid()->Bool {
    let o=t.Options{..base(),endApproach:Some([q(6.9f64,0f64),q(5.95f64,0f64)])};
    let invalid="Return paths need bounded planar geometry, positive widths and ordered clearances";
    let aligned="An end approach must start at the destination and have bounded planar geometry";
    let line=[q(1f64,1f64),q(2f64,1f64),q(3f64,1f64)];
    return t.fitReturn(first(),q(7f64,0f64),o)==Err(aligned) && t.fitReturn([start(),start()],end(),base())==Err("A return approach needs nonzero spans") &&
        t.fitReturn(first(),end(),t.Options{..base(),halfWidth:0f64})==Err(invalid) &&
        t.fitReturn(first(),end(),t.Options{..base(),clearance:js.nan()})==Err(invalid) &&
        t.fitReturn(first(),end(),t.Options{..base(),obstacles:[line]})==Err("A clearance footprint needs noncollinear samples");
}
