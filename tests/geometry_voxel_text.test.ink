module Studio.GeometryVoxelTextTests;
import "../src/geometry_voxel_text.ink" as text;
import "../src/geometry_voxels.ink" as v;

fn test_front_text_repetition_trim_mirror()->Bool {
    let parsed=text.parse([text.layer("åb  / .å\nb",2),text.layer("b./å",1)],["å","b"],true,"xo");
    let a=parsed.grid;
    let grid:List<u32>=[0,2,2,1,0,0,2,1,1, 0,0,0,0,0,0,0,2,2, 0,0,0,0,1,1,2,1,1, 0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0];
    return parsed.keys==["å","b"]&&a.size==v.Size{nx:5,ny:3,nz:3}&&a.values==grid&&a.error==0;
}
fn test_row_separators_and_utf16()->Bool {
    let explicit=text.parse([text.rows(["/a","a"],1)],["a","/"],false,"x");
    let mismatch=text.parse([text.layer("🐟",1)],["🐟"],false,"");
    return explicit.grid.values==[2,1,1,1,1,0,2,0]&&mismatch.grid.size.nx==2&&mismatch.grid.error==55358;
}
