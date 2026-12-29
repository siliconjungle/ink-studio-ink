module Studio.DioramaShapesTest;
import "../src/diorama_shapes.ink" as shapes;
import "../src/portauthor_data_text.ink" as parser;
import "../src/geometry_spatial.ink" as spatial;
import "../src/rig.ink" as r;
import "std:json" as j;

fn read(s:String)->j.Json {return parser.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn near(x:f64,y:f64)->Bool {return x-y<1e-12f64 && y-x<1e-12f64;}
fn probe(source:String,expected:f64)->Bool {
    let p=r.point(0.1f64,0.4f64,0.3f64);
    return shapes.make(read(source),0.09f64).fold(fn(a)=>near(shapes.distance(a,p),expected),fn(e)=>false);
}
fn test_primitive_fields_and_rotated_ellipsoid_envelope()->Bool {
    let a=shapes.make(read("{\"kind\":\"ball\",\"r\":[2,3,1],\"at\":[1,2,3],\"turn\":[1.5707963267948966,0,0]}"),0.09f64);
    let b=spatial.Box{min:r.point(0f64,-1f64,1f64),max:r.point(2f64,5f64,5f64)};
    return a.fold(fn(x)=>x.tight==Some(b)&&near(shapes.distance(x,r.point(0.1f64,0.4f64,0.3f64)),1.0615280319811513f64),fn(e)=>false) &&
        probe("{\"kind\":\"box\",\"half\":[1,2,3],\"at\":[1,2,3],\"round\":0.5}",-0.041742430504415895f64) &&
        probe("{\"kind\":\"regular\",\"shape\":\"d6\",\"r\":1,\"at\":[0,0,0]}",-0.6f64);
}
fn test_lathe_smooth_keys_keep_a_radius_envelope_and_sample_the_top_cap()->Bool {
    let row=read("{\"kind\":\"lathe\",\"at\":[0,0,0],\"r\":[[0,0],[0.25,2],[1,1]],\"h\":4}");
    let shape=shapes.make(row,0.5f64);
    let samples=shape.fold(fn(a)=>shapes.samples(a,0.5f64,shapes.tables(1)),fn(e)=>[]);
    return shape.fold(fn(a)=>a.tight==None&&near(a.model.bound,sqrt(8f64))&&
        near(shapes.distance(a,r.point(0.1f64,0.4f64,0.3f64)),-0.3102177871865295f64),fn(e)=>false) &&
        length(samples)>0 && samples.at_or(length(samples)-1,r.zero()).y==4f64;
}
fn test_tube_uses_cumulative_length_and_excludes_zero_segments_from_envelope()->Bool {
    let row=read("{\"kind\":\"tube\",\"pts\":[[1,0,0],[3,0,0],[3,0,0],[3,1,0]],\"r\":[0.2,1]}");
    let shape=shapes.make(row,0.09f64);
    let empty=shapes.make(read("{\"kind\":\"tube\",\"pts\":[[0,0,0],[0,0,0]],\"r\":1}"),0.09f64);
    return shape.fold(fn(a)=>a.tight.fold(fn(b)=>near(b.min.y,-0.7333333333333334f64)&&b.max==r.point(4f64,2f64,1f64),fn(u)=>false),fn(e)=>false) &&
        empty.fold(fn(a)=>a.tight==None&&a.model.bound==1f64,fn(e)=>false);
}
fn test_gear_extrusion_rectangular_revolution_and_star_puff()->Bool {
    return probe("{\"kind\":\"extrude\",\"at\":[0,0,0],\"depth\":1,\"outline\":{\"gear\":4,\"r\":2}}",-0.2f64) &&
        probe("{\"kind\":\"revolve\",\"at\":[0,0,0],\"outline\":{\"rect\":[2,3]}}",-0.683772233983162f64) &&
        probe("{\"kind\":\"puff\",\"at\":[0,0,0],\"height\":1,\"outline\":{\"star\":5,\"r\":2}}",-0.09811055817835056f64);
}
fn test_ground_disc_uses_seeded_noise_but_the_field_is_a_half_space()->Bool {
    let g=shapes.make(read("{\"kind\":\"ground\",\"rad\":2,\"stretch\":0.8}"),0.55f64);
    let samples=g.fold(fn(a)=>shapes.samples(a,0.55f64,shapes.tables(721)),fn(e)=>[]);
    return g.fold(fn(a)=>shapes.distance(a,r.point(1000f64,-20f64,300f64))== -20f64,fn(e)=>false) &&
        length(samples)==41 && near(samples.at_or(1,r.zero()).x,0.475f64);
}
fn test_regular_and_outline_errors_do_not_produce_placeholder_geometry()->Bool {
    let r1=read("{\"kind\":\"regular\",\"shape\":\"d7\",\"at\":[0,0,0],\"r\":2}");
    let r2=read("{\"kind\":\"puff\",\"outline\":{\"ngon\":1},\"at\":[0,0,0],\"height\":1}");
    return shapes.make(r1,0.1f64)==Err("no regular solid called d7") && shapes.make(r2,0.1f64)==Err("An outline needs at least three vertices");
}
