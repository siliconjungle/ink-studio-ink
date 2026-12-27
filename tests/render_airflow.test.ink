module Studio.RenderAirflowTests;
import "../src/render_airflow.ink" as a;
import "../src/rig.ink" as r;
import "../src/studio_linked.ink" as linked;
import "../src/js_math.ink" as m;

// KIT.procedural.airflow.field ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// SlateWind (render/foliage.js e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc).
fn close(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-12f64;}
fn isWind(v:a.Velocity,x:f64,z:f64)->Bool {return close(v.x,x) && close(v.z,z);}
fn field()->a.Field {
    let g=a.Gust{amplitude:0.22f64,period:4.7f64,phase:0f64};
    return a.Field{..a.defaults(),fallback:a.velocity(1.54f64,0.64f64),gust:g};
}
fn at()->a.Site {return a.Site{point:r.point(-2.72f64,1.2f64,3.78f64),time:1.3125f64};}
fn meadow(site:a.Site)->a.Source {
    let x=site.point.x;
    let z=site.point.z;
    let t=site.time;
    let travelling=0.41f64*m.sin(x*0.22f64+z*0.12f64-t*1.78f64);
    let small=0.15f64*m.sin(x*0.51f64-z*0.31f64-t*2.81f64);
    let swell=0.5f64+0.5f64*m.sin(x*0.093f64+z*0.045f64-t*0.82f64);
    let v=0.79f64+0.34f64*swell+travelling+small*(0.48f64+0.52f64*swell);
    return a.Source{..a.source(),localGust:Some(v)};
}
fn test_field()->Bool {
    let s=meadow(at());
    let t=a.inspect(field(),at(),s,fn(ray)=>a.clear());
    return t.fold(fn(v)=>isWind(v.velocity,1.0402472483430867f64,0.4323105447659581f64) &&
        close(v.gust,0.5553635756973765f64) && close(v.wave,1.216293714164806f64),fn(e)=>false) &&
        a.open(field(),at().time,s).fold(fn(v)=>isWind(v,1.8730923198138014f64,0.7784279770654758f64),fn(e)=>false);
}
fn sheltered()->a.Field {
    let c=a.Cover{reach:4f64,strength:0.8f64,spacing:0.5f64,spread:0.25f64};
    return a.Field{..a.defaults(),fallback:a.velocity(2f64,0f64),cover:Some(c)};
}
fn probe()->a.Site {return a.Site{point:r.point(0.1f64,0f64,0f64),time:0f64};}
fn exposed()->a.Source {return a.Source{..a.source(),exposure:0.6f64};}
fn predicate(ray:a.Ray)->a.Hit {return a.hitTest(ray,fn(q)=>q.reach>=1.5f64 && q.origin.z<=0.1f64);}
fn precise(ray:a.Ray)->a.Hit {return if ray.origin.z<=0.1f64 {a.distance(1.5f64)} else {a.clear()};}
fn test_predicate_shelter()->Bool {
    let b=a.inspect(sheltered(),probe(),exposed(),fn(ray)=>predicate(ray));
    return b.fold(fn(v)=>close(v.shelterGain,0.5391601562499999f64) && close(v.velocity.x,0.6469921874999999f64),fn(e)=>false);
}
fn test_precise_shelter()->Bool {
    let d=a.sample(sheltered(),probe(),exposed(),fn(ray)=>precise(ray));
    return d.fold(fn(v)=>isWind(v,0.7078125f64,0f64),fn(e)=>false);
}
fn wind(site:a.Site)->Result<a.Velocity,String> {
    return a.sample(field(),site,meadow(site),fn(ray)=>a.clear());
}
fn test_travel()->Bool {
    let v=a.travel(at().point,-0.35f64,0.61f64,fn(site)=>wind(site));
    return v.fold(fn(w)=>isWind(w,1.168598855594438f64,0.4856514724548314f64),fn(e)=>false);
}
fn test_cloud_travel()->Bool {
    let c=a.cloudTravel(field(),0.61f64,-0.35f64,fn(time)=>a.source());
    return c.fold(fn(w)=>isWind(w,-1.530873930529388f64,-0.6362073477524731f64),fn(e)=>false);
}
fn test_frame()->Bool {
    let f=a.frame(field(),at().time,true);
    let v=a.windOffset(f,at().point,1f64,fn(site)=>wind(site));
    return v.fold(fn(w)=>isWind(w,1.3685412926857923f64,0.5687444333239656f64),fn(e)=>false);
}
fn test_bearing()->Bool {
    let b=a.bearing(field().fallback,43f64);
    let v=wind(a.localSite(b,at()));
    return v.fold(fn(w)=>isWind(a.rotate(b,w),1.339942489566428f64,-1.436912399043612f64),fn(e)=>false);
}
fn test_response()->Bool {
    let pin=a.pinned(a.PinOptions{..a.foliage(1.2f64),phase:1.4f64,channel:"cloth"},0.25f64,Some(0.5f64));
    return pin.fold(fn(v)=>v.k==11 && v.wind && v.cloth && close(v.ph,0.4f64) && v.sp==2.25f64 &&
        close(v.rg,0.3f64) && close(linked.airflowBend(at().time,v.ph,v.sp,v.rg),0.15709427749288327f64),fn(e)=>false) &&
        a.motion(a.velocity(3f64,4f64)).fold(fn(v)=>isWind(v.flex,0.5f64,2f64/3f64),fn(e)=>false) &&
        linked.airflowCloth(4096f64) && !linked.airflowCloth(6144f64);
}

