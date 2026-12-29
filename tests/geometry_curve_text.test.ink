module Studio.GeometryCurveTextTests;
import "../src/geometry_curve_text.ink" as t;
import "../src/geometry_curve_source.ink" as c;
import "../src/geometry_families.ink" as f;
import "../src/geometry_path.ink" as p;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;
import "geometry_retained_fixture.ink" as fixture;

fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-10f64;}
fn axis(size:f64)->Result<c.Curve,String> {
    let path=p.path([v.zero(),v.point(size,0f64,0f64)],p.defaults())?;
    return Ok(c.Curve.Path(path));
}
fn settings(curve:c.Curve,size:f64,fit:Bool)->t.Options {
    let o=t.defaults(curve);
    return t.Options{..o,size:size,layout:p.Layout{..o.layout,fit:fit}};
}
fn start(curve:c.Curve,size:f64,lift:f64)->t.Options {
    let o=t.defaults(curve);
    return t.Options{..o,size:size,layout:p.Layout{..o.layout,align:"start",offset:Some(0f64),lift:lift}};
}
fn test_ink_label()->Bool {
    let drawing=axis(10f64).fold(fn(curve)=>t.text(curve,"INK",start(curve,0.5f64,0.2f64)),fn(err)=>Err(err));
    let strokes=drawing.fold(fn(d)=>d.strokes,fn(err)=>[]);
    let counts=strokes.map(fn(row)=>length(row));
    let last=strokes.at_or(6,[]).at_or(8,v.zero());
    return length(strokes)>0 && counts==[5,11,5,34,11,11,9] &&
        m.dist(strokes.at_or(0,[]).at_or(0,v.zero()),v.point(0f64,-0.05f64,0f64))<1e-10f64 &&
        m.dist(last,v.point(1.1833333333333331f64,-0.05f64,0f64))<1e-10f64 &&
        drawing.fold(fn(d)=>near(d.extent,1.1833333333333331f64) && d.width==0.08f64,fn(err)=>false);
}
fn test_empty_and_oversize()->Bool {
    let line=axis(10f64);
    let blank=line.fold(fn(curve)=>t.text(curve,"",t.defaults(curve)),fn(err)=>Err(err));
    let overflow=line.fold(fn(curve)=>t.text(curve,"TOO LONG",settings(curve,10f64,false)),fn(err)=>Err(err));
    let fitted=line.fold(fn(curve)=>t.text(curve,"TOO LONG",settings(curve,10f64,true)),fn(err)=>Err(err));
    let extent=fitted.fold(fn(d)=>d.extent,fn(err)=> -1f64);
    return extent==10f64 && blank==Ok(p.Drawing{strokes:[],width:0.0352f64,extent:0f64}) &&
        overflow==Err("Curve: drawing exceeds open path; reduce size or change offset") &&
        fitted.fold(fn(d)=>near(d.width,0.23645320197044334f64),fn(err)=>false);
}
fn test_two_lines_and_custom_gap()->Bool {
    let drawing=axis(10f64).fold(fn(curve)=>t.text(curve,"a 1\n!",t.Options{..t.defaults(curve),
        size:1f64,gap:Some(0.15f64),width:Some(0.05f64)}),fn(err)=>Err(err));
    let strokes=drawing.fold(fn(d)=>d.strokes,fn(err)=>[]);
    return strokes.map(fn(row)=>length(row))==[49,15,26,8,15,2] &&
        m.dist(strokes.at_or(0,[]).at_or(0,v.zero()),v.point(4.091666666666667f64,0.25f64,0f64))<1e-10f64 &&
        m.dist(strokes.at_or(5,[]).at_or(1,v.zero()),v.point(4.425f64,-1.25f64,0f64))<1e-10f64 &&
        drawing.fold(fn(d)=>near(d.extent,1.8166666666666667f64) && d.width==0.05f64,fn(err)=>false);
}
fn test_label_on_rolled_wire()->Bool {
    let wire=c.create(c.Source.Retained(fixture.rolled()));
    let result=wire.fold(fn(curve)=>t.text(curve,"I",start(curve,0.3f64,0f64)),fn(err)=>Err(err));
    let first=result.fold(fn(d)=>d.strokes.map(fn(line)=>line.at_or(0,v.zero())),fn(err)=>[]);
    return length(first)==3 && m.dist(first.at_or(0,v.zero()),v.point(0f64,0f64,-0.15f64))<1e-10f64 &&
        m.dist(first.at_or(1,v.zero()),v.point(0.05f64,0f64,-0.15f64))<1e-10f64 &&
        m.dist(first.at_or(2,v.zero()),v.point(0f64,0f64,0.15f64))<1e-10f64;
}
fn grid(curve:c.Curve)->t.Options {
    let o=t.defaults(curve);
    return t.Options{..o,size:6f64,gap:Some(2f64),layout:p.Layout{..o.layout,maxStep:100f64,align:"start"}};
}
// All 42 visible glyphs at one world unit per grid cell. The two sums
// give each vertex its one-based weight in authored stroke order.
fn test_alphabet_grid()->Bool {
    let chars="ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,-'!?";
    let drawing=axis(500f64).fold(fn(curve)=>t.text(curve,chars,grid(curve)),fn(err)=>Err(err));
    let strokes=drawing.fold(fn(d)=>d.strokes,fn(err)=>[]);
    var count:f64=0f64;
    var x:f64=0f64;
    var y:f64=0f64;
    for line in strokes {
        for point in line {
            count=count+1f64;
            x=x+count*point.x;
            y=y+count*point.y;
        }
    }
    return length(strokes)==62 && count==282f64 && near(x,6513592f64) && near(y,-2357f64) &&
        drawing.fold(fn(d)=>d.extent==250f64 && d.width==0.96f64,fn(err)=>false);
}
fn test_case_expansion_and_spacing()->Bool {
    let labels=["a🌿b","aßb","aﬀb","aΐb","A\nB"];
    let line=axis(500f64);
    let drawings=labels.map(fn(s)=>line.fold(fn(curve)=>t.text(curve,s,grid(curve)),fn(err)=>Err(err)));
    return drawings.map(fn(d)=>d.fold(fn(x)=>x.extent,fn(err)=>0f64))==[16f64,22f64,22f64,28f64,4f64] &&
        drawings.map(fn(d)=>d.fold(fn(x)=>length(x.strokes),fn(err)=>0))==[4,6,8,4,4];
}
fn test_label_limits()->Bool {
    let icons=foldl(buffer_fill(512,"🌿").freeze(),"",fn(ch)=>fn(s)=>string_concat(s,ch));
    let extra=string_concat(icons,"x");
    let error="Curve: invalid text size or spacing";
    return axis(10f64).fold(fn(curve)=>t.text(curve,icons,t.defaults(curve))==Ok(p.Drawing{strokes:[],width:0.0352f64,extent:0f64}) &&
        t.text(curve,extra,t.defaults(curve))==Err("Curve: text needs at most 512 characters") &&
        t.text(curve,"A",t.Options{..t.defaults(curve),size:js.nan()})==Err(error) &&
        t.text(curve,"A",t.Options{..t.defaults(curve),gap:Some(-1f64)})==Err(error) &&
        t.text(curve,"A",t.Options{..t.defaults(curve),width:Some(0f64)})==Err(error),fn(err)=>false);
}
fn test_interpolated_label()->Bool {
    let input=a.interpolate([v.zero(),v.point(2f64,2f64,0f64),v.point(4f64,0f64,0f64)],a.interpolation());
    let curve=input.fold(fn(i)=>c.create(c.Source.Existing(c.Curve.Interpolated(i))),fn(err)=>Err(err));
    let result=curve.fold(fn(line)=>t.text(line,"INK",settings(line,0.2f64,false)),fn(err)=>Err(err));
    let strokes=result.fold(fn(d)=>d.strokes,fn(err)=>[]);
    return length(strokes)>0 && length(strokes)==7;
}

