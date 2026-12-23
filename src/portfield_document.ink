module StudioPortfieldDocument;
import "geometry_profile.ink" as g;

record Node {segments:u32,children:List<u32>,}
record Frame {id:u32,next:u32,work:u32,height:u32,}
record Check {code:u32,id:u32,}
record State {stack:Buffer<Frame>,depth:u32,marked:Buffer<u32>,done:Buffer<Frame>,error:Check,}
fn blank()->Frame {return Frame{id:0,next:0,work:0,height:0};}
fn fail(s:State,code:u32,id:u32)->State {return State{..s,error:Check{code:code,id:id}};}
fn descend(nodes:List<Node>,s:State,id:u32)->State {
    if s.depth>256 {return fail(s,1,id);}
    if id>=length(nodes) {return fail(s,2,id);}
    if s.marked.at_or(id,0)==1 {return fail(s,3,id);}
    let row=nodes.at_or(id,Node{segments:0,children:[]});
    let frame=Frame{id:id,next:0,work:1+row.segments,height:0};
    return State{..s,marked:s.marked.set(id,1),stack:s.stack.set(s.depth,frame),depth:s.depth+1};
}
fn take(s:State,parent:Frame,child:Frame)->State {
    let height=if parent.height>child.height {parent.height} else {child.height+1};
    let work=parent.work+child.work;
    if height>256 || work>262144 {return fail(s,4,parent.id);}
    let frame=Frame{..parent,height:height,work:work,next:parent.next+1};
    return State{..s,stack:s.stack.set(s.depth-1,frame)};
}
fn visit(nodes:List<Node>,s:State)->State {
    let parent=s.stack.at_or(s.depth-1,blank());
    let node=nodes.at_or(parent.id,Node{segments:0,children:[]});
    if parent.next==length(node.children) {
        return State{..s,depth:s.depth-1,marked:s.marked.set(parent.id,2),done:s.done.set(parent.id,parent)};
    }
    let id=node.children.at_or(parent.next,0);
    if id>=length(nodes) {return fail(s,2,id);}
    if s.depth>256 {return fail(s,1,id);}
    if s.marked.at_or(id,0)!=2 {return descend(nodes,s,id);}
    let child=s.done.at_or(id,blank());
    return take(s,parent,child);
}
pub fn validate(nodes:List<Node>)->Check {
    let zero:u32=0;
    let limit=foldl(nodes,zero,fn(row)=>fn(acc)=>acc+length(row.children)+2);
    let initial=State{stack:buffer_fill(257,blank()),depth:0,marked:buffer_fill(length(nodes),0),
        done:buffer_fill(length(nodes),blank()),error:Check{code:0,id:0}};
    let start=descend(nodes,initial,0);
    return repeat_until(limit,start,fn(s)=>s.depth==0 || s.error.code!=0,fn(i)=>fn(s)=>visit(nodes,s)).error;
}

record Tag {name:String,attrs:List<String>,depth:u32,empty:Bool,text:Bool,content:String,}
fn cat(a:String,b:String)->String {return string_concat(a,b);}
fn close(name:String)->String {return cat(cat("</",name),">");}
fn indent(depth:u32)->String {return foldl(g.indices(depth),"",fn(i)=>fn(s)=>cat(s,"  "));}
fn line(row:Tag)->String {
    let head=cat(indent(row.depth),cat("<",row.name));
    let value=foldl(row.attrs,head,fn(a)=>fn(s)=>cat(s,a));
    if row.text {return cat(cat(cat(value,">"),row.content),close(row.name));}
    return cat(value,if row.empty {"/>"} else {">"});
}
record Lines {stack:Buffer<String>,depth:u32,out:Buffer<String>,}
fn flush(q:Lines)->Lines {
    let d=q.depth-1;
    let name=q.stack.at_or(d,"");
    return Lines{..q,depth:d,out:q.out.push(cat(indent(d),close(name)))};
}
fn emitTag(q:Lines,row:Tag)->Lines {
    let start=repeat_until(48,q,fn(s)=>s.depth<=row.depth,fn(i)=>fn(s)=>flush(s));
    let out=start.out.push(line(row));
    if row.text || row.empty {return Lines{..start,out:out};}
    return Lines{out:out,stack:start.stack.set(start.depth,row.name),depth:start.depth+1};
}
pub fn serialize(tags:List<Tag>)->List<String> {
    let initial=Lines{stack:buffer_fill(48,""),depth:0,out:Buffer.empty()};
    let rows=foldl(tags,initial,fn(tag)=>fn(q)=>emitTag(q,tag));
    return repeat_until(48,rows,fn(s)=>s.depth==0,fn(i)=>fn(s)=>flush(s)).out.freeze();
}

// The XML lexer validates tag pairing and exposes preorder depths. Recover
// parent slots and reserve generated names even for forward ID collisions.
record Opening {depth:u32,named:Bool,reserved:u32,}
record Slot {parent:u32,name:u32,}
pub fn assemble(rows:List<Opening>)->List<Slot> {
    let n=length(rows);
    var used:Buffer<Bool>=buffer_fill(n+1,false);
    for row in rows {
        if row.reserved>0 && row.reserved<=n {used=used.set(row.reserved,true);}
    }
    let taken=used.freeze();
    var path:Buffer<u32>=buffer_fill(49,n);
    var next:u32=1;
    var index:u32=0;
    var out:Buffer<Slot>=Buffer.empty();
    for row in rows {
        let parent=path.at_or(row.depth,n);
        path=path.set(row.depth+1,index);
        index=index+1;
        if row.named {out=out.push(Slot{parent:parent,name:0});}
        else {
            let name=repeat_until(n,next,fn(i)=>!taken.at_or(i,false),fn(k)=>fn(i)=>i+1);
            next=name+1;
            out=out.push(Slot{parent:parent,name:name});
        }
    }
    return out.freeze();
}
