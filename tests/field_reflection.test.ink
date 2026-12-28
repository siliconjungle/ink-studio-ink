module Studio.FieldReflectionTests;
import "../src/field_reflection.ink" as f;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;
fn close(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-10f64;}
// reflection-plane.js captureView, including non-affine fourth row.
fn mirror(p:f.Plane)->Bool {
    let v=[1f64,0f64,0f64,0.1f64,0f64,0f64,-1f64,0.2f64,0f64,1f64,0f64,0.3f64,2f64,3f64,-1f64,1f64];
    let c=f.captureView(v,p,r.point(1f64,4f64,1f64));
    return f.captureView(v,p,p.at)==None&&f.captureView(v,p,r.point(1f64,0f64,0f64))==None&&
        c.fold(fn(a)=>a.view==f.reflectedView(v,p)&&a.bias==0.001f64&&close(a.equation.at_or(3,0f64),-0.4f64)&&
        close(a.view.at_or(5,0f64),-0.96f64)&&close(a.view.at_or(9,0f64),-0.28f64)&&
        close(a.view.at_or(13,0f64),3.64f64)&&close(a.view.at_or(14,0f64),-1.48f64)&&a.view.at_or(11,0f64)==0.3f64,fn(unit)=>false);
}
fn test_oblique_plane_and_bias()->Bool {
    return f.plane("run",r.point(1f64,2f64,-1f64),r.point(0f64,3f64,4f64),0.001f64,[]).fold(fn(p)=>mirror(p),fn(e)=>false);
}
fn test_box_probe_face_and_falloff()->Bool {
    let b=f.Bounds{min:r.point(-2f64,0f64,0f64),max:r.point(4f64,2f64,6f64),feather:0.8f64};
    let a=r.point(2f64,1f64,3f64);
    let face=f.probeView(a,2);
    let ray=r.point(1f64,0f64,0f64);
    let expected=[-1f64,0f64,0f64,0f64,0f64,0f64,-1f64,0f64,0f64,-1f64,0f64,0f64,2f64,3f64,1f64,1f64];
    var ok:Bool=length(face)==16;
    for i in 0..16 {ok=ok&&close(face.at_or(i,99f64),expected.at_or(i,0f64));}
    return ok&&
        f.probe("pool",a,64,0.05f64,Some(b),None).fold(fn(p)=>f.project(p,b.min,ray)==None&&
        f.project(p,r.point(2f64,0.4f64,3f64),ray).fold(fn(q)=>close(q.influence,0.5f64)&&q.ray.x==2f64&&close(q.ray.y,-0.6f64)&&q.ray.z==0f64,fn(unit)=>false),fn(e)=>false);
}
fn test_proxy_blend_and_ray()->Bool {
    let x=f.Proxy{..f.proxy(0.67f64),probe:Some("a")};
    let ray=f.reflected(r.point(0.4f64,0.3f64,0.5f64),r.point(0f64,0.6f64,0.8f64));
    return f.prepareProxy(Some(x))==Ok(Some(x))&&close(f.planarWeight(x,8.4f64),0.4216766559533525f64)&&
        f.keep(7f64,x.distance)==1f64&&f.keep(12f64,x.distance)==0f64&&ray.x== -0.4f64&&close(ray.y,0.396f64)&&close(ray.z,0.428f64);
}
fn test_detail_axis_and_limits()->Bool {
    let d=f.Detail{..f.detail(),distance:Some(f.Band{lo:2f64,hi:6f64}),rotation:0.35f64};
    let a=f.axis(d,r.point(0f64,1f64,0f64),r.point(0.3f64,0.9f64,0.4f64),r.point(0f64,0f64,1f64));
    let bad=f.Detail{..d,distance:Some(f.Band{lo:1f64,hi:1.000000001f64})};
    return f.prepare(Some(d))==Ok(Some(d))&&f.prepare(Some(bad)).fold(fn(v)=>false,fn(e)=>true)&&
        close(a.x,0.5457594858046323f64)&&close(a.z,-0.8379418736727884f64)&&f.weight(d,4f64)==0.5f64;
}
fn test_planar_filter_order()->Bool {
    let d=f.Detail{..f.detail(),distance:Some(f.Band{lo:2f64,hi:6f64})};
    let taps=f.planar(d,f.Pixel{x:2f64,y:3f64,dx:1f64,dy:-1f64,u:3f64,v:4f64,depth:4f64,blur:0.3f64,scale:2f64});
    let end=f.Tap{x:2f64,y:3f64,gain:0.5f64,cell:6f64};
    let q=taps.at_or(2,end);
    return length(taps)==9&&taps.at_or(0,end).gain==0.3f64&&taps.at_or(1,end).gain==0.064f64&&
        close(q.x,0.5932594655842105f64)&&close(q.y,-1.2089873792210528f64)&&close(q.gain,0.034f64)&&
        close(taps.at_or(4,end).x,3.9121403400793104f64)&&taps.at_or(8,q)==end&&
        f.streak(0f64,0f64,1f64)==[r.point(0f64,0f64,1f64)];
}
fn test_probe_texel_centers_and_corner_tie()->Bool {
    let q=f.Texel{face:2,x:21f64,y:34f64};
    let dir=f.directionFor(q,64);
    let hit=f.coordinates(r.point(2f64,-0.6f64,0f64),64);
    let corner=f.coordinates(r.point(1f64,1f64,-1f64),64);
    return dir==r.point(0.328125f64,1f64,-0.078125f64)&&f.coordinates(dir,64)==q&&
        hit.face==0&&hit.x==31.5f64&&close(hit.y,21.9f64)&&corner==f.Texel{face:0,x:-0.5f64,y:63.5f64};
}
