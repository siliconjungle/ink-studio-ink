// SVG tokenization, XML validation and ordered editable document storage.
import {numberValue} from './numeric-values.mjs';
const uv=([x,y])=>({x,y}),pair=({x,y})=>[numberValue(x),numberValue(y)];
function paths(I,C,E){
  const arity = Object.freeze({ M:2,L:2,H:1,V:1,C:6,S:4,Q:4,T:2,A:7,Z:0 });
  const canonical = ['M','L','C','Q','A','Z'];
  const finite = n => Number.isFinite(n) && Math.abs(n) <= 1e9;
  const maxSegments = 16000, maxData = 750000;
  const numberPattern = /[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?/iy;
  const zero = n => n === 0 ? 0 : n;
  function skip(cursor) {
    while (/[\t\r\n ]/.test(cursor.text[cursor.at] ?? '')) cursor.at++;
  }
  function number(cursor, comma, flag = false) {
    skip(cursor);
    if (comma && cursor.text[cursor.at] === ',') { cursor.at++; skip(cursor); }
    if (flag) {
      const digit = cursor.text[cursor.at];
      if (digit !== '0' && digit !== '1') throw new SyntaxError('Invalid SVG arc flag at ' + cursor.at);
      cursor.at++;
      return Number(digit);
    }
    numberPattern.lastIndex = cursor.at;
    const match = numberPattern.exec(cursor.text);
    const value = match && Number(match[0]);
    if (!match || !finite(value)) throw new SyntaxError('Invalid SVG number at ' + cursor.at);
    cursor.at = numberPattern.lastIndex;
    return zero(value);
  }
  function numbers(text) {
    if (typeof text !== 'string' || text.length > maxData) throw new RangeError('SVG numeric list exceeds its text budget');
    const cursor = { text, at:0 }, values = [];
    skip(cursor);
    while (cursor.at < text.length) {
      if (values.length >= maxSegments * 2) throw new RangeError('SVG numeric list exceeds its count budget');
      values.push(number(cursor, values.length > 0));
      skip(cursor);
    }
    return values;
  }

  function validate(segments) {
    if (!Array.isArray(segments) || segments.length > maxSegments || segments.length && segments[0]?.[0] !== 'M')
      throw new TypeError('SVG path needs a bounded segment list starting with a moveto');
    for (const segment of segments) {
      const kind = segment?.[0];
      if (!Array.isArray(segment) || !canonical.includes(kind) ||
          segment.length !== arity[kind] + 1 || !Array.from(segment.slice(1)).every(finite) ||
          kind === 'A' && (segment[1] < 0 || segment[2] < 0 || ![segment[4],segment[5]].every(n=>n===0 || n===1)))
        throw new TypeError('Invalid editable SVG segment ' + kind);
    }
    return segments;
  }

  function parse(text) {
    if (typeof text !== 'string' || text.length > maxData) throw new RangeError('SVG path exceeds its text budget');
    const cursor = { text, at:0 }, segments = [];
    let command;
    while (true) {
      skip(cursor);
      if (cursor.at === text.length) break;
      const symbol = text[cursor.at], explicit = /[a-z]/i.test(symbol);
      if (explicit) { command = symbol; cursor.at++; }
      const kind = command?.toUpperCase();
      if (!Object.hasOwn(arity,kind) || !segments.length && kind !== 'M')
        throw new SyntaxError('Expected an SVG path command at ' + (cursor.at - Number(explicit)));
      if (segments.length >= maxSegments) throw new RangeError('SVG path exceeds its segment budget');
      const value = Array.from({ length:arity[kind] },(_,i)=>number(cursor,i>0 || !explicit,kind==='A'&&(i===3 || i===4)));
      segments.push({kind:'MLCQAZHVST'.indexOf(kind),relative:command!==kind,values:value});
      if(kind==='M')command=command===kind?'L':'l';
      else if(kind==='Z')command=undefined;
    }
    return validate(E.normalize(segments).map(({kind,values})=>[canonical[kind],...values.map(numberValue)]));
  }
  const encode = segments => validate(segments).map(row=>row.join(' ')).join(' ');
  function handles(segments) {
    const list=validate(segments);
    const info=I.handles(list.map(row=>({kind:row[0]==='M'?1:row[0]==='Z'?2:0,x:row.at(-2)??0,y:row[0]==='Z'?0:row.at(-1)})));
    return list.map((row,index)=>{
      const [cmd]=row,{x,y,a,b}=info[index];
      return {index,cmd,...(index>0&&cmd!=='M'&&{start:[a,b]}),end:[x,y],
        ...(cmd==='C' && { c1:row.slice(1,3),c2:row.slice(3,5) }),
        ...(cmd==='Q' && { control:row.slice(1,3) }) };
    });
  }

  function editPoint(segments,index,handle,at,{ tangent='free', translateHandles=true }={}) {
    if (!Array.isArray(at) || at.length!==2 || !Array.from(at).every(finite) ||
        !Number.isSafeInteger(index) || !['end','c1','c2','control'].includes(handle) ||
        !['free','aligned','mirrored'].includes(tangent) || typeof translateHandles!=='boolean')
      throw new TypeError('A vector point edit needs a segment, handle and finite XY');
    const rows = segments.map(row=>row.slice()), info = handles(rows), selected = info[index];
    if (!selected || selected.cmd==='Z' || !selected[handle])
      throw new RangeError('Selected SVG segment has no ' + handle + ' handle');
    if(tangent!=='free'&&handle==='control')throw new TypeError('Tangent pairing requires a cubic handle');
    const changes=E.edit(rows.map(([cmd,...values])=>({kind:canonical.indexOf(cmd),values})),index,
      ['end','c1','c2','control'].indexOf(handle),uv(at),['free','aligned','mirrored'].indexOf(tangent),translateHandles);
    for(const {index:i,offset,point} of changes)rows[i].splice(offset+1,2,...pair(point).map(zero));
    return validate(rows);
  }

  function flatten(segments,matrix,{tolerance=.125,maxPoints=16000}={},minimum=1){
    if (!Number.isFinite(tolerance) || tolerance<1e-6 || !Number.isSafeInteger(maxPoints) || maxPoints<1 || maxPoints>65536)
      throw new RangeError('Invalid SVG contour tolerance or point budget');
    const commands=validate(segments).map(([cmd,...values])=>({kind:canonical.indexOf(cmd),values}));
    const {error,paths}=C.flatten(commands,{matrix,tolerance,limit:maxPoints,minimum});
    if(error)throw new RangeError(['','SVG mapped coordinate exceeds its range','SVG flattening exceeds its point budget',
      'SVG curve exceeds its subdivision budget','SVG arc exceeds its point budget'][error]);
    return paths.map(({points,closed})=>({points:points.map(pair),closed}));
  }
  return Object.freeze({ parse, validate, encode, handles, editPoint, numbers, flatten, maxSegments });

}
function resources(I,A,path,D,E){
  const format='ink-studio/vector', version=1, ns='http://www.w3.org/2000/svg', xlink='http://www.w3.org/1999/xlink';
  const maxText=2*1024**2, maxNodes=4096, maxDepth=48;
  const record = x => x && [Object.prototype,null].includes(Object.getPrototypeOf(x));
  const fields = (x,keys) => record(x) && Object.keys(x).every(k=>keys.includes(k));
  const key = s=>typeof s==='string' && /^[A-Za-z_][\w.:-]{0,127}$/.test(s) &&
    !['constructor','prototype','__proto__'].includes(s);
  const shapeNames = ['path','rect','circle','ellipse','line','polyline','polygon'];
  const paintKeys = ['fill','fill-rule','fill-opacity','stroke','stroke-width','stroke-opacity','stroke-linecap',
    'stroke-linejoin','stroke-miterlimit','stroke-dasharray','stroke-dashoffset','color','opacity','display','visibility',
    'vector-effect','paint-order','shape-rendering','clip-path','clip-rule','stop-color','stop-opacity','color-interpolation',
    'overflow'];
  const common = ['id','class','style','transform','role','aria-label','aria-labelledby','aria-describedby',...paintKeys];
  const geometry = {
    svg:['viewBox','width','height','x','y','preserveAspectRatio','version'], g:[], defs:[],
    clipPath:['clipPathUnits'], use:['href','x','y','width','height'],
    linearGradient:['href','x1','y1','x2','y2','gradientUnits','gradientTransform','spreadMethod'],
    radialGradient:['href','cx','cy','r','fx','fy','fr','gradientUnits','gradientTransform','spreadMethod'],
    stop:['offset'], path:['pathLength'], rect:['x','y','width','height','rx','ry','pathLength'],
    circle:['cx','cy','r','pathLength'], ellipse:['cx','cy','rx','ry','pathLength'],
    line:['x1','y1','x2','y2','pathLength'], polyline:['points','pathLength'], polygon:['points','pathLength'],
    title:[], desc:[]
  };
  const textTags=['title','desc'];
  const definitions=['linearGradient','radialGradient','clipPath','defs','stop'];
  const pointer = /url\(\s*(["']?)#([A-Za-z_][\w.:-]{0,127})\1\s*\)/ig;
  const numeric = '[+-]?(?:\\d+\\.?\\d*|\\.\\d+)(?:e[+-]?\\d+)?';
  const lengthPattern = new RegExp('^('+numeric+')(?:%|px|pt|pc|cm|mm|in|em|ex|rem|q)?$','i');
  const lengthKeys = new Set(['x','y','width','height','rx','ry','cx','cy','r','x1','x2','y1','y2','fx','fy','fr',
    'stroke-width','stroke-dashoffset','offset']);
  const nonnegative=new Set(['width','height','rx','ry','r','fr','stroke-width']);
  const identity=Object.freeze([1,0,0,1,0,0]);
  const multiply=(a,b)=>A.multiply(a,b).map(numberValue);
  const point=(a,p)=>A.point(a,p).map(numberValue);

  function matrix(text = '') {
    if (typeof text!=='string' || text.length>8192) throw new TypeError('SVG transform needs a bounded transform list');
    if (text.trim()==='none') return identity.slice();
    const commands=/([a-zA-Z]+)\s*\(([^()]*)\)/g;
    let at=0,result=identity,count=0;
    for (const match of text.matchAll(commands)) {
      const gap=text.slice(at,match.index);
      if (!(at ? /^[\s]*(?:,[\s]*)?$/ : /^\s*$/).test(gap) || ++count>96)
        throw new SyntaxError('Invalid SVG transform separator or count');
      at=match.index+match[0].length;
      const [,kind,list]=match,n=path.numbers(list),[x,y]=n;
      let next;
      if (kind==='matrix' && n.length===6) next=n;
      else if (kind==='translate' && [1,2].includes(n.length)) next=[1,0,0,1,x,y??0];
      else if (kind==='scale' && [1,2].includes(n.length)) next=[x,0,0,y??x,0,0];
      else if (kind==='rotate' && [1,3].includes(n.length)) {
        next=I.turn(x,n[1]??0,n[2]??0,n.length===3);
      } else if (['skewX','skewY'].includes(kind) && n.length===1 && Math.abs(x%180)!==90) {
        const skew=I.skew(x);
        next=kind==='skewX' ? [1,0,skew,1,0,0] : [1,skew,0,1,0,0];
      } else throw new SyntaxError('Invalid SVG transform ' + kind);
      result=multiply(result,next);
      if (result.some(v=>!Number.isFinite(v)||Math.abs(v)>1e12)) throw new RangeError('SVG transform exceeds its coordinate range');
    }
    if (!/^\s*$/.test(text.slice(at))) throw new SyntaxError('Invalid SVG transform list');
    return result.slice();
  }

  function viewBox(value) {
    if (value===undefined) return null;
    const box=Array.isArray(value) ? value : path.numbers(value);
    if (box.length!==4 || !Array.from(box).every(n=>Number.isFinite(n)&&Math.abs(n)<=1e9) || box[2]<=0 || box[3]<=0)
      throw new RangeError('SVG viewBox needs four finite values and positive width and height');
    return box.slice();
  }
  function preserve(value = 'xMidYMid meet') {
    const match=/^(none|x(?:Min|Mid|Max)Y(?:Min|Mid|Max))(?:\s+(meet|slice))?$/.exec(value.trim());
    if (!match) throw new TypeError('Invalid SVG preserveAspectRatio');
    return [match[1],match[2]??'meet'];
  }
  function viewport(box,w,h,aspect) {
    if (!box) return identity.slice();
    const [x,y,bw,bh]=box, [align,mode]=preserve(aspect);
    const ratio=value=>value==='Min'?0:value==='Mid'?.5:1;
    return I.viewport(x,y,bw,bh,w,h,align!=='none',mode==='slice',ratio(align.slice(1,4)),ratio(align.slice(5))).map(numberValue);
  }

  function xmlChar(n) {
    return n===9||n===10||n===13||n>=32&&n<=0xd7ff||n>=0xe000&&n<=0xfffd||n>=0x10000&&n<=0x10ffff;
  }
  function decode(xml) {
    const entities={amp:'&',lt:'<',gt:'>',quot:'"',apos:"'"};
    return xml.replace(/&(?:([^&;\s]{1,32});)?/g,(_,body)=>{
      if (Object.hasOwn(entities,body)) return entities[body];
      const numeric=/^#(?:x([0-9a-f]+)|(\d+))$/i.exec(body??'');
      const n=numeric && parseInt(numeric[1]??numeric[2],numeric[1]?16:10);
      if (!numeric || !xmlChar(n)) throw new SyntaxError('Invalid XML entity ' + (body??''));
      return String.fromCodePoint(n);
    });
  }
  function escaped(value) {
    const entities={'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&apos;','\n':'&#10;','\r':'&#13;','\t':'&#9;'};
    return value.replace(/[&<>"'\n\r\t]/g,c=>entities[c]);
  }
  function valueChars(value) {
    if (typeof value!=='string' || value.length>maxText) return false;
    for (const c of value) if (!xmlChar(c.codePointAt(0))) return false;
    return true;
  }
  function paint(prop,value) {
    const css=value.trim(), rest=css.replace(pointer,'');
    if (/(?:url|image|expression|var|attr)\s*\(/i.test(rest) ||
        /url\s*\(/i.test(css) && !['fill','stroke','clip-path'].includes(prop))
      throw new TypeError('SVG paint references must be local fragments');
    if (!css || !/^[\w\s#.,%()+\-/]*$/.test(rest))
      throw new TypeError('Invalid inline SVG presentation value for ' + prop);
    if (['fill-rule','clip-rule'].includes(prop) && !['nonzero','evenodd','inherit','initial','unset','revert'].includes(css))
      throw new TypeError('SVG winding rule must be nonzero or evenodd');
    if (lengthKeys.has(prop) && !['inherit','initial','unset','revert'].includes(css)) {
      const n=lengthPattern.exec(css);
      if (!n || !Number.isFinite(Number(n[1])) || Math.abs(Number(n[1]))>1e9 || nonnegative.has(prop)&&Number(n[1])<0)
        throw new RangeError('Invalid SVG length ' + prop);
    }
    return css;
  }
  function style(text='') {
    const props=Object.create(null);
    for (const entry of text.split(';').filter(row=>row.trim())) {
      const at=entry.indexOf(':'), prop=entry.slice(0,at).trim();
      if (at<0 || !paintKeys.includes(prop)) throw new TypeError('Unsupported inline SVG property ' + prop);
      props[prop]=paint(prop,entry.slice(at+1));
    }
    return props;
  }

  function attributes(tag,input) {
    if (!record(input) || Object.keys(input).length>80) throw new TypeError('SVG element needs a bounded attribute record');
    for (const [name, value] of Object.entries(input)) {
      if (!valueChars(value) || (!common.includes(name) && !geometry[tag].includes(name) &&
          !/^data-[a-z][\w.-]{0,75}$/.test(name)) || name==='data-ink-key')
        throw new TypeError('Unsupported SVG attribute ' + name + ' on ' + tag);
      if (name==='id' && !key(value)) throw new TypeError('SVG ID needs a local identifier');
      if (name==='href' && (!value.startsWith('#') || !key(value.slice(1))))
        throw new TypeError('SVG href must be a local fragment');
      if (paintKeys.includes(name)) paint(name,value);
      else if (name==='style') style(value);
      else if (['transform','gradientTransform'].includes(name)) matrix(value);
      else if (name==='viewBox') viewBox(value);
      else if (name==='preserveAspectRatio') preserve(value);
      else if (name==='points' && path.numbers(value).length%2) throw new TypeError('SVG points need paired coordinates');
      else if (name==='pathLength' && (!lengthPattern.test(value) || !Number.isFinite(Number(value)) || Number(value)<0))
        throw new TypeError('SVG pathLength needs a nonnegative number');
      else if (lengthKeys.has(name)) paint(name,value);
      else if (['gradientUnits','clipPathUnits'].includes(name) && !['userSpaceOnUse','objectBoundingBox'].includes(value))
        throw new TypeError('Invalid SVG unit system');
      else if (name==='spreadMethod' && !['pad','reflect','repeat'].includes(value)) throw new TypeError('Invalid SVG gradient spread');
    }
    return input;
  }
  function childOf(parent,tag) {
    if (!parent) return tag==='svg';
    if (textTags.includes(tag)) return !textTags.includes(parent);
    if (['linearGradient','radialGradient'].includes(parent)) return tag==='stop';
    if (parent==='clipPath') return shapeNames.includes(tag)||['g','use'].includes(tag);
    if (['svg','g','defs'].includes(parent)) return tag!=='stop';
    return false;
  }

  function parse(xml) {
    if (typeof xml!=='string' || !xml.length || !valueChars(xml) || new TextEncoder().encode(xml).length>maxText)
      throw new RangeError('SVG text exceeds its size or character budget');
    xml=xml.replace(/\r\n?/g,'\n');
    const elements=[], openings=[], stack=[], count={ n:0 };
    let root, at=xml.charCodeAt(0)===0xfeff ? 1 : 0, prefixed=false, declaration=false;
    function body(text) {
      if (!text.trim() && !textTags.includes(stack.at(-1)?.tag)) return;
      const node=stack.at(-1);
      if (!node || !textTags.includes(node.tag)) throw new SyntaxError('Unexpected SVG text outside title or desc');
      node.text+=text;
    }
    const start=/<(svg:)?([A-Za-z][\w-]*)/y, close=/<\/(svg:)?([A-Za-z][\w-]*)[\t\r\n ]*>/y;
    const attr=/[\t\r\n ]+([A-Za-z_][\w.:-]*)[\t\r\n ]*=[\t\r\n ]*(?:"([^"<]*)"|'([^'<]*)')/y;
    while (at<xml.length) {
      if (xml[at]!=='<') {
        const next=xml.indexOf('<',at);
        body(decode(xml.slice(at,next<0?xml.length:next)));
        at=next<0?xml.length:next;continue;
      }
      if (xml.startsWith('<!--',at)) {
        const end=xml.indexOf('-->',at+4);
        if (end<0 || xml.slice(at+4,end).includes('--')) throw new SyntaxError('Invalid SVG XML comment');
        at=end+3;continue;
      }
      if (xml.startsWith('<![CDATA[',at)) {
        const end=xml.indexOf(']]>',at+9);
        if (end<0 || !textTags.includes(stack.at(-1)?.tag)) throw new SyntaxError('CDATA is only allowed in SVG title and desc');
        body(xml.slice(at+9,end)); at=end+3;continue;
      }
      if (xml.startsWith('<?xml',at)) {
        const end=xml.indexOf('?>',at+5), header=xml.slice(at,end+2);
        if (end<0 || root || declaration || !/^<\?xml\s+version\s*=\s*(['"])1\.0\1(?:\s+encoding\s*=\s*(['"])utf-8\2)?(?:\s+standalone\s*=\s*(['"])(?:yes|no)\3)?\s*\?>$/i.test(header))
          throw new SyntaxError('Expected an SVG XML 1.0 UTF-8 declaration');
        declaration=true;at=end+2;continue;
      }
      close.lastIndex=at;
      const ending=close.exec(xml);
      if (ending) {
        const node=stack.pop();
        if (!node || node.tag!==ending[2] || node.prefix!==ending[1]) throw new SyntaxError('Mismatched SVG closing element');
        at=close.lastIndex;continue;
      }
      start.lastIndex=at;
      const opening=start.exec(xml);
      if (!opening) throw new SyntaxError('Unsupported SVG XML declaration or markup');
      const [,prefix,tag]=opening;
      if (!Object.hasOwn(geometry,tag)||!childOf(stack.at(-1)?.tag,tag)||(!stack.length&&root))
        throw new TypeError('Unsupported SVG element ' + tag + ' in this location');
      if (stack.length>=maxDepth || ++count.n>maxNodes) throw new RangeError('SVG exceeds its hierarchy budget');
      const raw=Object.create(null);
      at=start.lastIndex;
      while (true) {
        attr.lastIndex=at;
        const m=attr.exec(xml);
        if (!m) break;
        if (Object.hasOwn(raw,m[1]) || Object.keys(raw).length>=80) throw new SyntaxError('Duplicate or excess SVG attributes');
        raw[m[1]]=decode((m[2]??m[3]).replace(/[\t\n]/g,' '));at=attr.lastIndex;
      }
      while (/[\t\r\n ]/.test(xml[at]??'')) at++;
      const leaf=xml.startsWith('/>',at);
      if (!leaf && xml[at]!=='>') throw new SyntaxError('Expected a quoted SVG attribute or element end');
      at+=leaf?2:1;
      for (const [name, expected] of [['xmlns',ns],['xmlns:svg',ns],['xmlns:xlink',xlink]]) {
        if (raw[name]!==undefined && raw[name]!==expected) throw new TypeError('Unexpected SVG namespace ' + name);
      }
      if (!root && raw['xmlns:svg']===ns) prefixed=true;
      if (prefix && !prefixed) throw new SyntaxError('The SVG prefix needs its namespace on the root');
      const {xmlns,'xmlns:svg': _ns,'xmlns:xlink': _xlink,'xlink:href': linked,'data-ink-key': saved,d,...attrs}=raw;
      if (linked!==undefined) {
        if (attrs.href!==undefined && attrs.href!==linked) throw new TypeError('SVG href aliases disagree');
        attrs.href=linked;
      }
      if (d!==undefined && tag!=='path') throw new TypeError('Path data requires an SVG path element');
      const node={ key:saved??attrs.id,tag,attrs,
        ...(tag==='path' && {segments:path.parse(d??'')}),
        ...(textTags.includes(tag) ? {text:''} : {children:[]}) };
      elements.push(node);
      if (!root) root=node;
      const reserved=/^_ink([1-9][0-9]{0,3})$/.exec(node.key);
      openings.push({depth:stack.length,named:node.key!==undefined,reserved:reserved?Number(reserved[1]):0});
      if (!leaf) stack.push({ ...node, prefix, get text(){return node.text;}, set text(value){node.text=value;} });
    }
    if (!root || stack.length) throw new SyntaxError('SVG document needs one closed root element');
    D.assemble(openings).forEach(({name,parent},i)=>{
      if(name)elements[i].key='_ink'+name;
      if(parent<elements.length)elements[parent].children.push(elements[i]);
    });
    const document={format,version,root};
    index(document);
    return document;
  }

  function index(document) {
    if (!fields(document,['format','version','root']) || document.format!==format || document.version!==version)
      throw new TypeError('Expected version 1 Ink vector document');
    const nodes=new Map(), ids=new Map(), links=new Map();
    let segments=0,chars=0;
    function visit(node,parent,depth) {
      if (depth>=maxDepth || nodes.size>=maxNodes) throw new RangeError('SVG exceeds its hierarchy budget');
      if (!fields(node,['key','tag','attrs','segments','children','text']) || !key(node.key) || nodes.has(node.key) ||
          typeof node.tag!=='string' || !Object.hasOwn(geometry,node.tag) || !childOf(parent?.tag,node.tag))
        throw new TypeError('Invalid or duplicate SVG element key ' + node?.key);
      const {attrs,tag}=node;
      attributes(tag,attrs);
      if (tag==='path') segments+=path.validate(node.segments).length;
      else if (node.segments!==undefined) throw new TypeError('Only path elements have segments');
      if (segments>path.maxSegments) throw new RangeError('SVG exceeds its total segment budget');
      chars+=Object.values(attrs).reduce((sum,value)=>sum+value.length,0)+(node.text?.length??0);
      if (chars>maxText) throw new RangeError('SVG exceeds its attribute or text budget');
      if (attrs.id) {
        if (ids.has(attrs.id)) throw new TypeError('Duplicate SVG ID ' + attrs.id);
        ids.set(attrs.id,node);
      }
      nodes.set(node.key,{node,parent,depth});
      const refs=[];
      if (attrs.href) refs.push(attrs.href.slice(1));
      for (const attribute of ['fill','stroke','clip-path','style']) if (attrs[attribute]) {
        for (const ref of attrs[attribute].matchAll(pointer)) refs.push(ref[2]);
      }
      links.set(node.key,refs);
      if (textTags.includes(tag)) {
        if (!valueChars(node.text) || node.children!==undefined) throw new TypeError('Invalid SVG title or desc');
      } else {
        if (node.text!==undefined || !Array.isArray(node.children) || node.children.length>maxNodes)
          throw new TypeError('SVG elements need an ordered children list');
        for (const child of node.children) visit(child,node,depth+1);
      }
    }
    visit(document.root,null,0);
    const entries=[...nodes.values()],slots=new Map(entries.map(({node},i)=>[node,i])),missing=[];
    const graph=entries.map(({node})=>{
      const children=links.get(node.key).map(ref=>slots.get(ids.get(ref))??(entries.length+missing.push(ref)-1));
      for(const child of node.children??[])children.push(slots.get(child));
      return {children,segments:node.segments?.length??0};
    });
    const {code,id}=D.validate(graph);
    if(code===1)throw new RangeError('SVG exceeds its reference depth');
    if(code===2)throw new RangeError('Unresolved SVG fragment #'+missing[id-entries.length]);
    if(code===3)throw new RangeError('Circular SVG reference at '+entries[id].node.key);
    if(code===4)throw new RangeError('SVG exceeds its reference expansion budget');
    return {nodes,ids};
  }

  function valid(value) {
    try {index(value);return true;} catch {return false;}
  }
  function write(document) {
    const tags=Array.from(index(document).nodes.values(),({node,depth})=>{
      const attrs={...node.attrs};
      if (!depth) attrs.xmlns=ns;
      if (node.key!==attrs.id) attrs['data-ink-key']=node.key;
      if (node.tag==='path') attrs.d=path.encode(node.segments);
      const attributes=Object.entries(attrs).map(([name,value])=>' '+name+'="'+escaped(value)+'"');
      return {name:node.tag,attrs:attributes,depth,text:node.text!==undefined,
        content:escaped(node.text??''),empty:!node.children?.length};
    });
    const svg=D.serialize(tags).join('\n')+'\n';
    if (svg.length>maxText || new TextEncoder().encode(svg).length>maxText)
      throw new RangeError('SVG export exceeds its text budget');
    return svg;
  }
  function edit(source, requests) {
    if (!Array.isArray(requests) || requests.length>256) throw new TypeError('Vector edits accept up to 256 steps');
    if (!requests.length) { index(source); return source; }
    const document=structuredClone(source);
    let table=index(document).nodes;
    for (const request of requests) {
      const node=table.get(request?.key)?.node;
      if (!node) throw new RangeError('Unknown SVG element ' + request?.key);
      if (request.kind==='point' && fields(request,['kind','key','segment','handle','at','tangent','translateHandles']) && node.tag==='path') {
        node.segments=path.editPoint(node.segments,request.segment,request.handle,request.at,request);
      } else if (request.kind==='path' && fields(request,['kind','key','d']) && node.tag==='path') {
        node.segments=path.parse(request.d);
      } else if (request.kind==='segment' && fields(request,['kind','key','segment','value']) && node.tag==='path') {
        if (!Number.isSafeInteger(request.segment) || !node.segments[request.segment]) throw new RangeError('Unknown SVG segment');
        node.segments[request.segment]=structuredClone(request.value);
        path.validate(node.segments);
      } else if (request.kind==='attributes' && fields(request,['kind','key','attrs']) && record(request.attrs)) {
        for (const [name,value] of Object.entries(request.attrs)) {
          if (value===null) delete node.attrs[name];
          else if (name==='viewBox' && Array.isArray(value)) node.attrs[name]=viewBox(value).join(' ');
          else Object.defineProperty(node.attrs,name,{value,enumerable:true,writable:true,configurable:true});
        }
        attributes(node.tag,node.attrs);
      } else if (request.kind==='move' && fields(request,['kind','key','parent','index'])) {
        const before=table.get(node.key).parent, target=table.get(request.parent)?.node;
        if (!before||!target?.children||!childOf(target.tag,node.tag)) throw new RangeError('Choose a compatible SVG parent');
        const entries=[...table.values()],slots=new Map(entries.map(({node},i)=>[node,i]));
        const {cycle,limit:max}=E.move(entries.map(({parent})=>slots.get(parent)??entries.length),slots.get(node),slots.get(target),target.children.length);
        if(cycle)throw new RangeError('Cannot move an SVG node into its own subtree');
        const at=request.index??max;
        if (!Number.isSafeInteger(at)||at<0||at>max) throw new RangeError('SVG move index is outside its destination');
        before.children.splice(before.children.indexOf(node),1);
        target.children.splice(at,0,node);
        table.set(node.key,{node,parent:target});
      } else throw new TypeError('Unsupported vector edit for '+node.tag+': '+request.kind);
    }
    index(document);
    return document;
  }
  function describe(document) {
    const {nodes}=index(document);
    return { root:document.root.key, viewBox:viewBox(document.root.attrs.viewBox),
      elements:[...nodes.values()].map(({node,parent})=>({key:node.key,tag:node.tag,parent:parent?.key??null,
        ...(node.attrs.id && { id:node.attrs.id }), ...(node.segments && { segments:node.segments.length })})) };
  }

  return Object.freeze({format,version,parse,write,index,valid,edit,describe,matrix,multiply,point,viewBox,viewport,style,identity,
    shapeNames,maxText,definitions});

}
export function installVector({ink,provide,load}){
  const I=ink('portfield_vector'),A=ink('portfield_affine'),C=ink('portfield_contour'),
    E=ink('portfield_edit'),Pth=paths(I,C,E),V=resources(I,A,Pth,ink('portfield_document'),E);
  const maxExtent=4096, maxPixels=2**20;
  function length(attrs,name,fallback=0) {
    const value=attrs[name];
    if (value===undefined) return fallback;
    if (!/^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?(?:px)?$/i.test(value.trim()))
      throw new TypeError('Vector graph geometry needs user units or px for SVG '+name);
    return Number(value.trim().replace(/px$/i,''));
  }

  function shape(node) {
    const {tag,attrs}=node, zero=n=>length(attrs,n);
    if (tag==='path') return node.segments;
    if (tag==='line') return [['M',zero('x1'),zero('y1')],['L',zero('x2'),zero('y2')]];
    const decode=commands=>commands.map(({kind,values})=>['MLCQAZ'[kind],...values.map(numberValue)]);
    if (tag==='polyline'||tag==='polygon')return decode(C.polygon(Pth.numbers(attrs.points??''),tag==='polygon'));
    if (tag==='circle'||tag==='ellipse') {
      const [x,y]=[zero('cx'),zero('cy')], a=zero(tag==='circle'?'r':'rx'), b=tag==='circle'?a:zero('ry');
      return decode(C.oval(x,y,a,b));
    }
    if (tag==='rect') {
      const x=zero('x'),y=zero('y'),w=zero('width'),h=zero('height');
      if (!(w>0&&h>0)) return [];
      return decode(C.rectangle(x,y,w,h,length(attrs,'rx',zero('ry')),length(attrs,'ry',zero('rx'))));
    }
    throw new TypeError('Select an SVG path or basic shape for vector sampling');
  }

  function selected(source,key,screen) {
    const {nodes}=V.index(source), lookup=nodes.get(key);
    if (!lookup) throw new RangeError('Unknown vector element '+key);
    const {node}=lookup;
    const entries=[...nodes.values()],slots=new Map(entries.map(({node},i)=>[node,i]));
    const lineage=C.parents(entries.map(({parent,node})=>({parent:slots.get(parent)??entries.length,
      hidden:V.definitions.includes(node.tag)})),slots.get(node));
    if(lineage.hidden)throw new TypeError('Vector sampling requires a visible SVG shape outside definitions');
    const hierarchy=lineage.path.map(i=>entries[i].node);
    const root=hierarchy[0].attrs, box=V.viewBox(root.viewBox), rootTransform=V.matrix(root.transform);
    const windowTransform=screen ? V.viewport(box,...screen,root.preserveAspectRatio) : V.identity;
    const layers=hierarchy.map(({tag,attrs:a},i)=>{
      const css=V.style(a.style),rule=css['fill-rule']??a['fill-rule']??'';
      const matrix=i?V.matrix(a.transform):[];
      let nested=[];
      if(i&&tag==='svg'){
        const box=V.viewBox(a.viewBox);
        const width=length(a,'width',box?.[2]),height=length(a,'height',box?.[3]);
        if(box&&!(width>0&&height>0))throw new RangeError('Nested SVG viewBox needs positive viewport dimensions');
        const offset=[1,0,0,1,length(a,'x'),length(a,'y')];
        nested=V.multiply(offset,V.viewport(box,width,height,a.preserveAspectRatio));
      }
      return {matrix,nested,rule};
    });
    const {transform,elementTransform,rule}=C.context(rootTransform,windowTransform,layers);
    return {node,rule,curves:shape(node),transform:transform.map(numberValue),elementTransform:elementTransform.map(numberValue)};
  }

  function extract(source,key,{index=0,tolerance=.125,maxPoints=2048,space='document'}={}) {
    if (!['document','local'].includes(space)||!Number.isSafeInteger(index)||index<0)
      throw new RangeError('Vector contour needs an index and local or document coordinates');
    const context=selected(source,key);
    const points=Pth.flatten(context.curves,space==='document'?context.transform:[],{tolerance,maxPoints},2);
    if (!points[index]) throw new RangeError('No nonempty vector contour at index '+index);
    return {value:points[index], contours:points,
      info:{key,rule:context.rule,space,transform:context.transform,elementTransform:context.elementTransform}};
  }

  function fillMask(source,key,{width=128,height=128,samples=1,tolerance=.125,rule}={}) {
    if (![width,height].every(n=>Number.isSafeInteger(n)&&n>=1&&n<=maxExtent)||width*height>maxPixels||
        ![1,2,4].includes(samples)||rule!==undefined&&!['evenodd','nonzero'].includes(rule))
      throw new RangeError('Invalid vector fill extent, samples or winding rule');
    const context=selected(source,key,[width,height]), winding=rule??context.rule;
    const contours=Pth.flatten(context.curves,context.transform,{tolerance});
    const mask=ink('portfield_fill').mask(contours.map(row=>row.points.map(uv)),{width,height,samples,even:winding==='evenodd'});
    if(!mask.length)throw new RangeError('Vector fill exceeds its scanline budget');
    const data=new Float32Array(mask);
    return {value:load('KIT.procedural.graphImages.declare')({width,height,data,channels:1},{intent:'mask',precision:'float32'}),
      info:{key,rule:winding,samples,contours:contours.length,viewBox:V.viewBox(source.root.attrs.viewBox)}};
  }


  const root='KIT.procedural.vectorResources.';
  const api={importSVG:V.parse,exportSVG:V.write,edit:V.edit,describe:V.describe,handles:Pth.handles,path:extract,fillMask};
  const ops={import:p=>({value:V.parse(p.svg)}),export:p=>({value:V.write(p.source)}),
    edit:p=>({value:V.edit(p.source,p.edits)}),path:p=>extract(p.source,p.key,p.options),
    fillMask:p=>fillMask(p.source,p.key,p.options)};
  // XML tokenization and namespace processing remain host-side.
  for(const [key,fn] of Object.entries(api))provide(root+key,fn,{partial:key==='importSVG'});
  for(const [key,fn] of Object.entries(ops))provide(root+'operations.vector%2E'+key+'.run',fn,{partial:key==='import'});
}
