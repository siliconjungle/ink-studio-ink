module Studio.RenderCelFixture;

import "../src/render_mask_cels.ink" as cels;
import "../src/render_stage_masks.ink" as masks;
import "../src/splats_effects.ink" as fx;
import "../src/rig.ink" as r;

fn clip()->cels.Art {
    let a=cels.Cel{..cels.cel([],[255,255,128,64]),rows:[".0","1a"],duration:Some(0.3f64)};
    let b=cels.cel([2,3,-1,0],[32,96,192,240]);
    let c=cels.Cel{..cels.cel([],[0,168,200,250]),rows:["34","56"],duration:Some(0.5f64)};
    return cels.Art{..cels.art(2,2,[a,b,c]),fps:5f64,phase:0.125f64};
}
fn mask()->Result<masks.Source,String> {
    return masks.animated(clip(),fx.UV{u:1f64,v:1f64},false,true,masks.xz());
}
fn wrapped()->Result<masks.Source,String> {
    return masks.animated(clip(),fx.UV{u:2f64,v:0.5f64},true,false,masks.xz());
}
fn points()->List<r.Point> {
    return [r.point(0.25f64,0.2f64,0.25f64),r.point(0.75f64,0.2f64,0.25f64),
        r.point(0.25f64,0.2f64,0.75f64),r.point(0.75f64,0.2f64,0.75f64),r.point(1.01f64,0.2f64,0.25f64)];
}
