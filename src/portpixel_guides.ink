module StudioPixelGuides;
import "js_math.ink" as m;

// The native guide comparison rules from pixel_guides.ink, specialized
// to prepared guide records without document, history or JSON imports.
record Position { x: f64, y: f64, }
record Axis { id: String, distance: f64, value: f64, priority: u32, }
record Point { id: String, distance: f64, at: Position, }
record Choice { x: Axis, y: Axis, point: Point, }
record Native { at: Position, limits: Position, radius: f64, }
fn lexical(a: String, b: String) -> Bool {
    let n = string_byte_len(a);
    let size = string_byte_len(b);
    let shorter = if n < size { n } else { size };
    let index: u32 = repeat_until(shorter, 0, fn(i) => byte(a, i) != byte(b, i), fn(step) => fn(i) => i + 1);
    return if index == shorter { n < size } else { byte(a, index) < byte(b, index) };
}

fn byte(text: String, index: u32) -> u32 {
    return string_byte_at(text, index).fold(fn(n) => n, fn(unit) => 0);
}

fn closest(previous: Axis, id: String, priority: u32, on: f64, origin: f64, limit: f64, radius: f64) -> Axis {
    let distance = m.abs(on - origin);
    if distance > radius || on < 0.0f64 || on > limit { return previous; }
    let better_tie = priority < previous.priority || (priority == previous.priority &&
        (lexical(id, previous.id) || (id == previous.id && on < previous.value)));
    if previous.id == "" || distance < previous.distance || (distance == previous.distance && better_tie) {
        return Axis { id: id, distance: distance, value: on, priority: priority };
    }
    return previous;
}

fn clamp(n: f64, low: f64, high: f64) -> f64 { return m.max(low, m.min(n, high)); }

fn grid(previous: Axis, id: String, origin: f64, step: f64, requested: f64, limit: f64, radius: f64) -> Axis {
    let first = ceil(-origin / step);
    let last = floor((limit - origin) / step);
    if first > last { return previous; }
    let near = floor((requested - origin) / step);
    let left = closest(previous, id, 1, origin + clamp(near, first, last) * step, requested, limit, radius);
    return closest(left, id, 1, origin + clamp(near + 1.0f64, first, last) * step, requested, limit, radius);
}

fn anchor(view: Native, previous: Point, at: Position, id: String) -> Point {
    if at.x < 0.0f64 || at.y < 0.0f64 || at.x > view.limits.x || at.y > view.limits.y { return previous; }
    let x = at.x - view.at.x;
    let y = at.y - view.at.y;
    if m.abs(x) > view.radius || m.abs(y) > view.radius { return previous; }
    let d = m.hypot(x, y);
    if d <= view.radius && (previous.id == "" || d < previous.distance || (d == previous.distance && lexical(id, previous.id))) {
        return Point { id: id, distance: d, at: at };
    }
    return previous;
}

record Guide { kind:String,id:String,axis:String,at:Position,step:Position, }
fn route(view: Native, choice: Choice, raw: Guide) -> Choice {

    let kind = raw.kind;
    let id = raw.id;
    let at = raw.at;
    if kind == "axis" {
        let coordinate = at.x;
        if raw.axis == "x" {
            return Choice { ..choice, x: closest(choice.x, id, 0, coordinate, view.at.x, view.limits.x, view.radius) };
        }
        return Choice { ..choice, y: closest(choice.y, id, 0, coordinate, view.at.y, view.limits.y, view.radius) };
    }
    let point = at;
    if kind == "grid" {
        let step = raw.step;
        return Choice { ..choice,
            x: grid(choice.x, id, point.x, step.x, view.at.x, view.limits.x, view.radius),
            y: grid(choice.y, id, point.y, step.y, view.at.y, view.limits.y, view.radius) };
    }
    return Choice { ..choice, point: anchor(view, choice.point, point, id) };
}

record Snap { pos:Position, at:Position, x:String, y:String, point:String, }
fn pixel(v:f64,limit:f64)->f64 {
    let base=floor(v);
    return clamp(if v-base>=0.5f64 { base+1f64 } else { base },0f64,limit);
}
pub fn snap(guides:List<Guide>,at:Position,w:f64,h:f64,radius:f64)->Snap {
    let limits=Position{x:w-1f64,y:h-1f64};
    let view=Native{at:at,limits:limits,radius:radius};
    let empty=Axis{id:"",distance:0f64,priority:0,value:0f64};
    var best:Choice=Choice{x:empty,y:empty,point:Point{id:"",distance:0f64,at:at}};
    for guide in guides { best=route(view,best,guide); }
    let anchored=best.point.id!="";
    let pos=if anchored { best.point.at } else { Position{
        x:if best.x.id=="" { at.x } else { best.x.value },
        y:if best.y.id=="" { at.y } else { best.y.value }} };
    return Snap{pos:pos,at:Position{x:pixel(pos.x,limits.x),y:pixel(pos.y,limits.y)},
        x:if anchored { "" } else { best.x.id },y:if anchored { "" } else { best.y.id },point:best.point.id};
}
pub fn active(scope:List<u32>)->List<u32> {
    var indices:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for frame in scope {
        if frame<2 { indices=indices.push(i); }
        i=i+1;
    }
    return indices.freeze();
}
pub fn coordinate(v:f64,integer:Bool)->Bool {
    return m.abs(v)<=8192f64 && floor(v*2f64)==v*2f64 && (!integer || floor(v)==v);
}
