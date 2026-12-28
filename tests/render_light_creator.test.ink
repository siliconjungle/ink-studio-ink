module Studio.RenderLightCreatorTests;
import "../src/render_light_field.ink" as field;
import "../src/render_light_map.ink" as light;
import "../src/render_light_room.ink" as room;

// SlateRoomLight.create().update(), SlateEmission and Studio light-map.js.
// e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc with Studio ee23e527.
// The flat imported room has a one-eighth-scale torch and crystal, then a crate.
fn sources(x:f64)->List<field.Source> {
    return [field.Source{x: -0.25f64,z:0f64,y:0.19f64,radius:0.19f64,reach:0.42f64,
        colour:[1f64,0.397f64,0.096f64],index:Some(0)},
        field.Source{x:x,z:0f64,y:0.05875f64,radius:0.19f64,reach:0.48f64,
        colour:[0.627f64,0.214f64,1f64],index:Some(1)}];
}
fn crate()->field.Wall {
    return field.Wall{x:0f64,z:0f64,u:0f64,v:0f64,r:0.554f64*0.793f64*0.25f64,base:0f64,top:0.276f64};
}
fn digest(words:List<u32>)->u32 {
    var h:u32=2166136261;
    for word in words {
        for i in 0..4 {h=(h ^ (wrapping_shr(word,i*8) & 255))*16777619;}
    }
    return h;
}
fn installed(job:room.Keeper)->Result<light.LightMap,String> {
    return light.create(0.25f64,0f64,0f64).fold(fn(m)=>room.visible(m,job,job.sources),fn(e)=>Err(e));
}
// Pinned InkLightField.bake output. Only the middle 3x3 samples of
// each 7x7 rectangle are nonzero. Retain the zero padding because the
// strongest source still owns the height channel at dark texels.
fn tile(s:field.Source,x:f64,values:List<f64>)->field.Rectangle {
    var pixels:Buffer<f64>=buffer_fill(49,0f64);
    var i:u32=0;
    for v in values {
        pixels=pixels.set(16+quot_or(i,3,0)*7+rem_or(i,3,0),v);
        i=i+1;
    }
    return field.Rectangle{x:x,z: -3f64,y:s.y,width:7,height:7,index:s.index,colour:s.colour,light:pixels.freeze()};
}
fn rectangles(x:f64,walls:List<field.Wall>)->room.Keeper {
    let lamps=sources(x);
    let closed=length(walls)>0;
    let torch:List<f64>=if closed {[13f64,87f64,7f64,87f64,255f64,0f64,13f64,87f64,7f64]}
        else {[13f64,87f64,13f64,87f64,255f64,87f64,13f64,87f64,13f64]};
    let crystal:List<f64>=if closed && x==0.25f64 {[17f64,113f64,34f64,0f64,255f64,113f64,17f64,113f64,34f64]}
        else {[33f64,113f64,34f64,113f64,255f64,113f64,34f64,113f64,34f64]};
    let blank=field.Source{x:0f64,y:0f64,z:0f64,radius:0f64,reach:0f64,index:None,colour:[]};
    return room.Keeper{step:0.25f64,sources:lamps,walls:walls,
        tiles:[tile(lamps.at_or(0,blank),-4f64,torch),tile(lamps.at_or(1,blank),x*4f64-3f64,crystal)]};
}
fn test_overlapping_lamps_lift_dark_and_reposition()->Bool {
    let start=rectangles(0.25f64,[crate()]);
    let lifted=rectangles(0.25f64,[]);
    let moved=rectangles(0.5f64,[crate()]);
    return installed(start).fold(fn(m)=>m.width==9 && m.height==7 && m.x== -1f64 && m.z== -0.75f64 &&
        digest(light.mix(m,None).pixels)==379539133,fn(e)=>false) &&
        installed(lifted).fold(fn(m)=>digest(light.mix(m,None).pixels)==2304538790 &&
            digest(light.mix(m,Some([false,true])).pixels)==1803573846 &&
            !light.mix(m,Some([false,false])).active,fn(e)=>false) &&
        installed(moved).fold(fn(m)=>m.width==10 && m.height==7 &&
            digest(light.mix(m,None).pixels)==3259119482,fn(e)=>false);
}
