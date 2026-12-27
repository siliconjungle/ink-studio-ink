module Studio.RenderLightFieldTests;
import "../src/render_light_field.ink" as lf;
import "../src/portlens_bake.ink" as kernel;

fn test_distance()->Bool {
    return lf.distances([1f64,0f64,0f64,-1f64],2,0.25f64).fold(
        fn(d)=>d.at_or(1,0f64)==0.25f64&&d.at_or(3,0f64)==0.3535533845424652f64,fn(e)=>false);
}

fn test_transport()->Bool {
    return lf.solve([1f64,0f64,0f64,-1f64],2).fold(fn(v)=>
        length(v)==4&&v.at_or(0,1f64)==0f64&&v.at_or(3,1f64)==0f64
        &&v.at_or(1,0f64)>0f64&&v.at_or(2,0f64)>0f64,fn(e)=>false);
}
fn test_reject_invalid_grids()->Bool {
    let zeros:Buffer<f64>=buffer_fill(9,0f64);
    return lf.solve(zeros.freeze(),3).fold(fn(v)=>false,fn(e)=>true)
        &&lf.distances([],2,1f64).fold(fn(v)=>false,fn(e)=>true)
        &&lf.shore(3,0.25f64,[[9]],[]).fold(fn(v)=>false,fn(e)=>true)
        &&lf.bank(3,1f64,[[]],[],6f64,0.43f64).fold(fn(v)=>false,fn(e)=>true)
        &&lf.bake(0f64,[],[],None).fold(fn(v)=>false,fn(e)=>true);
}

fn pit()->lf.Source {
    return lf.Source{index:Some(0),x:0f64,z:0f64,y:0.42f64,radius:0.62f64,reach:3.95f64,
        colour:[1f64,0.397f64,0.096f64]};
}
fn test_bivouac()->Bool {
    let wall=lf.Wall{x:0f64,z:0f64,u:0f64,v:0f64,r:1f64,base:1f64,top:3f64};
    let fields=lf.bake(4f64,[pit()],[wall],None).fold(fn(v)=>v,fn(e)=>[]);
    let fallback=lf.Rectangle{x:0f64,z:0f64,width:0,height:0,y:0f64,colour:[],light:[],index:None};
    let field=fields.at_or(0,fallback);
    return length(fields)==1&&field.width==5&&field.height==5&&field.x== -2f64&&field.z== -2f64
        &&field.light.at_or(12,0f64)==255f64&&field.light.at_or(0,1f64)==0f64
        &&field.index.fold(fn(i)=>i==0,fn(unit)=>false)&&field.colour.at_or(1,0f64)==0.397f64;
}
fn test_surface()->Bool {
    let stream=lf.Material{material:7,colour:[0.437f64,0.226f64,0.824f64],reach:3.6f64,rise:1.18f64};
    let painted=lf.Painted{n:1,cell:2f64,paint:[7],ground:[1.2f64],materials:[stream]};
    let fallback=lf.Rectangle{x:0f64,z:0f64,width:0,height:0,y:0f64,colour:[],light:[],index:Some(0)};
    let fields=lf.bake(2f64,[],[],Some(painted)).fold(fn(v)=>v,fn(e)=>[]);
    let field=fields.at_or(0,fallback);
    return length(fields)==1&&field.y==1.2f64&&field.width==7&&field.height==7
        &&field.index.fold(fn(i)=>false,fn(unit)=>true)&&field.light.at_or(24,0f64)==255f64
        &&field.light.at_or(25,1f64)==0f64;
}
fn test_bank_interpolation()->Bool {
    let b=lf.Bank{size:2,ox:0f64,oz:0f64,stride:2f64,light:[0f64,127f64,255f64,128f64]};
    let paint:List<u32>=[1,1,1,2,1,1,1,1,1];
    let ground=[0f64,1.49f64,0f64,0f64,1.48f64,0f64,0f64,0f64,0f64];
    let values=lf.resample(b,3,paint,ground,1,0f64,1.48f64).fold(fn(v)=>v,fn(e)=>[]);
    let a=lf.Layer{values:values,gain:lf.gain(2f64,1f64)};
    let other=lf.Layer{values:[0f64,0f64,0f64,0f64,45f64],gain:lf.gain(0f64,0f64)};
    return lf.sample(b,1f64,0f64)==64f64&&lf.sample(b,2f64,1f64)==0f64&&lf.sample(b,-1f64,0f64)==0f64
        &&values.at_or(1,1f64)==0f64&&values.at_or(3,1f64)==0f64&&values.at_or(4,0f64)==128f64
        &&lf.intensity([a,other],4)==64f64;
}

