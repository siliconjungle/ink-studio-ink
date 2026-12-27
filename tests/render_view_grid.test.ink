module Studio.RenderViewGridTests;
import "../src/render_view_grid.ink" as grid;

fn book()->grid.Bands {
    return grid.Bands{a:68f64,b:72f64,c:76f64,d:78f64,p:4f64,q:11f64,r:48f64,s:112f64};
}
fn sheet()->grid.Bands {
    return grid.Bands{a:44f64,b:60f64,c:68f64,d:76f64,p:2f64,q:6f64,r:15f64,s:59f64};
}
fn roundTrip(g:grid.Bands,edge:f64)->Bool {
    var prior:f64=0f64;
    var ok:Bool=true;
    for j in 1..81 {
        let i=f64_from_u32(j);
        let v=grid.bandDistanceCpu(g,i);
        let end=choose(v>edge,edge,v);
        if prior<edge {
            let mid=grid.bandIndexCpu(g,0.5f64*(prior+end),edge);
            ok=ok && v==floor(v) && v>prior && mid==i-0.5f64;
        }
        prior=v;
    }
    return ok && prior>=edge;
}
fn test_native_expanded_rim()->Bool {
    let g=book();
    return grid.bandDistanceCpu(g,60f64)==60f64 && grid.bandDistanceCpu(g,67f64)==67f64 &&
        grid.bandDistanceCpu(g,76f64)==128f64 && grid.bandDistanceCpu(g,78f64)==224f64 &&
        roundTrip(g,128f64) && roundTrip(g,224f64) && roundTrip(g,448f64);
}
fn test_contact_on_partial_cells()->Bool {
    return roundTrip(sheet(),99f64) && roundTrip(sheet(),147f64) && roundTrip(sheet(),480f64) &&
        roundTrip(book(),79f64) && roundTrip(book(),221f64) && roundTrip(book(),327f64);
}
graphics {
    @fragment @location(0)
    fn gridProbe()->Vec4<f32> {
        let g=grid.ViewBands(Vec4<f32>(68.0,72.0,76.0,78.0),Vec4<f32>(4.0,11.0,48.0,112.0));
        return Vec4<f32>(grid.bandDistance(g,67.0)-67.0,grid.bandDistance(g,76.0)-128.0,
            grid.bandIndex(g,121.0,125.0)-75.5,1.0);
    }
}
