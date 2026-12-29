module Studio.GeometryRoutesProjectedTests;
import "../src/geometry_routes_projected.ink" as t;
import "../src/geometry_routes_paint.ink" as paint;
import "../src/geometry_routes_perspective.ink" as view;
import "../src/geometry_routes_camera.ink" as camera;
import "../src/geometry_routes_stations.ink" as station;
import "../src/geometry_routes_raster.ink" as raster;
import "../src/geometry_routes.ink" as r;
import "../src/render_outputs.ink" as output;
import "../src/geometry_profile.ink" as p;
import "../src/rig.ink" as v;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "std:binary64_decimal" as digits;

fn q(x:f64,y:f64,z:f64)->v.Point {return v.point(x,y,z);}
fn image(raw:Result<paint.Image,String>)->paint.Image {return raw.fold(fn(a)=>a,fn(e)=>t.emptyImage());}
fn color(hex:String)->paint.Image {return image(paint.rows(["0"],[hex]));}
fn copper()->paint.Image {return color("#a05030");}
fn bed()->t.Strip {return t.strip("bed",0);}
fn line(run:f64)->List<v.Point> {return [v.zero(),q(0f64,0f64,run)];}
fn cameraAt(y:f64,z:f64)->camera.Options {
    return camera.Options{..camera.defaults(),at:Some(q(0f64,y,z)),target:Some(q(0f64,y,z+1f64)),
        fov:v.pi()/2f64,near:0.4f64,far:100f64};
}
fn initial()->camera.Options {return cameraAt(2f64,0f64);}
fn empty()->t.Model {
    return t.Model{length:0f64,track:station.Track{length:0f64,rows:[]},images:[],ribbons:[],attachments:[],owners:[]};
}
fn unwrap(raw:Result<t.Model,String>)->t.Model {return raw.fold(fn(a)=>a,fn(e)=>empty());}
fn blank()->view.Frame {
    let data=output.Inputs{width:0,height:0,rgba:[],depth:[],ids:[],uv:[],owners:[],camera:None};
    return view.Frame{output:output.Frame{source:data,names:[]},placements:[]};
}
fn visible(raw:Result<view.Frame,String>)->view.Frame {return raw.fold(fn(a)=>a,fn(e)=>blank());}
fn pixels(ids:List<u32>,owner:u32)->u32 {return foldl(ids,0,fn(id)=>fn(n)=>if id==owner {n+1} else {n});}
fn placed(frame:view.Frame)->raster.Placement {
    return frame.placements.at_or(0,raster.Placement{id:"",cel:99,rect:[],projectedPixels:0f64,visiblePixels:0});
}
fn stripes(step:Option<f64>)->t.Model {
    let texture=image(paint.rows(["01","10","00","11"],["#a05030","#bfe2c0"]));
    let strip=t.Strip{..bed(),repeat:8f64,scroll:2f64};
    let options=t.Options{..t.defaults([texture],[strip]),width:t.constant(12f64),step:step};
    return unwrap(t.fromPoints(line(70f64),options));
}
fn test_depth()->Bool {
    let frame=visible(view.render(stripes(None),64,48,initial(),0f64));
    let first=frame.output.source;
    let i:u32=32*64+32;
    let z=48f64/8.5f64;
    let u=0.5f64+0.5f64*z/24f64/12f64;
    let table:List<Option<output.Owner>>=[None,Some(output.Owner{id:"bed",kind:"strip"})];
    return pixels(first.ids,1)==1202 && m.abs(first.depth.at_or(i,0f64)-z)<1e-8f64 &&
        m.abs(first.uv.at_or(2*i,0f64)-u)<1e-8f64 && m.abs(first.uv.at_or(2*i+1,0f64)-z/8f64)<1e-8f64 &&
        first.depth.at_or(0,0f64)==js.infinity() && first.rgba.at_or(0,1)==0 && first.owners==table;
}
fn test_strip()->Bool {
    let first=visible(view.render(stripes(None),64,48,initial(),0f64)).output.source;
    let dense=stripes(Some(2f64));
    let subdivided=visible(view.render(dense,64,48,initial(),0f64)).output.source;
    let moving=visible(view.render(dense,64,48,initial(),1f64)).output.source;
    let i:u32=2*(32*64+32)+1;
    return first.ids==subdivided.ids && moving.ids==first.ids && moving.rgba!=first.rgba &&
        m.abs(moving.uv.at_or(i,0f64)-first.uv.at_or(i,0f64)+0.25f64)<1e-8f64 && pixels(moving.ids,1)==1202;
}
fn test_picking()->Bool {
    let source=visible(view.render(stripes(None),64,48,initial(),0f64)).output;
    let hit=output.pick(source,32f64,32f64).fold(fn(a)=>a,fn(e)=>None);
    let world=q(1f64/8.5f64,0f64,48f64/8.5f64);
    let good=hit.fold(fn(a)=>a.owner.id=="bed" && a.position.fold(fn(point)=>m.dist(world,point)<1e-9f64,fn(u)=>false),fn(u)=>false);
    let small=visible(view.render(stripes(None),16,12,initial(),0f64)).output;
    return good && output.pick(source,0f64,0f64)==Ok(None) && output.create(small.source)==Ok(small);
}
fn crest()->t.Model {
    let points=[v.zero(),q(0f64,0f64,6f64),q(0f64,5f64,15f64),q(0f64,0f64,22f64),q(0f64,0f64,70f64)];
    let route=r.polyline(points,r.upward());
    let d=r.closest(route,q(0f64,0f64,25f64)).t*route.length;
    let small=image(paint.rows([".0.","000",".0.",".0.",".0.",".0.",".0."],["#fff2c0"]));
    let large=image(paint.rows([".000.","00100",".000.","..0..","..0..","..0..","..0..","..0..","..0.."],["#fff2c0","#ff4430"]));
    let sizes=[t.Size{..t.size(1),native:true},t.Size{..t.size(2),native:true,minPixels:22f64}];
    let post=t.Prop{..t.prop("signal",d,sizes),height:7f64};
    let o=t.Options{..t.defaults([copper(),small,large],[bed()]),width:t.constant(8f64),step:Some(9f64),props:[post]};
    return unwrap(t.create(route,o));
}
fn test_crest()->Bool {
    let model=crest();
    let behind=placed(visible(view.render(model,80,64,initial(),0f64)));
    let partial=placed(visible(view.render(model,80,64,cameraAt(6f64,12f64),0f64)));
    let frame=visible(view.render(model,80,64,cameraAt(1.4f64,22f64),0f64));
    let near=placed(frame);
    let source=frame.output.source;
    return behind.cel==0 && behind.visiblePixels==0 && behind.rect==[39f64,28f64,3f64,7f64] &&
        partial.visiblePixels==5 && partial.rect==[39f64,40f64,3f64,7f64] && near.cel==1 &&
        near.rect==[38f64,38f64,5f64,9f64] && near.visiblePixels==17 && near.id=="signal" &&
        pixels(source.ids,2)==17 && pixels(source.rgba,4281353471)==1 && pixels(source.ids,1)==1981;
}
fn bend()->t.Model {
    let points=[v.zero(),q(0f64,0f64,10f64),q(8f64,2f64,19f64),q(10f64,0f64,37f64)];
    let clear=image(paint.rows([".0"],["#989fb0"]));
    let screen=t.Strip{..t.strip("screen",1),lift:p.uv(0.6f64,0.6f64),repeat:3f64};
    let size=t.Size{..t.size(2),pivot:Some(p.uv(0f64,1f64))};
    let marker=t.Prop{..t.prop("marker",0.5f64,[size]),offset:-0.01f64,height:60f64};
    let base=t.defaults([copper(),clear,color("#fff2c0")],[bed(),screen]);
    return unwrap(t.fromPoints(points,t.Options{..base,width:[p.uv(0f64,4f64),p.uv(10f64,8f64)],props:[marker]}));
}
fn sample(row:Result<station.Sample,String>)->station.Sample {
    return row.fold(fn(a)=>a,fn(e)=>station.Sample{point:v.zero(),distance:0f64,width:0f64});
}
fn test_bend()->Bool {
    let route=bend();
    let elevated=sample(t.sample(route,5f64,0f64,1f64));
    let outer=sample(t.sample(route,5f64,2f64,0f64)).point;
    let end=sample(t.sample(route,route.length+3f64,0f64,0f64));
    let join=sample(t.sample(route,10f64,0f64,0f64));
    let center=station.Sample{distance:5f64,point:q(0f64,1f64,5f64),width:6f64};
    return elevated==center && outer.x==2f64 && outer.z<5f64 && m.abs(outer.z-4.493067570201284f64)<1e-12f64 &&
        join.width==8f64 && end.distance==route.length && m.abs(route.length-40.427422774022304f64)<1e-12f64;
}
fn test_cutout()->Bool {
    let frame=visible(view.render(bend(),48,36,initial(),0f64));
    let ids=frame.output.source.ids;
    let marker=placed(frame);
    let depth=frame.output.source.depth;
    return pixels(ids,1)==171 && pixels(ids,2)==44 && pixels(ids,3)==864 && marker.visiblePixels==864 &&
        marker.rect==[24f64,-2068f64,2158f64,2158f64] && m.abs(marker.projectedPixels-2158.436883351651f64)<1e-9f64 &&
        foldl(depth,true,fn(z)=>fn(ok)=>ok && (z==js.infinity() || (z>=0.39999f64 && z<=100.00001f64)));
}
fn prepared()->t.Model {
    let texture=image(paint.raster(1,1,[17f64,34f64,68f64,255f64],4,None));
    return unwrap(t.fromPoints(line(10f64),t.defaults([texture],[bed()])));
}
fn test_prepared()->Bool {
    let model=prepared();
    let first=visible(view.render(model,40,30,initial(),0f64)).output;
    let grid=output.image(first);
    let last=visible(view.render(model,40,30,camera.Options{..camera.defaults(),distance:10f64},0f64)).output.source;
    return grid.w==40 && grid.h==30 && grid.alpha && grid.pixels.at_or(736,0)==4282655249 &&
        pixels(first.source.ids,1)==228 && pixels(last.ids,1)==0 && pixels(last.ids,0)==1200;
}
fn alpha(a:f64)->paint.Image {return image(paint.raster(1,1,[255f64,0f64,17f64,a],4,None));}
fn sign(id:String,distance:f64,height:f64,index:u32)->t.Prop {
    return t.Prop{..t.prop(id,distance,[t.size(index)]),height:height};
}
fn test_front_to_back()->Bool {
    let o=t.defaults([copper(),color("#fff2c0"),alpha(127f64)],[bed()]);
    let props=[sign("far",8f64,2f64,1),sign("near",4f64,2f64,1),sign("same",4f64,2f64,1),
        sign("tiny",8f64,0.3f64,1),sign("hole",2f64,1f64,2),sign("before",0.2f64,1f64,1)];
    let model=unwrap(t.fromPoints(line(10f64),t.Options{..o,props:props}));
    let frame=visible(view.render(model,32,24,initial(),0f64));
    let rows=frame.placements;
    let ids=frame.output.source.ids;
    return rows.map(fn(row)=>row.id)==["hole","near","same","far"] && rows.map(fn(row)=>row.visiblePixels)==[0,36,0,0] &&
        pixels(ids,0)==606 && pixels(ids,1)==126 && pixels(ids,3)==36 && ids.at_or(397,0)==3;
}
fn test_alpha_cutoff()->Bool {
    let o=t.defaults([copper(),alpha(127f64),alpha(128f64)],[t.strip("low",1),t.strip("bright",2),bed()]);
    let path=unwrap(t.fromPoints(line(10f64),o));
    let source=visible(view.render(path,32,24,initial(),0f64)).output.source;
    return pixels(source.ids,1)==0 && pixels(source.ids,2)==150 && pixels(source.ids,3)==0 &&
        source.ids.at_or(461,0)==2 && source.rgba.at_or(461,0)==4279304447;
}
fn test_clipping()->Bool {
    let o=t.Options{..t.defaults([copper()],[bed()]),width:t.constant(8f64),step:Some(0.9f64)};
    let path=unwrap(t.fromPoints(line(10f64),o));
    let clip=camera.Options{..initial(),near:4f64,far:7f64};
    let frame=visible(view.render(path,32,24,clip,0f64)).output.source;
    let finite=frame.depth.filter(fn(z)=>is_finite(z));
    let lo=foldl(finite,js.infinity(),fn(z)=>fn(n)=>js.min(z,n));
    let hi=foldl(finite,0f64,fn(z)=>fn(n)=>js.max(z,n));
    return length(finite)==54 && pixels(frame.ids,1)==54 && frame.ids.at_or(489,0)==1 &&
        m.abs(lo-4.363636363636364f64)<1e-10f64 && m.abs(hi-6.857142857142858f64)<1e-10f64;
}
fn followCamera()->camera.Options {
    let behind=camera.Options{..camera.defaults(),distance:1.2f64,offset:0.5f64,elevation:2f64,lookAhead:8f64};
    return camera.Options{..behind,lookElevation:Some(1f64),fov:1.1f64,near:0.4f64,far:100f64};
}
fn curve(x:f64)->v.Point {return q(2f64*x*x,0.5f64*x,10f64*x);}
fn interval(values:List<f64>,a:f64,b:f64)->Bool {
    let finite=values.filter(fn(z)=>is_finite(z));
    let lo=foldl(finite,js.infinity(),fn(z)=>fn(n)=>js.min(z,n));
    let hi=foldl(finite,0f64,fn(z)=>fn(n)=>js.max(z,n));
    return m.abs(lo-a)<1e-10f64 && m.abs(hi-b)<1e-10f64;
}
fn test_sampled_follow()->Bool {
    let o=t.Options{..base(),step:Some(1.3f64)};
    let path=unwrap(t.createSampled(10f64,None,o,fn(x)=>curve(x)));
    let data=visible(view.render(path,32,24,followCamera(),0f64)).output.source;
    return pixels(data.ids,1)==182 && data.ids.at_or(458,0)==1 &&
        interval(data.depth,2.814471260400158f64,8.017464606228218f64);
}
fn rejection(raw:Result<t.Model,String>)->String {return raw.fold(fn(model)=>"",fn(e)=>e);}
fn error(raw:Result<view.Frame,String>)->String {return raw.fold(fn(frame)=>"",fn(e)=>e);}
fn base()->t.Options {return t.defaults([copper()],[bed()]);}
fn test_model_limits()->Bool {
    let points=line(10f64);
    let o=base();
    let empty=t.fromPoints(points,t.Options{..o,strips:[]});
    let repeated=t.fromPoints(points,t.Options{..o,strips:[bed(),bed()]});
    let conflict=t.fromPoints(points,t.Options{..o,props:[sign("bed",4f64,2f64,0)]});
    let blank=t.fromPoints(points,t.Options{..o,strips:[t.strip("  ",0)]});
    let width=t.fromPoints(points,t.Options{..o,width:[p.uv(0f64,4f64),p.uv(0f64,4f64)]});
    let spacing=t.fromPoints(points,t.Options{..o,step:Some(js.nan())});
    return rejection(empty)=="Projected route: supply 1–24 strips and up to 1024 props" &&
        rejection(repeated)=="Projected route: strips and props need distinct IDs" && repeated==conflict && conflict==blank &&
        rejection(width)=="Projected route: width needs positive values at increasing distances" &&
        rejection(spacing)=="Projected route: segment spacing exceeds the route budget";
}
fn test_paint_guards()->Bool {
    let points=line(10f64);
    let o=base();
    let malformed=t.Strip{..bed(),across:p.uv(0.4f64,0.2f64)};
    let short=t.Strip{..bed(),repeat:1e-19f64};
    let front=t.fromPoints(points,t.Options{..o,strips:[malformed]});
    let repeat=t.fromPoints(points,t.Options{..o,strips:[short]});
    let invalid=t.fromPoints(points,t.Options{..o,images:[]});
    let huge=paint.Image{..t.emptyImage(),width:8192,height:1025};
    let large=t.fromPoints(points,t.Options{..o,images:[huge]});
    let fast=unwrap(t.fromPoints(points,t.Options{..o,strips:[t.Strip{..bed(),scroll:1e16f64}]}));
    return rejection(front)=="Projected route: strip needs an increasing fraction across the width and a positive repeat distance" &&
        front==repeat && rejection(invalid)=="Projected route: supply a painted image or an indexed cel" &&
        rejection(large)=="Projected route: painted images exceed the route budget" &&
        error(view.render(fast,32,24,initial(),4f64))=="Projected route: strip scroll exceeds the finite texture range";
}
fn test_prop_guards()->Bool {
    let points=line(10f64);
    let o=base();
    let invalid=t.fromPoints(points,t.Options{..o,props:[sign("out",-1f64,1f64,0)]});
    let same=t.fromPoints(points,t.Options{..o,props:[t.prop("bad",2f64,[t.size(0),t.size(0)])]});
    let pivot=t.Size{..t.size(0),pivot:Some(p.uv(js.infinity(),0f64))};
    let image=t.fromPoints(points,t.Options{..o,props:[t.prop("bad",2f64,[pivot])]});
    let duplicate=t.fromPoints(points,t.Options{..o,props:[t.prop("bad",2f64,buffer_fill(33,t.size(0)).freeze())]});
    return rejection(invalid)=="Projected route: props need an on-route distance, positive height and 1–32 painted sizes" &&
        rejection(same)=="Projected route: sprite sizes need increasing pixel thresholds and an XY pivot" &&
        same==image && duplicate==invalid;
}
fn test_camera_guards()->Bool {
    let model=prepared();
    let camera0=initial();
    let invalid=[camera.Options{..camera0,lookAhead:0f64},camera.Options{..camera0,near:0f64},
        camera.Options{..camera0,far:0.1f64},camera.Options{..camera0,fov:v.pi()-0.03f64}];
    let vertical=camera.Options{..camera0,target:Some(q(0f64,99f64,0f64))};
    let missing=camera.Options{..camera0,at:Some(q(0f64,js.nan(),0f64))};
    let reason="Projected route: invalid camera field of view, clip or look ahead";
    return foldl(invalid,true,fn(o)=>fn(ok)=>ok && error(view.render(model,32,24,o,0f64))==reason) &&
        error(view.render(model,32,24,vertical,0f64))=="Projected route: camera needs a nonvertical look direction" &&
        error(view.render(model,32,24,missing,0f64))=="Projected route: camera needs finite positions";
}
fn test_frame_limits()->Bool {
    let model=prepared();
    let camera0=initial();
    let full=camera.prepare(model,2048,512,camera0,0f64);
    let over=camera.prepare(model,2048,513,camera0,0f64);
    let wide=camera.prepare(model,2049,1,camera0,0f64);
    let reason="Projected route: invalid frame dimensions or time";
    return full.fold(fn(row)=>row.width==2048,fn(e)=>false) && over==Err(reason) && wide==Err(reason) &&
        error(view.render(model,32,24,camera0,js.infinity()))==reason && error(view.render(model,0,1,camera0,0f64))==reason;
}
fn big(i:u32)->t.Prop {
    let id=string_concat("huge-",digits.finite(f64_from_u32(i)).fold(fn(s)=>s,fn(e)=>""));
    let size=t.Size{..t.size(0),pivot:Some(p.uv(0.5f64,0.5f64))};
    return t.Prop{..t.prop(id,1f64,[size]),height:1e5f64,elevation:2f64};
}
fn test_raster_budget()->Bool {
    let options=t.Options{..base(),props:p.indices(193).map(fn(i)=>big(i))};
    let model=unwrap(t.fromPoints(line(10f64),options));
    let render=view.render(model,512,512,initial(),0f64);
    return error(render)=="Projected route: frame exceeds the raster work budget";
}
fn test_pivot_and_threshold()->Bool {
    let red=paint.Image{..alpha(128f64),pivot:Some(p.uv(0f64,1f64))};
    let options=t.defaults([copper(),color("#fff2c0"),red],[bed()]);
    let low=t.Size{..t.size(1),minPixels:1f64,native:true};
    let high=t.Size{..t.size(2),minPixels:6f64};
    let key=t.Prop{..t.prop("key",4f64,[low,high]),height:2f64};
    let custom=t.Prop{..key,id:"custom",sizes:[t.Size{..t.size(2),pivot:Some(p.uv(1f64,1f64))}]};
    let late=t.Prop{..key,id:"late",sizes:[t.Size{..high,minPixels:7f64}]};
    let model=unwrap(t.fromPoints(line(10f64),t.Options{..options,props:[key,custom,late]}));
    let frame=visible(view.render(model,32,24,initial(),0f64));
    return frame.placements.map(fn(a)=>a.id)==["key","custom"] && frame.placements.map(fn(a)=>a.cel)==[1,0] &&
        frame.placements.map(fn(a)=>a.rect)==[[16f64,12f64,6f64,6f64],[10f64,12f64,6f64,6f64]] &&
        frame.placements.map(fn(a)=>a.visiblePixels)==[36,36] && pixels(frame.output.source.ids,1)==114;
}
fn test_shared_paint()->Bool {
    let word:u32=4278255873;
    let texture=paint.Image{width:256,height:257,pixels:buffer_fill(256*257,word).freeze(),pivot:None};
    let props=p.indices(128).map(fn(i)=>sign(big(i).id,2f64,3f64,1));
    let o=t.Options{..t.defaults([copper(),texture],[bed()]),props:props};
    let model=unwrap(t.create(r.polyline(line(10f64),r.upward()),o));
    return model.length==10f64 && length(model.images)==2 && length(model.attachments)==128 && length(model.owners)==130;
}
fn test_owner_limits()->Bool {
    let all=p.indices(25).map(fn(i)=>t.strip(big(i).id,0));
    let some=t.defaults([copper()],all.take(24));
    let line0=line(10f64);
    let many=t.fromPoints(line0,t.Options{..some,strips:all});
    let tooMany=t.fromPoints(line0,t.Options{..base(),props:buffer_fill(1025,big(0)).freeze()});
    let maximum=unwrap(t.fromPoints(line0,some));
    return length(maximum.owners)==25 && length(maximum.ribbons)==24 &&
        rejection(many)=="Projected route: supply 1–24 strips and up to 1024 props" && many==tooMany;
}
fn test_calibrated_pick()->Bool {
    let strip=t.Strip{..t.strip("road",0),repeat:5f64};
    let options=t.Options{..t.defaults([color("#404c54")],[strip]),width:t.constant(8f64)};
    let path=unwrap(t.fromPoints(line(50f64),options));
    let camera0=camera.Options{..camera.defaults(),at:Some(q(0f64,2f64,0f64)),target:Some(q(0f64,2f64,1f64)),fov:v.pi()/2f64};
    let frame=visible(view.render(path,64,48,camera0,0f64)).output;
    let raw=output.pick(frame,32f64,32f64).fold(fn(value)=>value,fn(e)=>None);
    let missing=output.Pick{x:0,y:0,id:0,owner:output.surface(""),depth:0f64,u:0f64,v:0f64,rgba:0,position:None};
    let hit=raw.fold(fn(a)=>a,fn(u)=>missing);
    let world=hit.position.fold(fn(point)=>point,fn(u)=>v.zero());
    return hit.owner.id=="road" && m.abs(world.y)<1e-8f64 && m.abs(world.z-hit.depth)<1e-8f64 &&
        m.abs(hit.v-world.z/5f64)<1e-8f64 && m.abs(world.x-(hit.u-0.5f64)*8f64)<1e-8f64;
}
