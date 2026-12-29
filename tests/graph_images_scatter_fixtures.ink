module Studio.GraphImageScatterFixtures;
import "../src/graph_images.ink" as g;
import "../src/graph_images_scatter.ink" as a;
import "graph_images_fixtures.ink" as f;

fn plane(data:List<f64>,width:u32,channels:u32,s:g.Settings)->g.Image {
    let grid=g.raster(width,quot_or(length(data),width*channels,0),channels,data);
    return f.image(g.declare(grid,g.Settings{..s,precision:Some("float32")}));
}
fn ids(data:List<f64>)->g.Image {return plane(data,4,1,g.settings("data"));}
fn input()->a.Inputs {
    let id=ids([1f64,1f64,2f64,0f64,3f64,3f64,2f64,0f64]);
    let kinds=ids([1f64,1f64,2f64,0f64,1f64,1f64,2f64,0f64]);
    let uv=[0.25f64,0.5f64,0.75f64,0.5f64,0.25f64,0.5f64,0f64,0f64,
        0.25f64,0.5f64,0.75f64,0.5f64,0.75f64,0.5f64,0f64,0f64];
    let coords=plane(uv,4,2,g.Settings{..g.settings("data"),units:Some("uv")});
    let coverage=plane([1f64,0.5f64,1f64,0f64,1f64,0.25f64,1f64,0f64],4,1,g.settings("mask"));
    let height=plane(buffer_fill(8,0.75f64).freeze(),4,1,g.Settings{..g.settings("height"),units:Some("mm")});
    let normal=f.image(g.uniform([0.5f64,0.5f64,1f64],4,2,g.Settings{..g.settings("normal"),precision:Some("unorm8")}));
    let placements=[a.placement(1,1),a.placement(2,2),a.placement(3,1),a.placement(4,2)];
    return a.Inputs{..a.inputs(id,kinds,coords,coverage),height:Some(height),normal:Some(normal),
        layout:Some(a.Layout{placements:placements,attributes:[]})};
}
fn empty()->a.Surface {return a.packet(a.inputs(f.empty(),f.empty(),f.empty(),f.empty()));}
fn field(result:Result<a.Surface,String>)->a.Surface {return result.fold(fn(v)=>v,fn(e)=>empty());}
fn fixture()->a.Surface {return field(a.surface(input()));}
fn select(ids:List<u32>)->a.Query {return a.Query.Filter(a.Options{..a.options(),instanceIds:Some(ids)});}
fn result(value:Result<a.Mask,String>)->a.Mask {
    return value.fold(fn(v)=>v,fn(e)=>a.Mask{value:f.empty(),selection:a.selection([0])});
}
