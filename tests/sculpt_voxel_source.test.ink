module Studio.SculptVoxelSourceTests;
import "../src/sculpt_capture.ink" as s;
import "../src/geometry_voxel_text.ink" as text;
import "../src/geometry_sweep.ink" as sweep;
import "../src/rig.ink" as r;

// ee23e527 kl-vox and makeSculpt. The same parsed grid supplies both
// materials and both placements without mutating its stored defaults.
fn spec()->s.VoxelSpec {
    let parsed=text.parse([text.layer("åb  / .å\nb",2),text.layer("b./å",1)],["å","b"],true,"xo");
    return s.VoxelSpec{..s.voxelSpec(parsed.grid,[None,None]),hard:true,cell:r.point(0.2f64,0.1f64,0.15f64),rounding:0.3f64,res:0.12f64};
}
fn near(x:f64,y:f64)->Bool {return x>y-1e-12f64&&x<y+1e-12f64;}
fn start()->s.Recipe {return s.retain(s.Sculpt{..s.makeSculpt(),res:0.1f64});}
fn both()->Result<Bool,u32> {
    let a=spec();
    let first=s.addVoxels(start(),a,s.voxelAt(r.zero()),s.brush(s.defaults()))?;
    let place=s.Placement{..s.voxelAt(r.zero()),hard:Some(false),cell:Some(r.point(0.12f64,0.12f64,0.12f64))};
    let second=s.addVoxels(first.next,a,place,s.brush(s.Options{..s.defaults(),spacing:0.1f64}))?;
    let points=s.preview(second.next).points;
    return Ok(points.map(fn(xs)=>length(xs))==[68,72,100,100]&&
        near(points.at_or(0,[]).at_or(0,r.zero()).x,-0.27f64)&&
        near(points.at_or(2,[]).at_or(0,r.zero()).y,0.15651647004835142f64)&&
        near(points.at_or(3,[]).at_or(0,r.zero()).z,-0.03648151015559282f64));
}
fn test_spec_then_override()->Bool {return both()==Ok(true);}
fn mixed(path:sweep.Path)->Bool {
    let a=s.retain(s.sweep(s.resume(start()),path,None,s.brush(s.defaults())));
    let b=s.addVoxels(a,spec(),s.voxelAt(r.point(2f64,0f64,0f64)),s.brush(s.defaults()));
    return b.fold(fn(batch)=>s.preview(batch.next).points.map(fn(xs)=>length(xs))==[32,68,72],fn(e)=>false);
}
fn test_sweep_then_voxels_in_one_recipe()->Bool {
    let pts=[r.zero(),r.point(0f64,0f64,0.2f64)];
    return sweep.path(pts,r.point(0f64,1f64,0f64),sweep.defaults(),0f64).fold(fn(path)=>mixed(path),fn(e)=>false);
}
