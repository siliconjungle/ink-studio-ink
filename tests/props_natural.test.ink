module Studio.PropsNaturalTest;
import "../src/props_natural.ink" as n;
import "../src/props_starter.ink" as s;
import "../src/props_ground.ink" as g;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

// kpx-pixel.js via kpy-props.js at ee23e527, with scene pixel size 0.05.
fn rock()->s.Facet {
    return s.Facet{size:r.point(0.20625000000000002f64,0.1375f64,0.17875000000000002f64),faces:7,seed:320,
        top:"moss",tilt:0.2f64,edge:1f64};
}
fn tuft()->s.Canopy {
    return s.Canopy{size:r.point(0.185565429784474f64,0.15701690212532415f64,0.185565429784474f64),
        lobes:2,cluster:3f64,bump:1f64,seed:631};
}
fn test_facet_matches_sunlit_edge_and_face_normal()->Bool {
    let shape=n.rock(rock(),0.05f64);
    let center=r.point(-0.84f64,0.175f64,1.325f64);
    let q=r.sub(r.point(-0.75952173909106f64,0.31604891818045505f64,1.5348283350948544f64),center);
    let edge=n.facing(shape,q,g.field().sun);
    let dark=n.facing(shape,q,r.scale(g.field().sun,-1f64));
    let side=n.facing(shape,r.point(0.09f64,-0.035f64,0.07f64),g.field().sun);
    return length(shape.planes)==7 && shape.top=="moss" && shape.edge==0.05f64 &&
        edge.highlight==0.28f64 && dark.highlight==0f64 &&
        m.dist(edge.normal,r.point(-0.5594572288461331f64,0.5110028116789977f64,0.6525976827632504f64))<1e-13f64 &&
        m.dist(side.normal,r.point(0.5507859315932458f64,-0.2963054156370898f64,0.7802806919455918f64))<1e-13f64;
}
fn test_canopy_cluster_has_a_seeded_offset_and_rounded_leaf_normals()->Bool {
    let rows=n.lobes(tuft(),r.point(-0.84f64,0.23419411063659937f64,1.325f64),0.05f64);
    let lobe=rows.at_or(1,n.Lobe{center:r.zero(),radii:r.identity().x,cell:1f64,amp:0f64,seed:0f64});
    let at=r.add(lobe.center,r.point(0.09f64,-0.035f64,0.07f64));
    let normal=n.leafNormal(lobe,at,false);
    return length(rows)==2 && lobe.amp==0.05f64 &&
        m.dist(lobe.center,r.point(-0.7604217485150884f64,0.1963009210165796f64,1.3629001392705715f64))<1e-13f64 &&
        m.dist(normal,r.point(0.5620878452974606f64,-0.6878691852336466f64,0.45923113807194865f64))<1e-12f64 &&
        m.dist(n.leafNormal(lobe,at,true),normal)>0.01f64 && m.abs(n.distance(lobe,at)-0.03127873713972578f64)<1e-12f64;
}
fn test_zero_shape_seeds_select_distinct_defaults()->Bool {
    let a=rock();
    let b=tuft();
    return n.rock(s.Facet{..a,seed:0},0.05f64)==n.rock(s.Facet{..a,seed:3},0.05f64) &&
        n.lobes(s.Canopy{..b,seed:0},r.zero(),0.08f64)==n.lobes(s.Canopy{..b,seed:1},r.zero(),0.08f64);
}
