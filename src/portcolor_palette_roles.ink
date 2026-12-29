module Studio.PaletteRoles;
import "portauthor_selection.ink" as trim;

// Ordered named entries give Ink callers the same stable insertion order as
// the authoring objects. Assigning an existing role replaces it in place.
record Role {name:String,indices:List<u32>,}
pub fn role(name:String,indices:List<u32>)->Role {return Role{name:name,indices:indices};}
pub fn has(names:List<String>,name:String)->Bool {return length(names.filter(fn(v)=>v==name))!=0;}
pub fn unique(names:List<String>)->Bool {
    return foldl(names,true,fn(key)=>fn(ok)=>ok && length(names.filter(fn(v)=>v==key))==1);
}
pub fn label(s:String,max:u32,nonblank:Bool)->Bool {
    let start=trim.Bounds{first:0,end:0,units:0};
    let scan=repeat_until(string_byte_len(s),start,fn(b)=>b.units>max,fn(i)=>fn(b)=>trim.scan(s,i,b));
    return scan.units>0 && scan.units<=max && (!nonblank || scan.end!=0);
}
pub fn name(s:String,nonblank:Bool)->Bool {
    return s!="__proto__" && s!="constructor" && s!="prototype" && label(s,128,nonblank);
}
pub fn indices(rows:List<Role>,key:String)->List<u32> {
    return rows.filter(fn(r)=>r.name==key).at_or(0,role("",[])).indices;
}
pub fn assign(rows:List<Role>,item:Role)->List<Role> {
    if length(rows.filter(fn(r)=>r.name==item.name))==0 {return rows.concat([item]);}
    return rows.map(fn(r)=>if r.name==item.name {item} else {r});
}
pub fn valid(indices:List<u32>,count:u32)->Bool {
    return length(indices)>0 && foldl(indices,true,fn(i)=>fn(ok)=>ok && i<count);
}
