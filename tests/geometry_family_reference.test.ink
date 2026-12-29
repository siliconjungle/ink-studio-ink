module Studio.GeometryFamilyReference;
import "../src/geometry_families.ink" as f;
import "../src/geometry_math.ink" as m;
import "../src/geometry_path.ink" as p;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

// Direct analytic comparisons from tests/curve-families.test.js.
fn xy()->f.Options {return f.Options{..f.defaults(),axis:v.point(0f64,0f64,1f64)};}
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<=1e-11f64;}
fn at(c:f.Curve,u:f64)->v.Point {
    return f.evaluate(c,u).fold(fn(point)=>point,fn(err)=>v.point(js.nan(),js.nan(),js.nan()));
}
fn section(size:f64,k:f64)->f.Section {return f.Section{length:size,curvature:k};}
fn spiral(angle:f64,k:f64,sections:List<f.Section>)->f.Family {
    return f.Family.Clothoid(f.Cornu{heading:angle,startCurvature:k,sections:sections});
}
fn test_straight_clothoid()->Bool {
    let options=f.Options{..xy(),origin:v.point(1f64,2f64,3f64)};
    let line=f.create(f.Recipe{family:spiral(0.3f64,0f64,[section(7f64,0f64)]),options:options});
    let size=line.fold(fn(c)=>c.route.path.rail.distance,fn(err)=>0f64);
    let end=v.point(1f64+7f64*js.cos(0.3f64),2f64+7f64*js.sin(0.3f64),3f64);
    let arc=f.create(f.Recipe{family:spiral(0f64,0.5f64,[section(3.141592653589793f64,0.5f64)]),options:xy()});
    return near(size,7f64) && line.fold(fn(c)=>m.dist(at(c,1f64),end)<1e-11f64,fn(err)=>false) &&
        arc.fold(fn(c)=>m.dist(at(c,1f64),v.point(2f64,2f64,0f64))<1e-11f64,fn(err)=>false);
}
fn euler(c:f.Curve,u:f64)->Bool {
    let h=1e-4f64;
    let a=at(c,u-h);
    let b=at(c,u);
    let z=at(c,u+h);
    let d=v.sub(z,a);
    let expected=0.1f64-0.2f64*u*6f64+0.9f64*6f64*u*u/2f64;
    let first=v.scale(d,1f64/(2f64*h*6f64));
    let second=v.scale(v.add(v.sub(z,v.scale(b,2f64)),a),1f64/(h*h*36f64));
    let curvature=v.cross(first,second).z/js.pow(m.len(first),3f64);
    return m.abs(js.atan2(d.y,d.x)-expected)<=1e-6f64 && m.abs(curvature-(-0.2f64+0.9f64*u))<=2e-5f64;
}
fn test_linear_curvature_law()->Bool {
    let options=f.Options{..xy(),segments:Some(256)};
    let path=f.create(f.Recipe{family:spiral(0.1f64,-0.2f64,[section(6f64,0.7f64)]),options:options});
    let ok=path.fold(fn(c)=>euler(c,0.15f64) && euler(c,0.4f64) && euler(c,0.7f64) && euler(c,0.9f64),fn(err)=>false);
    return ok==true;
}
fn continuous(c:f.Curve,d:f64)->Bool {
    let a=at(c,(d-1e-5f64)/10f64);
    let b=at(c,d/10f64);
    let z=at(c,(d+1e-5f64)/10f64);
    return m.abs(v.dot(m.unit(v.sub(b,a)),m.unit(v.sub(z,b)))-1f64)<=1e-8f64;
}
fn test_sections_join_smoothly()->Bool {
    let sections=[section(2f64,0f64),section(3f64,0.6f64),section(2f64,0.6f64),section(3f64,0f64)];
    let path=f.create(f.Recipe{family:spiral(0f64,0f64,sections),options:xy()});
    let props=path.fold(fn(c)=>c.properties,fn(err)=>None);
    let heading=props.fold(fn(a)=>a.headingEnd,fn(err)=>0f64);
    let extent=props.fold(fn(a)=>a.arcLength,fn(err)=>0f64);
    return near(heading,3f64) && near(extent,10f64) &&
        path.fold(fn(c)=>continuous(c,2f64) && continuous(c,5f64) && continuous(c,7f64),fn(err)=>false);
}
fn test_knot_limits()->Bool {
    let multiple=f.Knot{..f.knot(),p:2f64,q:4f64};
    let dense=f.Knot{..f.knot(),p:9f64,q:10f64};
    let budget=f.Options{..f.defaults(),segments:Some(16)};
    return f.torusKnot(multiple,f.defaults())==Err("Curve: torus knot p/q must be nonzero coprime integers up to 32") &&
        f.torusKnot(dense,budget).fold(fn(rows)=>false,fn(err)=>true);
}
fn test_equal_lissajous_periods()->Bool {
    let a=f.Oscillation{..f.oscillation(),frequency:v.point(3f64,2f64,1f64),phase:v.point(0.2f64,0.4f64,0.6f64)};
    let b=f.Oscillation{..a,frequency:v.point(6f64,4f64,2f64)};
    let first=f.lissajous(a,f.defaults());
    let second=f.lissajous(b,f.defaults());
    return first==second && first.fold(fn(points)=>length(points)>0 && foldl(points,true,fn(pt)=>fn(ok)=>ok &&
        m.abs(pt.x)<=1.6f64+1e-10f64 && m.abs(pt.y)<=0.7f64+1e-10f64 && m.abs(pt.z)<=1.2f64+1e-10f64),fn(err)=>false);
}
fn radial(c:f.Curve,u:f64)->Bool {
    let p0=at(c,u);
    let r=m.len(v.point(p0.x,p0.y,0f64));
    return near(r,0.2f64*js.pow(16f64,u)) && near(p0.z,2f64*u);
}
fn test_logarithmic_height()->Bool {
    let s=f.Spiral{..f.logarithmic(),startRadius:0.2f64,endRadius:3.2f64,turns: -2f64,height:2f64};
    let path=f.create(f.Recipe{family:f.Family.Log(s),options:xy()});
    let ok=path.fold(fn(c)=>radial(c,0f64) && radial(c,0.25f64) && radial(c,0.5f64) && radial(c,0.75f64) && radial(c,1f64),fn(err)=>false);
    return ok==true;
}
fn implicit(c:f.Curve)->f64 {
    var error:f64=0f64;
    for i in 0..100 {
        let point=at(c,f64_from_u32(i)/100f64);
        let x=point.x/2f64;
        let y=point.y;
        error=v.max(error,m.abs(x*x*x*x+y*y*y*y-1f64));
    }
    return error;
}
fn test_implicit_superellipse()->Bool {
    let shape=f.Ellipse{..f.ellipse(),x:2f64,y:1f64,exponent:4f64};
    let curve=f.create(f.Recipe{family:f.Family.Superellipse(shape),options:xy()});
    let error=curve.fold(fn(c)=>implicit(c),fn(err)=>1f64);
    return error<=1e-10f64 && curve.fold(fn(c)=>m.dist(at(c,0.25f64),v.point(0f64,1f64,0f64))<=1e-12f64,fn(err)=>false);
}
fn test_invalid_path()->Bool {
    let samePoint=[v.zero(),v.zero()];
    let nonfinite=[v.point(js.nan(),0f64,0f64),v.point(1f64,0f64,0f64)];
    return p.path(samePoint,p.defaults()).fold(fn(ok)=>false,fn(err)=>true) &&
        p.path(nonfinite,p.defaults()).fold(fn(ok)=>false,fn(err)=>true);
}
fn test_short_spiral()->Bool {
    let s=f.Spiral{..f.logarithmic(),turns:0.01f64};
    let path=f.logSpiral(s,f.defaults());
    let count=path.fold(fn(points)=>length(points),fn(err)=>0);
    return count==9;
}
