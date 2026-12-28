module TestStudioFormCave;
import "../src/form_cave.ink" as c;
import "../src/rig.ink" as r;
import "../src/geometry_sdf.ink" as sdf;
import "../src/js_math.ink" as m;
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-8f64;}
fn bounds()->c.Box {return c.Box{lo:r.point(-1f64,0f64,-1f64),hi:r.point(1f64,4f64,1f64)};}
fn chamber(p:r.Point)->f64 {return r.min(p.y,2f64-p.y);}
fn short()->c.Drips {return c.Drips{..c.cave(bounds(),1f64),count:2};}
fn cast(p:r.Point,sign:f64,far:f64)->c.Hit {return c.ray(chamber,p,sign,far);}
fn rows(o:c.Drips)->List<c.Pair> {return c.drips(chamber,cast,o);}
fn test_drips_pair_and_join()->Bool {
    let drops=rows(short());
    let columns=rows(c.Drips{..short(),low:2f64,high:2f64});
    return length(drops)==2 && length(columns.filter(fn(q)=>q.joined))==2 &&
        length(drops.filter(fn(q)=>near(q.tite.y,1.589871339611977f64) && near(q.mites.at_or(0,r.zero()).y,0.22557076321341266f64)))==1 &&
        length(columns.filter(fn(q)=>length(q.cones.filter(fn(v)=>near(c.radius(v,0.5f64),0.1968694468820558f64)))==1))==1;
}
fn test_flowstone_fans_from_source_and_stops_at_boundary()->Bool {
    let box=c.Box{lo:r.point(-2f64,0f64,-2f64),hi:r.point(2f64,4f64,2f64)};
    let spec=c.Flow{..c.curtain(box),source:Some(r.point(0f64,4f64,0f64))};
    return near(c.flowstone(spec,r.point(0f64,2f64,0f64),0.07f64),-0.057621314228908996f64) &&
        near(c.flowstone(spec,r.point(2f64,2f64,0f64),0.07f64),0.07f64);
}
fn shelf(p:r.Point)->f64 {return r.max(m.abs(p.y-2f64)-0.1f64,m.abs(p.x)-1f64);}
fn iceCast(p:r.Point,sign:f64,far:f64)->c.Hit {return c.ray(shelf,p,sign,far);}
fn underside(hit:c.Hit,gap:f64)->Option<r.Point> {return c.underside(shelf,hit,gap);}
fn ice(o:c.Ice)->List<c.Icicle> {return c.icicles(underside,iceCast,o);}
fn test_icicles_require_an_edge_and_attach_below_the_shelf()->Bool {
    let o=c.Ice{..c.frost(bounds()),count:4,edge:0.9f64,grow:2f64};
    let row=ice(o);
    let q=row.at_or(0,c.Icicle{root:r.zero(),scale:0f64,yaw:0f64,variant:0,born:0f64});
    return length(row)==4 && near(q.root.y,1.8919f64) && near(q.scale,0.15290360662464342f64) &&
        near(q.born,0.8206282079411933f64) && length(c.iceSamples(q))>0 && length(ice(c.Ice{..o,edge:0f64}))==0;
}
fn flat(p:r.Point)->f64 {return p.y;}
fn floorCast(p:r.Point,sign:f64,far:f64)->c.Hit {return c.ray(flat,p,sign,far);}
fn gravel()->List<c.Pebble> {
    return c.pebbles([r.zero(),r.point(3f64,0f64,0f64)],floorCast,c.Stream{..c.gravel(),count:4});
}
fn test_stream_sorting_sink_and_orientation()->Bool {
    let beds=gravel();
    return length(beds)==4 && length(beds.filter(fn(p)=>near(p.center.x,1.6231967128097982f64) &&
        near(p.center.y,0.04458560724024345f64) && near(p.size,0.15424002298489844f64) &&
        near(p.yaw,0.019866324234629397f64)))==1;
}
fn wall(p:r.Point)->f64 {return 0.07f64;}
fn test_flowstone_samples_only_active_folds()->Bool {
    let box=c.Box{lo:r.point(-2f64,0f64,-2f64),hi:r.point(2f64,4f64,2f64)};
    let spec=c.Flow{..c.curtain(box),source:Some(r.point(0f64,4f64,0f64))};
    return length(c.flowSamples(spec,wall,1f64))==35;
}
fn test_drip_profile_and_growth_front()->Bool {
    let pairs=rows(c.Drips{..short(),count:1,grow:2f64});
    let cones=pairs.map(fn(q)=>q.cones);
    let list=cones.at_or(0,[]);
    let first=list.at_or(0,c.cone(r.zero(),true,0f64,0f64,short(),0f64,0f64,0f64,0f64));
    return near(first.base.y,2.0247158725722447f64) && near(c.growth(first,first.base.y-first.height),2f64) &&
        near(c.radius(first,0.5f64),0.03995513085432567f64) && length(c.coneSamples(first,0.06f64))>0;
}
fn test_pebble_model_follows_surface_normal()->Bool {
    let stones=gravel();
    let q=stones.at_or(0,c.Pebble{center:r.zero(),contact:r.zero(),size:0f64,yaw:0f64,radii:r.zero(),up:r.zero()});
    let tilted=c.Pebble{..q,up:r.point(0.6f64,0.8f64,0f64)};
    let local=sdf.local(c.pebbleModel(tilted),r.add(tilted.center,r.scale(tilted.up,tilted.radii.y)));
    return near(local.y,0.0694080103432043f64) && near(local.x,0f64) && near(local.z,0f64);
}
fn outside(o:c.Drips)->List<c.Pair> {return c.drips(flat,floorCast,o);}
fn test_drips_reject_close_sites_and_open_sky()->Bool {
    let o=c.Drips{..short(),count:4,gap:3f64,mites:false};
    let q=rows(o);
    return length(q)==1 && length(q.filter(fn(p)=>length(p.cones)==1 && length(p.mites)==0))==1 &&
        length(outside(o))==0;
}
