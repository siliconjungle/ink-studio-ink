module Studio.AuthorUVGuideTests;
import "../src/portauthor_uv.ink" as u;
import "../src/portauthor_uv_guide.ink" as g;
import "../src/portmesh_core.ink" as k;
import "../src/rig.ink" as r;
import "../src/pixel_mask.ink" as m;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;
fn uv(x:f64,y:f64)->k.UV {return k.UV{x:x,y:y};}
fn render(options:g.Options,faces:List<String>)->Result<g.Guide,String> {
    let points=[r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64),r.point(0f64,1f64,0f64)];
    let a=uv(0f64,0f64);
    let b=uv(1f64,1f64);
    let mesh=u.fromTriangles(u.input("panel",points,[0,1,2,0,2,3],[a,uv(1f64,0f64),b,a,b,uv(0f64,1f64)]))?;
    let layout=u.inspect(mesh,[u.atlas(8,5)])?;
    let sel=u.select(layout,"faces",faces)?;
    return g.guide(layout,sel,options);
}
fn panel(mode:String,faces:List<String>)->Result<g.Guide,String> {
    return render(g.Options{..g.defaults(),crop:Some(m.Rect{x:1,y:1,w:5,h:3}),outline:mode,fill:"checker",size:2},faces);
}
fn items(q:j.Json)->List<j.Json> {return j.elements(q).fold(fn(x)=>x,fn(e)=>[]);}
fn marks(q:g.Guide,id:String)->List<j.Json> {
    let frame=items(d.get(q.document,"frames")).at_or(0,j.null());
    return items(d.get(d.get(d.get(frame,"cels"),id),"marks"));
}
fn runs(q:j.Json)->List<List<f64>> {return items(d.get(q,"runs")).map(fn(row)=>items(row).map(fn(n)=>d.number(n)));}
// ee23e527 p04zic-mesh-uv-guides.js, 8x5 atlas cropped before emitting layer runs.
fn matchGuide(q:g.Guide)->Bool {
    let line=marks(q,"uv-outline").at_or(0,j.null());
    let light=marks(q,"uv-fill").at_or(0,j.null());
    let dark=marks(q,"uv-fill").at_or(1,j.null());
    return q.segments==1&&q.scanlines==6&&q.fillPixels==15&&q.outlinePixels==5&&
        d.text(line,"swatch")=="uv-ink"&&runs(line)==[[0f64,0f64,2f64],[1f64,2f64,2f64],[2f64,4f64,1f64]]&&
        d.text(light,"swatch")=="uv-check-light"&&runs(light)==[[0f64,0f64,1f64],[0f64,3f64,2f64],[1f64,1f64,2f64],[2f64,1f64,2f64]]&&
        d.text(dark,"swatch")=="uv-check-dark"&&runs(dark)==[[0f64,1f64,2f64],[1f64,0f64,1f64],[1f64,3f64,2f64],[2f64,0f64,1f64],[2f64,3f64,2f64]];
}
fn test_cropped_checker_and_face_stroke()->Bool {return panel("faces",["f/0","f/1"]).fold(fn(q)=>matchGuide(q),fn(e)=>false);}
fn test_chart_border_follows_selected_faces()->Bool {
    return panel("charts",["f/0","f/1"]).fold(fn(q)=>q.segments==0&&q.outlinePixels==0&&q.fillPixels==15,fn(e)=>false)&&
        panel("charts",["f/0"]).fold(fn(q)=>q.segments==1&&q.outlinePixels==5&&q.scanlines==3,fn(e)=>false);
}
fn test_named_palette_and_solid()->Bool {
    let night=g.Swatch{name:"night",color:"#aAbBcC"};
    let palette=g.Palette{..g.stock(),outline:night,solid:night};
    let result=render(g.Options{..g.defaults(),palette:palette,fill:"solid",outline:"faces"},["f/0","f/1"]);
    return result.fold(fn(q)=>q.fillPixels==40&&q.outlinePixels==28&&q.segments==5&&q.scanlines==10&&
        d.get(q.document,"palette")==j.object([d.member("night",j.text("#aAbBcC"))]),fn(e)=>false);
}
