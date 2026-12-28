module Studio.VoxelSourceTests;
import "../src/scene_facets.ink" as f;
import "../src/geometry_spatial.ink" as space;
import "../src/rig.ink" as r;

// ee23e527 p80-voxel-surface. X is the fastest changing mask coordinate.
fn grid()->f.Lattice {
    return f.Lattice{min:r.point(-1f64,0f64,0f64),dims:r.point(2f64,2f64,1f64),origin:r.point(1f64,0f64,0f64),
        orientation:r.point(0f64,0f64,r.pi()/2f64),size:r.point(0.5f64,0.25f64,1f64)};
}
fn near(a:f64,b:f64)->Bool {return a>b-1e-12f64&&a<b+1e-12f64;}
fn columns(v:f.Voxels)->Bool {
    return v.cells==4&&v.samples==3&&v.splats==24&&length(v.faces)==12&&
        v.blocks.map(fn(b)=>f.blockKey(b))==["-1/0/0:1/2/1","0/0/0:1/1/1"]&&
        v.blocks.map(fn(b)=>b.center.x)==[0.75f64,0.875f64]&&v.blocks.map(fn(b)=>b.half.y)==[0.225f64,0.1f64]&&
        v.bounds.fold(fn(b)=>near(b.min.x,0.525f64)&&near(b.max.y,0.45f64),fn(u)=>false);
}
fn test_oriented_mask()->Bool {
    return f.fromMask([1,1,1,0],grid(),f.Blocks{..f.blocks(),mode:"columns",gap:0.2f64},3).fold(fn(v)=>columns(v),fn(e)=>false);
}
fn rejected(mask:List<u32>,l:f.Lattice,o:f.Blocks,samples:u32)->Bool {
    return f.fromMask(mask,l,o,samples).fold(fn(v)=>false,fn(e)=>true);
}
fn test_mask_guards()->Bool {
    let mask:List<u32>=[1,1,1,0];
    let o=f.blocks();
    return rejected([0],grid(),o,0)&&rejected([1,1,2,0],grid(),o,0)&&rejected(mask,grid(),o,5)&&
        rejected(mask,f.Lattice{..grid(),min:r.point(0.1f64,0f64,0f64)},o,0)&&
        rejected(mask,f.Lattice{..grid(),min:r.point(9007199254740991f64,0f64,0f64)},o,0)&&
        rejected(mask,grid(),f.Blocks{..o,maxFaces:2},0)&&rejected(mask,grid(),f.Blocks{..o,maxBlocks:2},0);
}
fn domain()->space.Box {
    let q=r.point(0.4f64,0.4f64,0.1f64);
    return space.Box{min:r.scale(q,-1f64),max:q};
}
fn slabs(v:f.Voxels)->Bool {
    return v.cells==72&&v.samples==24&&length(v.blocks)==4&&v.splats==40&&
        v.bounds.fold(fn(b)=>near(b.min.x,-0.4471719477633168f64)&&near(b.max.y,0.1800894204705354f64),fn(u)=>false);
}
fn slabOptions()->f.Blocks {
    let sampling=f.Sampling{..f.sampling(true),orientation:r.point(0f64,0f64,0.45f64)};
    return f.Blocks{..f.blocks(),sampling:sampling,mode:"slabs",axis:2};
}
fn test_rotated_sdf_clips_before_sampling()->Bool {
    let o=slabOptions();
    return f.fromSdf(domain(),o,fn(q)=>q.x+q.y).fold(fn(v)=>slabs(v),fn(e)=>false);
}
fn test_sample_budget_covers_lattice()->Bool {
    let o=slabOptions();
    return f.fromSdf(domain(),f.Blocks{..o,sampling:f.Sampling{..o.sampling,maxSamples:71}},fn(q)=>0f64).fold(fn(v)=>false,fn(e)=>true);
}