// Captured SlateWind.update calls, node (20,20) of its 32x32 texture,
// plus the root uniform that bypasses that texture on every update.
fn step(previous:a.Clock,t:f64,force:f64,d:Option<f64>)->a.Update {
    return a.update(previous,field().fallback,t,0.0625f64,force,d).fold(fn(v)=>v,
        fn(e)=>a.Update{clock:a.clock(),turn:a.Bearing{cs:0f64,sn:0f64},upload:false,reuse:false,
            time:0f64,step:0f64,fraction:0f64,strength:0f64});
}
fn node(u:a.Update,old:u32)->u32 {
    let p=a.nodePoint(a.velocity(-80f64,-80f64),a.velocity(128f64,128f64),32,32,20,20);
    return a.updateNode(u,p,old,4f64,fn(site)=>wind(site)).fold(fn(v)=>v,fn(e)=>0);
}
fn tree(u:a.Update)->a.Velocity {
    return a.root(u,at().point,fn(site)=>wind(site)).fold(fn(v)=>v,fn(e)=>a.velocity(0f64,0f64));
}
fn test_grid_tick()->Bool {
    let start=step(a.clock(),0f64,1f64,None);
    let same=step(start.clock,0.03f64,1f64,None);
    let next=step(same.clock,0.0625f64,1f64,None);
    let word=node(start,0);
    return word==0x9bc29cc4 && node(same,word)==word && !same.upload && next.reuse &&
        next.clock.uploads==2 && node(next,word)==0x9ac09bc2 &&
        tree(same)==a.velocity(1.2583800554275513f64,0.5229631662368774f64);
}
fn test_grid_direction_and_calm()->Bool {
    let jump=step(a.Clock{tick:1f64,degrees:None,uploads:2},1.3125f64,0.8f64,None);
    let turned=step(jump.clock,1.3125f64,0.8f64,Some(43f64));
    let calm=step(turned.clock,1.3125f64,0f64,Some(43f64));
    return !jump.reuse && node(jump,0)==0x8b9a8a9a && turned.upload && !turned.reuse &&
        node(turned,0)==0x65996598 && tree(turned)==a.velocity(1.0719540119171143f64,-1.1495299339294434f64) &&
        !calm.upload && calm.clock.uploads==4 && isWind(tree(calm),0f64,0f64);
}
fn test_settings_and_bounds()->Bool {
    let zero=a.Cover{..a.shelter(),strength:0f64};
    let g=a.Gust{..field().gust,period:0f64};
    return a.field(a.Field{..field(),cover:Some(zero)}).fold(fn(f)=>f.cover.fold(fn(c)=>false,fn(u)=>true),fn(e)=>false) &&
        a.field(a.Field{..field(),gust:g}).fold(fn(f)=>false,fn(e)=>e=="Gust period is out of range") &&
        a.field(a.Field{..field(),clouds:21f64}).fold(fn(f)=>false,fn(e)=>e=="Cloud wind scale is out of range") &&
        a.motion(a.velocity(-20.01f64,0f64)).fold(fn(v)=>false,fn(e)=>true);
}
fn test_sources_and_clipping()->Bool {
    let s=a.Source{..a.source(),ambient:Some(a.velocity(-3f64,2f64)),regional:Some(a.velocity(20f64,-9f64)),
        localGust:Some(3f64),gust:0f64,exposure:1.2f64};
    let q=a.inspect(field(),at(),s,fn(ray)=>a.clear());
    return q.fold(fn(t)=>isWind(t.velocity,24f64,-24f64) && t.ambient==a.velocity(-3f64,2f64),fn(e)=>false) &&
        a.open(field(),at().time,s).fold(fn(v)=>isWind(v,0f64,0f64),fn(e)=>false);
}
fn test_travel_guards()->Bool {
    let bad=f64_from_bits(9218868437227405312);
    let zero=a.travel(r.zero(),4f64,4f64,fn(site)=>Err("unused"));
    let invalid=a.travel(r.zero(),0f64,bad,fn(site)=>Err("unused"));
    let fail=a.travel(r.zero(),0f64,10f64,fn(site)=>Err("gust"));
    return zero.fold(fn(v)=>isWind(v,0f64,0f64),fn(e)=>false) &&
        invalid.fold(fn(v)=>false,fn(e)=>e=="Wind travel needs finite times") &&
        fail.fold(fn(v)=>false,fn(e)=>e=="gust");
}
fn shelteredWind(site:a.Site)->Result<a.Velocity,String> {
    return a.sample(sheltered(),site,a.source(),fn(ray)=>predicate(ray));
}
fn test_sheltered_offset()->Bool {
    let f=a.frame(sheltered(),1f64,false);
    let q=a.windOffset(f,probe().point,0.6f64,fn(site)=>shelteredWind(site));
    return a.framePoint(f,probe().point)==r.zero() && q.fold(fn(v)=>isWind(v,0.6469921875000001f64,0f64),fn(e)=>false);
}
fn test_deflection()->Bool {
    let q=a.PinOptions{..a.foliage(1.2f64),phase:1.4f64};
    let pin=a.pinned(q,0.25f64,Some(0.5f64)).fold(fn(p)=>p,fn(e)=>a.Pin{k:0,wind:false,cloth:false,ph:0f64,sp:0f64,rg:0f64});
    let motion=a.Motion{velocity:a.velocity(3f64,4f64),flex:a.velocity(0.5f64,2f64/3f64)};
    return isWind(a.deflection(motion,pin,at().time),0.07854713874644164f64,0.10472951832858884f64) &&
        a.pinned(a.foliage(-1f64),1f64,None).fold(fn(v)=>false,fn(e)=>true);
}
