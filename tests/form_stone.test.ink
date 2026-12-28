module TestStudioFormStone;
import "../src/form_stone.ink" as s;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;

fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-9f64;}
fn test_crystal_chips_light_and_growth()->Bool {
    let gem=s.crystal(r.zero(),s.up(),s.Crystal{..s.quartz(),chips:2,glow:0.8f64,grow:2f64,delay:0.2f64});
    let light=s.core(gem);
    let chip=gem.planes.at_or(14,s.plane(r.zero(),0f64));
    return length(gem.planes)==15 && near(chip.d,0.7222455908333887f64) && near(chip.n.y,0.7813509565993982f64) &&
        near(light.b.y,0.8848f64) && near(light.radius,0.132f64) && s.distance(gem,r.zero())<0f64 &&
        near(s.born(gem,r.point(0f64,0.5f64,0f64)),1.307142857142857f64);
}
fn test_cluster_keeps_the_seed_stream_after_random_chips()->Bool {
    let gems=s.cluster(r.zero(),s.up(),s.bunch());
    let last=gems.at_or(8,s.crystal(r.zero(),s.up(),s.quartz()));
    return length(gems)==9 && near(last.at.x,0.17749092062464378f64) &&
        near(last.at.z,0.17083823690459765f64) && near(last.options.height,1.0796703277517103f64) && last.options.chips==1;
}
fn test_geode_cut_and_inward_lining()->Bool {
    let stone=s.geode(s.Geode{..s.nodule(r.zero(),1f64),count:16});
    let first=stone.lining.at_or(0,s.Lining{at:r.zero(),axes:r.identity(),size:0f64,delay:0f64,variant:0});
    return length(stone.lining)==8 && near(first.at.z,-0.5017529285862486f64) && near(first.size,0.22817644171246926f64) &&
        r.dot(first.axes.y,first.at)<0f64 && s.shellDistance(stone.shell,r.zero())>0f64 &&
        s.shellDistance(stone.shell,r.point(0f64,0f64,-0.85f64))<0f64 && s.shellDistance(stone.shell,r.point(0f64,0f64,0.85f64))>0f64;
}
fn test_crystal_clipped_faces_and_bound()->Bool {
    let gem=s.crystal(r.zero(),s.up(),s.Crystal{..s.quartz(),chips:2});
    let shape=s.cut(gem.local);
    let pts=s.surface(shape,gem.at,gem.axes,0.1f64);
    return near(shape.bound,0.9405274151851228f64) && length(pts)==171 &&
        near(pts.at_or(0,r.zero()).y,-0.12f64) && near(pts.at_or(170,r.zero()).y,0.9147070361124627f64);
}
fn test_geode_hollow_and_banded_break_samples()->Bool {
    let o=s.nodule(r.zero(),1f64);
    let pts=s.shellSamples(o,0.2f64);
    let band=s.band(o,r.point(0.84f64,0f64,0f64));
    return length(pts.outer)==393 && length(pts.inner)==182 && length(pts.face)==104 &&
        band.fold(fn(v)=>v==4,fn(unit)=>false) && s.band(o,s.up()).fold(fn(v)=>false,fn(unit)=>true);
}
fn test_cut_geode_stamps_all_three_chip_variants()->Bool {
    let stone=s.geode(s.Geode{..s.nodule(r.zero(),1f64),count:16});
    return length(s.liningSamples(stone))==2442;
}
