module StudioLensPipeline;
record Node {deps:List<u32>,enabled:Bool,history:Bool,depth:Bool,owner:Bool,camera:Bool,}
record Plan {passes:List<u32>,history:List<u32>,last:List<u32>,depth:Bool,owner:Bool,camera:Bool,}
fn live(nodes:List<Node>,roots:List<u32>)->List<u32> {
    var keep:Buffer<u32>=buffer_fill(length(nodes)+1,0);
    for root in roots {keep=keep.set(root,1);}
    var i:u32=length(nodes);
    for fallback in nodes {
        if keep.at_or(i,0)==1 {
            for dep in nodes.at_or(i-1,fallback).deps {keep=keep.set(dep,1);}
        }
        i=i-1;
    }
    return keep.freeze();
}
record Needs {depth:Bool,owner:Bool,camera:Bool,}
fn merge(a:Needs,b:Node)->Needs {
    return Needs {depth:a.depth || b.depth,owner:a.owner || b.owner,camera:a.camera || b.camera};
}
pub fn plan(nodes:List<Node>,roots:List<u32>)->Plan {
    let keep=live(nodes,roots);
    var passes:Buffer<u32>=Buffer.empty();
    var history:Buffer<u32>=Buffer.empty();
    var last:Buffer<u32>=buffer_fill(length(nodes)+1,0);
    var needs:Needs=Needs {depth:false,owner:false,camera:false};
    var id:u32=0;
    var index:u32=0;
    for node in nodes {
        if keep.at_or(id+1,0)==1 {
            passes=passes.push(id);
            index=index+1;
            for dep in node.deps {last=last.set(dep,index);}
            if node.enabled {
                if node.history {history=history.push(id);}
                needs=merge(needs,node);
            }
        }
        id=id+1;
    }
    for root in roots {
        if last.at_or(root,0)>0 {last=last.set(root,index+1);}
    }
    return Plan {passes:passes.freeze(),history:history.freeze(),last:last.freeze(),depth:needs.depth,owner:needs.owner,camera:needs.camera};
}
// A newly inserted row is represented by the position just beyond the old end.
pub fn edit(count:u32,remove:u32,insert:u32)->List<u32> {
    var order:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    var at:u32=0;
    for tick in buffer_fill(count+1,0).freeze() {
        if at==insert {order=order.push(remove);at=at+1;}
        if i<count && i!=remove {order=order.push(i);at=at+1;}
        i=i+1;
    }
    return order.freeze();
}
pub fn pins(start:u32,frames:u32)->List<u32> {
    return buffer_fill(frames,0).freeze().map_indexed(fn(i)=>fn(x)=>start+i);
}
pub fn slots(count:u32,lag:u32)->u32 {return count+lag+2;}
