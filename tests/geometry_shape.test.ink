module Studio.GeometryShapeTests;
import "../src/geometry_shape.ink" as s;
import "../src/rig.ink" as v;
import "../src/geometry_math.ink" as m;

// Studio ee23e527, src/kit/k0-math.js and k5-fields.js. Sample the
// returned descriptors at sd(3,4,-1) and sd(...c), then edit their
// public parameters and re-read c and reach as the field systems do.
fn c()->v.Point {return v.point(-1f64,2f64,0.5f64);}
fn p()->v.Point {return v.point(3f64,4f64,-1f64);}
fn axis()->v.Point {return v.point(3f64,-2f64,1f64);}
fn close(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-12f64;}
fn test_all()->Bool {
    let a=s.all();
    let far=v.point(2e10f64,0f64,0f64);
    let f=s.field([s.item(a)],0f64,false);
    return s.sd(a,far)== -1000f64 && s.center(a)==v.zero() && s.reach(a)==1e9f64 &&
        s.near(f,far) && s.evaluate(f,far).w==1f64;
}
fn test_sphere()->Bool {
    let a=s.sphere(c(),2f64);
    let b=s.Shape{..a,c:v.zero(),r:1f64};
    let f=s.field([s.item(b)],0f64,false);
    return s.center(a)==c() && s.reach(a)==2f64 && close(s.sd(a,p()),2.7169905660283016f64) &&
        s.sd(a,c())== -2f64 && s.reach(b)==1f64 && s.evaluate(f,v.point(1f64,0f64,0f64)).w==0f64 &&
        s.near(f,v.point(1.009f64,0f64,0f64)) && !s.near(f,v.point(1.01f64,0f64,0f64));
}
fn test_box()->Bool {
    let h=v.point(2f64,3f64,1f64);
    let a=s.box(c(),h,0.4f64);
    let plain=s.box(c(),h,f64_from_bits(9221120237041090560));
    return s.center(a)==c() && close(s.reach(a),3.741657386773941f64) &&
        close(s.sd(a,p()),2.1632011235952593f64) && close(s.sd(a,c()),-1f64) &&
        plain.rd==0f64 && s.sd(plain,v.add(c(),h))==0f64 &&
        s.reach(s.Shape{..a,h:v.point(0f64,4f64,3f64)})==5f64;
}
fn test_capsule()->Bool {
    let a=s.capsule(c(),v.point(4f64,-2f64,2f64),0.8f64);
    let collapsed=s.Shape{..a,b:c(),r:2f64};
    return s.center(a)==v.point(1.5f64,0f64,1.25f64) && close(s.reach(a),4.088236609491477f64) &&
        close(s.sd(a,p()),3.6779485393857856f64) && s.sd(a,c())== -0.8f64 &&
        s.center(collapsed)==c() && s.reach(collapsed)==2f64 && close(s.sd(collapsed,p()),2.7169905660283016f64);
}
fn test_plane()->Bool {
    let a=s.plane(axis(),0.25f64);
    let tiny=s.plane(v.point(1e-9f64,0f64,0f64),2f64);
    return s.center(a)==v.zero() && s.reach(a)==1e9f64 && close(s.sd(a,p()),-0.24999999999999967f64) &&
        close(s.sd(a,c()),-1.9871980724307587f64) && s.sd(tiny,p())==2f64 &&
        s.sd(s.Shape{..a,n:v.point(2f64,0f64,0f64)},p())==5.75f64;
}
fn test_cone()->Bool {
    let a=s.cone(c(),axis(),0.45f64);
    let up=s.cone(v.zero(),v.zero(),0.45f64);
    return s.center(a)==c() && s.reach(a)==1e9f64 && close(s.sd(a,p()),3.193241496228048f64) &&
        s.sd(a,c())==0f64 && up.axis==v.point(0f64,1f64,0f64) && s.sd(up,up.axis)<0f64;
}
fn test_mix()->Bool {
    let a=s.Item{..s.item(s.sphere(v.zero(),2f64)),color:v.point(1f64,0.5f64,0f64),opacity:0f64,displace:v.point(3f64,1f64,0f64)};
    let b=s.Item{..s.item(s.plane(v.point(0f64,3f64,0f64),0f64)),color:v.point(0f64,0.1f64,1f64),displace:v.point(0f64,1f64,-1f64),invert:true};
    let f=s.field([a,b],2f64,false);
    let out=s.evaluate(f,v.point(1f64,1f64,0f64));
    let shifted=s.Item{..a,shape:s.Shape{..a.shape,c:p()}};
    let changed=s.touch(s.Field{..f,items:[shifted],invert:true});
    let exterior=s.evaluate(changed,v.point(13f64,4f64,-1f64));
    return close(out.w,0.9116116523516815f64) && close(out.color.x,0.4629225385719301f64) &&
        close(out.color.y,0.28516901542877204f64) && close(out.color.z,0.5370774614280699f64) &&
        close(out.opacity,0.5370774614280699f64) && close(out.displace.x,1.9393398282201788f64) &&
        close(out.displace.y,1.3964466094067263f64) && out.displace.z== -0.75f64 &&
        f.version==1 && changed.version==2 && s.evaluate(changed,p()).w==0f64 &&
        exterior==s.Output{w:1f64,color:a.color,opacity:0f64,displace:v.zero()};
}

fn test_moving_capsule()->Bool {
    let cap=s.capsule(c(),v.point(4f64,-2f64,2f64),0.8f64);
    let old=s.field([s.item(cap)],0.125f64,false);
    let moved=s.Shape{..cap,a:v.point(6f64,4f64,-1f64),b:v.point(8f64,4f64,-1f64),r:3f64};
    let next=s.touch(s.Field{..old,items:[s.item(moved)]});
    return !s.near(old,p()) && s.evaluate(old,p()).w==0f64 &&
        s.near(old,v.zero()) && s.evaluate(old,v.zero()).w==0f64 &&
        s.center(moved)==v.point(7f64,4f64,-1f64) && s.reach(moved)==4f64 &&
        next.version==2 && s.near(next,p()) && s.evaluate(next,p()).w==0.5f64;
}