// Original examples/curve-family.json with the CLI's distance and label.
fn test_clothoid_label()->Bool {
    let ease=f.Section{length:2f64,curvature:0f64};
    let turn=f.Section{length:3f64,curvature:0.6f64};
    let sections=[ease,turn,f.Section{..turn,length:2f64},f.Section{..ease,length:3f64}];
    let spiral=f.Cornu{..f.cornu(),sections:sections};
    let options=f.Options{..f.defaults(),axis:v.point(0f64,0f64,1f64),segments:Some(160)};
    let recipe=f.Recipe{family:f.Family.Clothoid(spiral),options:options};
    let curve=c.create(c.Source.Family(recipe));
    let sample=curve.fold(fn(x)=>p.at(c.path(x),2f64),fn(err)=>Err(err));
    let drawing=curve.fold(fn(x)=>t.text(x,"INK",settings(x,0.22f64,true)),fn(err)=>Err(err));
    let strokes=drawing.fold(fn(x)=>x.strokes,fn(err)=>[]);
    let first=strokes.at_or(0,[]).at_or(0,v.zero());
    let last=strokes.at_or(6,[]).at_or(4,v.zero());
    return sample.fold(fn(x)=>m.dist(x.p,v.point(2f64,0f64,0f64))<1e-10f64,fn(err)=>false) &&
        curve.fold(fn(x)=>!c.path(x).closed && length(c.path(x).rail.points)==161,fn(err)=>false) &&
        strokes.map(fn(row)=>length(row))==[3,6,3,17,6,6,5] &&
        m.dist(first,v.point(4.664182038042168f64,0.5779786457081578f64,0f64))<1e-10f64 &&
        m.dist(last,v.point(5.006808669943853f64,1.0108602964652218f64,0f64))<1e-10f64;
}
