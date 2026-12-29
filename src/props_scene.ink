module Studio.PropsScene;
import "props_library.ink" as p;
import "props_ground.ink" as g;
import "sculpt_capture.ink" as scene;

// Project all trials in one finder against the same prepared sculpt.
// After adding a batch, call sculpt_capture.ready before the next rule.
pub fn sample(field:scene.Prepared,q:g.Target)->Option<p.Site> {
    let y=scene.heightAt(field,q.x,q.z,q.field.top,q.field.depth);
    return g.ground(q,y,fn(a)=>scene.distance(field,a));
}
