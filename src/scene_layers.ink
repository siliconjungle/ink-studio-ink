module Studio.SceneLayers;
import "scene_mesh.ink" as m;
import "sprite_surface.ink" as sprite;
import "geometry_spatial.ink" as spatial;
import "geometry_profile.ink" as p;

// SceneMeshes.layer is already tinted and masked. Keep UVs, topology and
// atlas revisions intact for the surface renderer. Pixels are packed ABGR.
record Mesh {id:String,geometry:m.Mesh,atlas:sprite.Atlas,}
record Layers {meshes:List<Mesh>,surfaces:List<sprite.Mesh>,}
pub fn empty()->Layers {return Layers{meshes:[],surfaces:[]};}
fn valid(data:m.Mesh,a:sprite.Raster)->Bool {
    if length(data.tri)==0||length(data.tri)>750000||length(data.uvs)*3!=length(data.pos)*2 {return false;}
    if !foldl(data.uvs,true,fn(x)=>fn(b)=>b&&x>=0f64&&x<=1f64) {return false;}
    return a.width>0&&a.height>0&&a.width<=2048&&a.height<=2048&&sprite.packed(a);
}
pub fn prepare(l:Layers)->Result<Layers,String> {
    var ids:List<String>=[];
    var count:u32=0;
    var texels:u32=0;
    var issue:Bool=length(l.meshes)>32;
    var rows:Buffer<Mesh>=Buffer.empty();
    for v in l.meshes {
        let a=v.atlas.image;
        let q=m.indexed(v.geometry);
        let data=q.fold(fn(x)=>x,fn(e)=>m.source([],[]));
        let duplicate=foldl(ids,false,fn(s)=>fn(any)=>any||v.id==s);
        issue=issue||v.id==""||duplicate||!valid(data,a);
        count=count+length(data.tmat);
        texels=texels+length(a.pixels);
        ids=ids.concat([v.id]);
        rows=rows.push(Mesh{..v,geometry:data});
    }
    if issue||count>500000||texels>16777216 {return Err("Expected unique, bounded UV scene meshes and matching RGBA layers");}
    return Ok(Layers{..l,meshes:rows.freeze()});
}
fn hex(word:u32)->u32 {return (word & 255)*65536+(word & 65280)+(wrapping_shr(word,16) & 255);}
pub fn palette(l:Layers,bg:u32)->List<u32> {
    var counts:Map<u32,u32>=Map.empty();
    for v in l.meshes {
        let data=v.atlas.image.pixels;
        let step=quot_or(length(data)+4095,4096,1);
        for i in p.indices(quot_or(length(data)+step-1,step,0)) {
            let pixel=data.at_or(i*step,0);
            let color=hex(pixel);
            if pixel>=16777216&&color!=bg {let n=counts.get_or(color,0)+1;counts=counts.set(color,n);}
        }
    }
    var keys:Buffer<spatial.SortKey>=Buffer.empty();
    let colors=counts.keys();
    for k in colors {
        keys=keys.push(spatial.SortKey{value: -f64_from_u32(counts.get_or(k,0)),rank:f64_from_u32(k),slot:k});
    }
    return spatial.order(keys.freeze()).take(64);
}
