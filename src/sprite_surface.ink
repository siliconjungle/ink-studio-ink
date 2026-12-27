module Studio.SpriteSurface;

// The history belongs to one atlas, independently of readers and of
// geometry changes. External pixel stores need only History and Rect.
record Rect {x:u32,y:u32,width:u32,height:u32,}
record Change {revision:f64,rect:Rect,}
record History {revision:f64,changes:List<Change>,}
record Raster {width:u32,height:u32,pixels:List<u32>,}
record Atlas {image:Raster,history:History,}
pub fn fresh()->History {return History{revision:0f64,changes:[]};}
pub fn whole(width:u32,height:u32)->Rect {
    return Rect{x:0,y:0,width:width,height:height};
}
fn valid(width:u32,height:u32,rect:Rect)->Bool {
    return rect.width>0 && rect.height>0 && rect.x<width && rect.y<height &&
        rect.width<=width-rect.x && rect.height<=height-rect.y;
}
pub fn markDirty(history:History,width:u32,height:u32,rect:Rect)->Result<History,String> {
    if !valid(width,height,rect) {return Err("Invalid atlas update rectangle");}
    let revision=history.revision+1f64;
    if !(revision>=1f64 && revision<=9007199254740991f64 && floor(revision)==revision) {
        return Err("Invalid atlas revision");
    }
    let change=Change{revision:revision,rect:rect};
    let prior=history.changes;
    let keep=if length(prior)>31 {prior.drop(length(prior)-31)} else {prior};
    return Ok(History{revision:revision,changes:keep.concat([change])});
}
fn packed(image:Raster)->Bool {
    return f64_from_u32(image.width)*f64_from_u32(image.height)==f64_from_u32(length(image.pixels));
}
// One RGBA8 word per pixel in top-down order, including invisible RGB.
pub fn update(atlas:Atlas,rect:Rect,patch:Raster)->Result<Atlas,String> {
    let image=atlas.image;
    if !valid(image.width,image.height,rect) {return Err("Invalid atlas update rectangle");}
    if patch.width!=rect.width || patch.height!=rect.height || !packed(image) || !packed(patch) {
        return Err("A surface update needs a matching top-down RGBA raster");
    }
    let history=markDirty(atlas.history,image.width,image.height,rect)?;
    var data:Buffer<u32>=buffer(image.pixels);
    var index:u32=0;
    for pixel in patch.pixels {
        let y=rect.y+quot_or(index,patch.width,0);
        let x=rect.x+rem_or(index,patch.width,0);
        data=data.set(y*image.width+x,pixel);
        index=index+1;
    }
    return Ok(Atlas{history:history,image:Raster{..image,pixels:data.freeze()}});
}
// Some([]) means current. None means a full refresh, including a
// revision discontinuity or a reader older than the 32 retained writes.
pub fn updatesSince(history:History,seen:f64)->Option<List<Change>> {
    if seen==history.revision {return Some([]);}
    let rows=history.changes.filter(fn(change)=>change.revision>seen);
    if length(rows)==0 {return None;}
    let missing=Change{revision:-1f64,rect:whole(0,0)};
    if rows.at_or(0,missing).revision!=seen+1f64 ||
        rows.at_or(length(rows)-1,missing).revision!=history.revision {return None;}
    return Some(rows);
}
// Rebirth reads each rectangle from the *current* image with unpack
// row length equal to atlas width, even when two writes overlap.
pub fn uploads(history:History,seen:f64,width:u32,height:u32)->List<Rect> {
    return updatesSince(history,seen).fold(fn(rows)=>rows.map(fn(row)=>row.rect),fn(unit)=>[whole(width,height)]);
}
