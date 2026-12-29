module Studio.GeometryBendTests;
import "../src/geometry_bend.ink" as b;
import "../src/geometry_retained.ink" as d;
import "../src/geometry_retained_path.ink" as rail;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;
import "geometry_retained_fixture.ink" as f;

fn pi2()->f64 {return 1.5707963267948966f64;}
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-10f64;}
fn x()->v.Point {return v.point(1f64,0f64,0f64);}
fn request()->b.Request {
    let keys=[b.Key{..b.key(0f64,0f64),ease:"linear"},b.key(2f64,pi2())];
    return b.request("wire",v.zero(),x(),v.point(0f64,1f64,0f64),1f64,keys);
}
fn sample(binding:Result<b.Binding,String>,t:f64)->Result<b.Sample,String> {
    let binding0=binding?;
    return b.sample(binding0,t);
}
fn test_controlled_bend()->Bool {
    let source=f.beam();
    let bind=b.create(source,request());
    let rest=sample(bind,0f64);
    let middle=sample(bind,1f64);
    let tip=sample(bind,2f64);
    let last=sample(bind,3f64);
    let empty=d.document("",[],[]);
    let document=tip.fold(fn(s)=>s.document,fn(e)=>empty);
    let wire=document.splines.at_or(0,d.spline("",[],[]));
    let points=wire.points;
    let root=points.at_or(0,d.point("",x()));
    let end=points.at_or(1,d.point("",v.zero()));
    let angle=middle.fold(fn(s)=>s.report.angle,fn(e)=>0f64);
    return document.attachments==source.attachments && wire.segments==f.wire().segments &&
        root.position==v.zero() && near(angle,pi2()/2f64) &&
        near(end.position.x,1f64/pi2()) && near(end.position.y,1f64/pi2()) &&
        near(end.inHandle.x,0f64) && near(end.inHandle.y,-1f64/3f64) &&
        rest.fold(fn(s)=>s.document==source && s.report.outputRevision==s.report.revision,fn(e)=>false) &&
        last.fold(fn(s)=>s.document==document,fn(e)=>false) && bind.fold(fn(bound)=>bound.duration==2f64,fn(e)=>false);
}
fn test_bent_anchor_and_revision()->Bool {
    let candidate=b.create(f.beam(),b.Request{..request(),revision:Some("d9-jenkdb-9jegyb")});
    let posed=candidate.fold(fn(bind)=>b.sample(bind,2f64),fn(e)=>Err(e));
    let rows=posed.fold(fn(s)=>s.report.attachments,fn(e)=>[]);
    let movement=rows.at_or(0,b.Movement{id:"",segment:"",t:0f64,before:v.zero(),after:v.zero(),distance:0f64});
    return movement.distance>0.2f64 && near(movement.distance,0.2836811318659453f64) && movement.id=="jewel" &&
        movement.segment=="span" && movement.t==0.6f64 && length(rows)==1 &&
        posed.fold(fn(s)=>s.report.restLength==1f64 && near(s.report.posedLength,0.9922157047183561f64) &&
            s.report.outputRevision=="es-12lwnn4-1afxer8" &&
            rail.compile(s.document,None).fold(fn(p)=>rail.anchor(p,"span",0.6f64).fold(fn(a)=>a.p==movement.after,fn(e)=>false),fn(e)=>false),fn(e)=>false);
}
fn test_offset_stretch_and_scope()->Bool {
    let source=d.document("pair",f.guide().splines.concat(f.beam().splines),f.guide().attachments.concat(f.beam().attachments));
    let req=b.Request{..request(),origin:v.point(0f64,-0.25f64,0f64),keys:[b.key(1f64,pi2()),b.key(0f64,0f64)]};
    let result=b.create(source,req).fold(fn(bind)=>b.sample(bind,0.25f64),fn(e)=>Err(e));
    let wire=result.fold(fn(s)=>s.document.splines.at_or(1,f.wire()),fn(e)=>f.wire());
    let blank=d.point("",v.zero());
    let root=wire.points.at_or(0,blank);
    let tip=wire.points.at_or(1,blank);
    return near(root.outHandle.x,0.31288025616152476f64) && near(tip.inHandle.x,-0.3035036269841938f64) &&
        near(tip.inHandle.y,-0.07602370093030657f64) && result.fold(fn(s)=>near(s.report.angle,0.2454369260617026f64) &&
            near(s.report.posedLength,0.9385992389813053f64) && s.report.attachments.map(fn(r)=>r.id)==["jewel"] &&
            s.document.splines.take(1)==f.guide().splines && s.document.attachments==source.attachments,fn(e)=>false);
}
fn test_unusable_bends()->Bool {
    let source=f.beam();
    let req=request();
    let empty="Curve bend needs a spline, frame, reference length and 1 to 256 keys";
    let bind=b.create(source,req);
    return b.create(source,b.Request{..req,revision:Some("stale")})==Err("Curve bend was authored against a different revision") &&
        b.create(source,b.Request{..req,axis:req.toward})==Err("Curve bend direction must differ from its longitudinal axis") &&
        b.create(source,b.Request{..req,length:0f64})==Err(empty) && b.create(source,b.Request{..req,keys:[]})==Err(empty) &&
        b.create(source,b.Request{..req,spline:"missing"})==Err(empty) &&
        b.create(source,b.Request{..req,keys:[b.key(0f64,7f64)]})==Err("Curve bend keys need an angle within one turn") &&
        b.create(source,b.Request{..req,keys:[b.key(1f64,0f64),b.key(1f64,0.1f64)]}).fold(fn(v0)=>false,fn(e)=>true) &&
        sample(bind,-1f64)==Err("Curve bend sample time must be nonnegative") &&
        sample(bind,js.nan())==Err("Curve bend sample time must be nonnegative");
}
