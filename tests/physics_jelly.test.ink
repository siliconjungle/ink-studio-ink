module StudioPhysicsJellyTests;

import "../src/physics_jelly.ink" as j;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "../src/physics_matter.ink" as m;

// k9-matter.js @ ee23e527. The first two splats occupy one negative
// voxel. The last splat is isolated, outside the impulse and the pins.
fn cloud()->List<r.Point> {
    return [r.point(-0.061f64,0.02f64,-0.05f64),r.point(-0.009f64,0.04f64,-0.035f64),
        r.point(0.065f64,0.01f64,-0.05f64),r.point(0.05f64,0.12f64,-0.057f64),
        r.point(-0.05f64,0.11f64,-0.05f64),r.point(-0.05f64,0.025f64,0.04f64),
        r.point(0.06f64,0.013f64,0.055f64),r.point(0.047f64,0.114f64,0.049f64),
        r.point(-0.06f64,0.11f64,0.06f64),r.point(1.01f64,1.05f64,0.91f64)];
}
fn body()->j.Jelly {
    return j.jelly(cloud(),j.Model{..j.defaults(),cell:0.1f64,stiff:0.238f64,squash:0.39f64,
        damp:10.8f64,vmax:2.2f64,gravity:0.9f64});
}
fn pins(s:j.Jelly)->List<j.Pin> {
    let mask=s.lattice.cells.map(fn(c)=>c.q.y<0.05f64 && c.q.x<0f64);
    let targets=s.lattice.cells.map(fn(c)=>r.add(c.q,r.point(0.009f64,-0.007f64,0.015f64)));
    return j.move(j.pin(s.lattice,mask),targets);
}
fn strike(s:j.Jelly)->j.Jelly {
    return j.poke(s,r.point(0.047f64,0.114f64,0.049f64),r.point(0.31f64,-1f64,-0.46f64),2.53f64,0.23f64);
}
fn pos(s:j.Jelly,i:u32)->r.Point {return j.position(s,i,cloud().at_or(i,r.zero()));}
fn velocity(s:j.Jelly,i:u32)->r.Point {return s.motion.nodes.at_or(i,m.Body{x:r.zero(),v:r.zero()}).v;}
fn test_cells_use_floor_and_preserve_insertion_order()->Bool {
    let q=body();
    return length(q.lattice.cells)==9 && q.lattice.owners==[0,0,1,2,3,4,5,6,7,8] &&
        length(q.lattice.groups)==2 && length(q.motion.poses)==9 &&
        q.lattice.cells.at_or(0,j.emptyCell()).q==r.point(-0.03500000014901161f64,0.029999999329447746f64,-0.042500000447034836f64);
}
fn test_shared_fit_moves_pins_then_free_nodes()->Bool {
    let start=strike(body());
    let first=j.update(start,1f64/48f64,pins(start),None);
    let next=j.update(first,1f64/80f64,pins(first),None);
    return pos(first,0)==r.point(-0.05220307409763336f64,0.013296444900333881f64,-0.032142579555511475f64) &&
        pos(first,7)==r.point(0.056794192641973495f64,0.08474365621805191f64,0.0352509580552578f64) &&
        pos(next,7)==r.point(0.06698175519704819f64,0.0678572878241539f64,0.026670165359973907f64) &&
        g.dist(velocity(next,6),r.point(0.6285836368193096f64,-0.824857095661891f64,-0.4219509499257646f64))<1e-11f64;
}
fn test_volume_preserving_covariance_and_elapsed_cap()->Bool {
    let initial=strike(body());
    let s=j.update(initial,1f64/30f64,pins(initial),None);
    let cov=r.axes(r.point(0.012f64,0.001f64,0.002f64),r.point(0.001f64,0.013f64,0.003f64),
        r.point(0.002f64,0.003f64,0.019f64));
    let q=j.splat(s,0,m.Splat{position:cloud().at_or(0,r.zero()),cov:cov});
    let long=j.update(s,0.3f64,pins(s),None);
    return q.position==r.point(-0.053905289620161057f64,0.01643972657620907f64,-0.0304443147033453f64) &&
        q.cov.x==r.point(0.01333838514983654f64,0.0004252605140209198f64,0.0018375148065388203f64) &&
        q.cov.y.y==0.01193988136947155f64 && q.cov.y.z==0.001290111686103046f64 && q.cov.z.z==0.018296319991350174f64 &&
        pos(long,7)==r.point(0.10557466745376587f64,0.048449065536260605f64,0.03990355506539345f64) &&
        pos(long,9)==r.point(1.0099999904632568f64,1.0448654890060425f64,0.9100000262260437f64);
}
fn test_empty_ground_speed_cap_and_subtick_carry()->Bool {
    let s=j.jelly([],j.defaults());
    let q=j.jelly([r.zero()],j.Model{..j.defaults(),vmax:2f64});
    let kicked=j.poke(q,r.zero(),r.point(3f64,-4f64,0f64),10f64,0f64);
    let half=j.update(kicked,1f64/240f64,[],Some(0f64));
    let hit=j.update(half,1f64/240f64,[],Some(0f64));
    let held=j.update(kicked,1f64/120f64,j.pin(q.lattice,[true]),Some(2f64));
    return length(j.update(s,0.125f64,[],None).motion.nodes)==0 &&
        half.motion.nodes==kicked.motion.nodes && g.dist(velocity(hit,0),r.point(0.96f64,0.48f64,0f64))<1e-12f64 &&
        j.position(hit,0,r.zero()).y==0.10000000149011612f64 && j.position(held,0,r.zero())==r.zero();
}