fn test_reject_bad_lamps()->Bool {
    let source=pit();
    let invalidWall=lf.Wall{x:0f64,z:0f64,u:1f64,v:0f64,r:0.2f64,base:1f64,top:0f64};
    let bad=lf.Source{..source,colour:[1f64,-1f64,1f64]};
    let grid=lf.Painted{n:2,cell:1f64,paint:[0,0,0,0],ground:[0f64,0f64,0f64,0f64],materials:[]};
    return lf.bake(1f64,[bad],[],None).fold(fn(v)=>false,fn(e)=>true)
        &&lf.bake(1f64,[source],[invalidWall],None).fold(fn(v)=>false,fn(e)=>true)
        &&lf.bake(0.01f64,[source],[],None).fold(fn(v)=>false,fn(e)=>true)
        &&lf.bake(1f64,[],[],Some(grid)).fold(fn(v)=>false,fn(e)=>true)
        &&lf.bake(1f64,[],[],None).fold(fn(v)=>length(v)==0,fn(e)=>false);
}
fn test_blocked_source()->Bool {
    let wall=lf.Wall{x: -1f64,z:0f64,u:1f64,v:0f64,r:0.39f64,base:0f64,top:1f64};
    return lf.bake(1f64,[pit()],[wall],None).fold(fn(v)=>length(v)==0,fn(e)=>false);
}

// Exercise transport and the byte falloff together on a cropped solve.
// Production tiles start at 16, above the Ink test interpreter fuel cap.
fn test_quarter_step()->Bool {
    let p=lf.point(pit(),0.25f64);
    let layout=kernel.Layout{..kernel.layout(p.lamp,p.box),extra:0f64};
    let tile=kernel.Tile{x:0f64,z: -1f64,width:4,height:4,size:4,ox:0f64,oz: -1f64};
    let mask=kernel.raster(tile,p.lamp,p.terrain,[]);
    let pixels=kernel.illuminate(tile,layout,p.lamp,mask);
    // InkLightField.solve on this same cropped mask and the point lamp
    // attenuation from bake, including receivers outside the fire disc.
    return pixels==[249f64,245f64,236f64,222f64,255f64,249f64,239f64,225f64,
        249f64,245f64,236f64,222f64,239f64,236f64,227f64,214f64];
}

fn test_height_bands()->Bool {
    let melt=lf.Material{material:3,colour:[1f64,0.26f64,0.048f64],reach:5.75f64,rise:2.18f64};
    let terrain=lf.Painted{n:3,cell:2f64,paint:[3,3,3,3,3,3,3,3,3],
        ground:[4.2f64,4.4f64,4.2f64,4f64,0.1f64,4f64,4f64,4f64,4f64],materials:[melt]};
    let fields=lf.bake(2f64,[],[],Some(terrain)).fold(fn(v)=>v,fn(e)=>[]);
    let missing=lf.Rectangle{x:0f64,z:0f64,width:0,height:0,y:0f64,colour:[],light:[],index:None};
    let high=fields.at_or(0,missing);
    let low=fields.at_or(1,missing);
    return length(fields)==2&&high.y==4.2f64&&low.y==0.1f64
        &&high.light.at_or(60,1f64)==0f64&&high.light.at_or(59,0f64)==255f64
        &&low.light.at_or(40,0f64)==255f64&&low.light.at_or(39,1f64)==0f64;
}
