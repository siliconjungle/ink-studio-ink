module Studio.RenderPaintTests;
import "../src/render_paint.ink" as finish;
import "../src/rig.ink" as r;

// Binary64 samples of rendering/paint.js finishGLSL before any framebuffer
// conversion. The display key and Studio editor sun are normalized here.
fn unit(v:r.Point)->r.Point {return r.scale(v,f64_div(1f64,sqrt(r.dot(v,v))));}
fn key()->r.Point {return unit(r.point(-0.77f64,0.47f64,0.43f64));}
fn sun()->r.Point {return unit(r.point(-0.642f64,1f64,0.352f64));}
fn eye()->r.Point {return r.point(0.8f64,0.6f64,0f64);}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn near(a:r.Point,b:r.Point)->Bool {
    let delta=r.sub(a,b);
    return r.dot(delta,delta)<1e-24f64;
}
fn black(a:r.Point)->Bool {return near(a,r.point(0f64,0f64,0f64));}

// Pinned showcase mesh 9370, paint (405,682), material (202,341).
fn test_spore_rim_finish_uses_two_signed_slopes()->Bool {
    let axis=finish.reliefNormalCpu(r.point(0f64,0f64,1f64),r.point(1f64,0f64,0f64),up(),
        116f64/255f64,134f64/255f64,0.52f64);
    return near(axis,r.point(-0.046834040642741916f64,0.026471414276332407f64,0.9985518698912365f64));
}
// Showcase 9063 has alpha 144. Eye 7584 at (971,1185) has alpha 255.
fn test_luminous_paint_survives_shade_and_blinks()->Bool {
    let shade=r.point(0.1f64,0.2f64,0.3f64);
    let glow=r.point(1f64,0.84f64,0.5f64);
    let base=144f64/255f64;
    return near(finish.luminousPaintCpu(shade,glow,base,base,1f64),shade) &&
        near(finish.luminousPaintCpu(shade,glow,1f64,base,1f64),glow) &&
        near(finish.luminousPaintCpu(shade,glow,1f64,base,0.05f64),r.point(0.145f64,0.232f64,0.31f64)) &&
        near(finish.luminousPaintCpu(shade,glow,199.5f64/255f64,base,1f64),r.point(0.55f64,0.52f64,0.4f64));
}
fn test_stroke_and_turned_normal()->Bool {
    let a=finish.brushedLightCpu(up(),eye(),key(),0.34f64);
    let b=finish.brushedLightCpu(r.scale(up(),-1f64),eye(),key(),0.34f64);
    return near(a,b) && near(a,r.point(0.3933957880289505f64,0.7570406258780641f64,0.1501100626123109f64));
}
fn test_grazing_and_cancelled_half_vectors()->Bool {
    let tangent=r.point(1f64,0f64,0f64);
    let a=finish.brushedLightCpu(up(),tangent,up(),0.34f64);
    let b=finish.brushedLightCpu(up(),up(),r.scale(up(),-1f64),0.89f64);
    let c=finish.brushedLightCpu(up(),up(),up(),0f64);
    return a.z==1f64 && black(b) && near(c,r.point(1f64,1f64,0f64));
}
fn test_lacquer_ridge_and_lip()->Bool {
    let band=finish.inkLacquerCpu(up(),eye(),0.76f64,0.52f64);
    let lip=finish.inkLacquerCpu(up(),eye(),0.67f64,0.67f64);
    return near(band,r.point(0.026459807057021882f64,0.03359503592633116f64,0.04162216840430409f64)) &&
        near(lip,r.point(0.034621583300291546f64,0.0439577405947522f64,0.05446091755102042f64)) &&
        black(finish.inkLacquerCpu(up(),eye(),0.2f64,0.1f64));
}
fn test_bone_chart()->Bool {
    // Slate Crossing loose-bones rgba.bin, pixel (352,352) on the 704 chart.
    let pigment=r.scale(r.point(166f64,145f64,119f64),f64_div(1f64,255f64));
    let glow=finish.boneLightCpu(pigment,up(),eye(),key());
    return near(glow,r.point(0.07368659789469666f64,0.06452314485625232f64,0.04844854102520433f64)) &&
        black(finish.boneLightCpu(r.point(0.1f64,0.1f64,0.1f64),up(),eye(),key()));
}
fn coffer(rgb:r.Point)->r.Point {
    // Default woodControls from the sprite surfaces pass.
    return finish.cofferLightCpu(rgb,r.point(0.5f64,0.24f64,0.75f64),up(),eye(),key());
}
fn test_coffer_masks()->Bool {
    let iron=coffer(r.point(0.31f64,0.31f64,0.31f64));
    let brass=coffer(r.point(0.56f64,0.47f64,0.24f64));
    let mixed=coffer(r.point(0.54f64,0.43f64,0.25f64));
    return near(iron,r.point(0.09577532572363166f64,0.11393053856684754f64,0.1315595133566369f64)) &&
        near(brass,r.point(0.14790983220694265f64,0.11596130845024304f64,0.05872020338615623f64)) &&
        near(mixed,r.point(0.05893594812227919f64,0.05707325654225685f64,0.049567433946746085f64)) &&
        black(coffer(r.point(0.04f64,0.07f64,0.06f64)));
}
fn test_forge_and_enamel()->Bool {
    let dye=r.point(0.36f64,0.32f64,0.21f64);
    let metal=finish.forgedLightCpu(dye,up(),eye(),sun(),false);
    let glaze=finish.forgedLightCpu(dye,up(),eye(),sun(),true);
    return near(metal,r.point(0.11532738396078056f64,0.1258339898082589f64,0.11708430401975488f64)) &&
        near(glaze,r.point(0.1218218614848695f64,0.1329201300683561f64,0.12367771969229355f64));
}

fn test_near_opposition_preserves_half_vector_floor()->Bool {
    let tangent=r.point(1f64,0f64,0f64);
    let opposed=r.point(0f64-sqrt(0.999975f64),0.005f64,0f64);
    let lit=finish.brushedLightCpu(up(),tangent,opposed,0f64);
    return near(lit,r.point(0f64,0f64,0.39990639871140826f64));
}
fn test_coffer_chart_roughness_limits()->Bool {
    let dye=r.point(0.31f64,0.31f64,0.31f64);
    let low=finish.cofferLightCpu(dye,r.point(0f64,0.24f64,0f64),up(),eye(),key());
    let flat=finish.cofferLightCpu(dye,r.point(1f64,0.24f64,0.2f64),up(),eye(),key());
    let high=finish.cofferLightCpu(dye,r.point(0f64,0.24f64,1.1f64),up(),eye(),key());
    let worn=finish.cofferLightCpu(dye,r.point(1f64,0.24f64,2f64),up(),eye(),key());
    return near(low,flat) && near(high,worn) && high.y>low.y;
}
