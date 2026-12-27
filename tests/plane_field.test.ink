module Studio.PlaneFieldTests;
import "../src/physics_terrain.ink" as t;
import "../src/geometry_math.ink" as m;

fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-10f64;}
fn original(seed:u32,a:f64,b:f64,c:f64,d:f64,e:f64)->Bool {
    let salt=t.plane_salt(seed);
    return near(t.plane_value(salt,-9.25f64,5.58f64),a) && near(t.plane_value(salt,0.73f64,-1.72f64),b) &&
        near(t.plane_value(salt,-2.625f64,-2.625f64),c) && near(t.plane_value(salt,5.824f64,-15.302f64),d) &&
        near(t.plane_value(salt,-30.5f64,0f64),e);
}
// Reference values are from KIT.procedural.fields.simplex({dimension:2,seed}).value(x,y)
// at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn test_scalar_uses_the_original_seed_and_signed_cell_hash()->Bool {
    return original(0,-0.2538426341078339f64,-0.02272206014259565f64,0.32152411471190767f64,
            0.760724381266584f64,-0.27729542260012086f64) &&
        original(183,0.6642066544067943f64,-0.7616499732949785f64,-0.39982166438907246f64,
            -0.2845785561416679f64,0.27729542260012086f64) &&
        original(4294967295,-0.27353526929940164f64,0.5858793901288516f64,-0.17246978256128093f64,
            -0.7032966558582866f64,0.33790080803461153f64);
}
fn test_allocating_derivative_and_fast_value_sample_the_same_surface()->Bool {
    let table=t.lattice(183,2);
    let salt=t.plane_salt(183);
    var same:Bool=salt==table.salt;
    for i in 0..24 {
        let x=(f64_from_u32(i)-12f64)*0.14f64;
        let y=(f64_from_u32(i)-4f64)*0.31f64;
        let full=t.simplex(table,[x,y]);
        if !near(full.value,t.plane_value(salt,x,y)) {same=false;}
    }
    return same;
}
