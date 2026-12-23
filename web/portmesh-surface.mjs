import {point} from './geometry-values.mjs';

export const pair=([x,y])=>({x,y});
const tri=([a,b,c=b])=>({a:pair(a),b:pair(b),c:pair(c)});
const box=([l,t,h,b])=>({l,t,h,b});
const zero=[0,0];
const kinds=['boundary','non-manifold','unmapped','continuous','seam'];
const states=['missing','degenerate-geometry','degenerate-uv','ok'];

// Preserve Studio's edge identities, chart order and callback budgets at the ABI.
export function surface(I){
  const uvEpsilon=1e-12;
  const edgeKey = (a,b) => a < b ? a+'/'+b : b+'/'+a;
  const coordinate = (p,n) => Array.isArray(p) && p.length === n && Array.from(p).every(x=>Number.isFinite(x) && I.coordinate(x));
  const index = (i,n) => Number.isSafeInteger(i) && I.index(i,n);

  function validate(points, triangles, uvs, missing = false) {
    if (!Array.isArray(points) || !Array.from(points).every(p=>coordinate(p,3)) || points.length>260000 ||
        !Array.isArray(triangles) || triangles.length>500000 ||
        !Array.from(triangles).every(tri=>Array.isArray(tri) && tri.length===3 &&
          new Set(tri).size===3 && Array.from(tri).every(i=>index(i,points.length))))
      throw new TypeError('UV inspection needs bounded indexed triangles');
    if (uvs !== undefined && (!Array.isArray(uvs) || uvs.length !== triangles.length ||
        !Array.from(uvs).every(row=>missing && row == null ||
          Array.isArray(row) && row.length===3 && Array.from(row).every(p=>coordinate(p,2)))))
      throw new TypeError('Use one UV pair per triangle corner');
  }

  function edgeSet(edges, points, label) {
    if (!Array.isArray(edges) || edges.length>1500000 ||
        !Array.from(edges).every(edge=>Array.isArray(edge) && edge.length===2 &&
          edge[0]!==edge[1] && Array.from(edge).every(i=>index(i,points.length))))
      throw new TypeError(label+' need pairs of distinct vertex indices');
    return new Set(edges.map(([a,b])=>edgeKey(a,b)));
  }

  function topology(points, triangles, uvs, protectedSeams = [], cutSeams = []) {
    const authored=edgeSet(protectedSeams,points,'Protected seams'), cuts=edgeSet(cutSeams,points,'UV cuts');
    const positions=new Map();
    const aliases=points.map((p,i)=>{
      const key=p.join('/');
      if (!positions.has(key)) positions.set(key,i);
      return positions.get(key);
    });
    const edges=new Map();
    const chart=new Int32Array(triangles.length), parent=new Int32Array(triangles.length);
    for (let i=0;i<parent.length;i++) parent[i]=i;
    function root(i) {
      while (parent[i]!==i) {
        parent[i]=parent[parent[i]];
        i=parent[i];
      }
      return i;
    }
    for (const [face,ids] of triangles.entries()) for (let i=0;i<3;i++) {
      const j=(i+1)%3, forward=aliases[ids[i]]<=aliases[ids[j]];
      const from=forward?i:j, to=forward?j:i;
      const a=ids[from], b=ids[to], key=edgeKey(aliases[a],aliases[b]);
      if (!edges.has(key)) edges.set(key,{uses:[], protected:false});
      const edge=edges.get(key);
      if (authored.delete(edgeKey(a,b))) edge.protected=true;
      if (cuts.delete(edgeKey(a,b))) edge.cut=true;
      edge.uses.push({face,vertices:[a,b],uv:uvs?.[face] ? [uvs[face][from],uvs[face][to]] : null});
    }
    if (authored.size || cuts.size) throw new RangeError('A protected seam or UV cut is not a triangle edge');
    const seams=[], locked=new Set();
    for (const edge of edges.values()) {
      const {uses}=edge, a=uses[0], b=uses[1];
      const mapped=!!(a.uv && b?.uv);
      const kind=kinds[I.seam(uses.length,mapped,!!edge.cut,
        ...[...(a.uv??[zero,zero]),...(b?.uv??[zero,zero])].map(pair))];
      if (kind==='continuous') {
        const one=root(a.face), two=root(b.face);
        if (one!==two) parent[Math.max(one,two)]=Math.min(one,two);
      }
      if (kind!=='continuous' || edge.protected)
        seams.push({kind,protected:edge.protected,position:a.vertices.map(i=>points[i]),uses,...(edge.cut && {authored:true})});
      if (kind==='seam' || kind==='non-manifold' || edge.protected) for (const side of uses)
        for (const i of side.vertices) locked.add(i);
    }
    const charts=[], lookup=new Map();
    for (let i=0;i<chart.length;i++) {
      if (!uvs?.[i]) {chart[i]=-1; continue;}
      const id=root(i);
      if (!lookup.has(id)) {
        lookup.set(id,charts.length);
        charts.push([]);
      }
      chart[i]=lookup.get(id);
      charts[chart[i]].push(i);
    }
    return { chart, charts, seams, locked };
  }

  function bounds(points){
    const {l,t,h,b}=I.box(tri(points));
    return [l,t,h,b];
  }

  function sweep(items, expansion, spend, visit) {
    const sorted=items.slice().sort((a,b)=>a.box[0]-b.box[0] || a.id-b.id);
    for (let i=0;i<sorted.length;i++) {
      const a=sorted[i];
      for (let j=i+1;j<sorted.length;j++) {
        const b=sorted[j];
        const test=Number(I.sweep(box(a.box),box(b.box),expansion));
        if (!test) break;
        if (!spend()) return false;
        if (test===2) visit(a,b);
      }
    }
    return true;
  }
  const overlaps=(a,b,epsilon=uvEpsilon)=>I.overlaps(tri(a),tri(b),+epsilon);
  const segmentDistance=([a,b],[c,d])=>I.gap(pair(a),pair(b),pair(c),pair(d));
  function metrics([a,b,c],uv){
    const m=I.metrics(point(a),point(b),point(c),tri(uv||[zero,zero,zero]),!!uv);
    const state=states[m.state];
    if (!uv) return {worldArea:m.worldArea,state,uvArea:0,stretch:null,density:null};
    const basic={worldArea:m.worldArea,uvArea:m.uvArea,mirrored:m.mirrored,state};
    return state==='ok'?{...basic,density:m.density,stretch:m.stretch}:{...basic,stretch:null,density:null};
  }

  function inspect(source,{size=1024,padding=4,maxChecks=3000000,protectedSeams=source?.protectedSeams ?? [],cutSeams=source?.cutSeams ?? []}={}) {
    const {points,triangles,uvs}=source??{};
    validate(points,triangles,uvs,true);
    if (!uvs?.some(Boolean)) throw new TypeError('This mesh has no authored UVs in the selected set');
    const [width,height]=Array.isArray(size)?size:[size,size];
    if (Array.isArray(size) && size.length!==2 || ![width,height].every(n=>Number.isSafeInteger(n)&&n>=1&&n<=16384) ||
        !Number.isFinite(padding) || padding<0 || padding>256 ||
        !Number.isSafeInteger(maxChecks) || maxChecks<1 || maxChecks>16000000)
      throw new RangeError('UV inspection needs valid texture dimensions, padding and a bounded comparison count');
    const toTexels=uv=>uv.map(p=>{const {x,y}=I.texel(pair(p),width,height);return [x,y];});
    const {chart,charts,seams}=topology(points,triangles,uvs,protectedSeams,cutSeams);
    const faces=triangles.map((ids,id)=>{
      const uv=uvs[id] && toTexels(uvs[id]), box=uv&&bounds(uv);
      return {id,chart:chart[id],uv,box,...metrics(ids.map(i=>points[i]),uv),
        outside:Boolean(box && I.border({l:box[0],t:box[1],h:box[2],b:box[3]},width,height)<0)};
    });
    const rows=charts.map((ids,id)=>{
      let worldArea=0, uvArea=0, border=Infinity, maxStretch=null;
      for (const f of ids) {
        const face=faces[f];
        border=Math.min(border,I.border(box(face.box),width,height));
        if (face.state!=='ok') continue;
        worldArea+=face.worldArea;
        uvArea+=face.uvArea;
        maxStretch=Math.max(maxStretch??1,face.stretch);
      }
      return {id,faces:ids,density:worldArea>0?I.density(uvArea,worldArea):null,maxStretch,borderPadding:border,neighborPadding:null};
    });
    const overlapPairs=[], crowded=new Map();
    let checks=0, overlapCount=0;
    const spend=()=>checks<maxChecks && ++checks>0;
    function gap(a,b,distance) {
      if (a===b || distance>=padding) return;
      const key=edgeKey(a,b), old=crowded.get(key);
      if (old || crowded.size<4096) crowded.set(key,{charts:[Math.min(a,b),Math.max(a,b)],distance:Math.min(old?.distance??Infinity,distance)});
      for (const row of [rows[a],rows[b]]) row.neighborPadding=Math.min(row.neighborPadding??Infinity,distance);
    }
    const overlapComplete=sweep(faces.filter(f=>f.uvArea>uvEpsilon),0,spend,(a,b)=>{
      if (!overlaps(a.uv,b.uv)) return;
      overlapCount++;
      a.overlap=b.overlap=true;
      if (overlapPairs.length<4096) overlapPairs.push([a.id,b.id]);
      gap(a.chart,b.chart,0);
    });
    const borders=[];
    if (padding>0) for (const {kind,uses} of seams) if(kind!=='continuous') for (const side of uses) {
      if (!side.uv) continue;
      const uv=toTexels(side.uv);
      borders.push({id:borders.length,chart:chart[side.face],uv,box:bounds(uv)});
    }
    // Give the padding check its own comparison budget.
    const overlapChecks=checks;
    checks=0;
    const paddingComplete=sweep(borders,padding,spend,(a,b)=>{
      if (a.chart!==b.chart) gap(a.chart,b.chart,segmentDistance(a.uv,b.uv));
    });
    return {format:'ink-studio/mesh-uv-inspection',version:1,width,height,
      summary:{triangles:faces.length,charts:rows.length,uvSeams:seams.filter(e=>e.kind==='seam').length,
        protectedSeams:seams.filter(e=>e.protected).length,missing:faces.filter(f=>f.state==='missing').length,
        degenerate:faces.filter(f=>f.state.startsWith('degenerate')).length,outside:faces.filter(f=>f.outside).length,
        overlapPairs:overlapCount,paddingCharts:rows.filter(r=>r.borderPadding<padding || r.neighborPadding!==null).length},
      faces,charts:rows,seams,overlap:{pairs:overlapPairs,count:overlapCount,checks:overlapChecks,complete:overlapComplete},
      padding:{required:padding,pairs:[...crowded.values()],checks,complete:paddingComplete}};
  }

  // Compare a proposed local layout only where coordinates actually moved.
  function scanOverlaps(rows, coordinates, maxChecks, visit, eligible) {
    let checks = 0;
    const sheets = new Map();
    for (const [id, row] of rows.entries()) {
      const uv = coordinates(row);
      if (!sheets.has(row.material)) sheets.set(row.material, []);
      sheets.get(row.material).push({ row, id, uv, box: bounds(uv) });
    }
    for (const sheet of sheets.values()) {
      const complete = sweep(sheet, 0, () => checks < maxChecks && ++checks, (a, b) => {
        if ((!eligible || eligible(a.row, b.row)) && overlaps(a.uv, b.uv)) visit(a.row, b.row);
      });
      if (!complete) return { complete: false, checks };
    }
    return { complete: true, checks };
  }

  function changedOverlaps(rows, maxChecks, visit) {
    return scanOverlaps(rows, row => row.after, maxChecks, (a, b) => {
      if (!overlaps(a.before, b.before)) visit(a.face, b.face);
    }, (a, b) => a.changed || b.changed).complete;
  }

  function scanRows(vertices,{x,y,width,height},work,emit,sampled){
    const crop={l:x,t:y,h:width,b:height},t=tri(vertices),rows=I.rows(t,crop,sampled);
    for(let r=rows.lo;r<=rows.hi;r++){
      if(work.rows>=work.limit)return false;
      work.rows++;
      const {lo,hi}=I.scan(t,r,crop,sampled);
      if(lo<=hi && emit(r,lo,hi)===false && sampled)break;
    }
    return true;
  }
  const scanTriangle=(t,c,w,f)=>scanRows(t,c,w,f,false);
  const scanSampled=(t,c,w,f)=>scanRows(t,c,w,f,true);

  // Limit the temporary Ink lists for wide canvases.
  function countsAt(counts,offset,width,visit){
    let active=0;
    for(let x=0;x<width;x+=1024){
      const end=Math.min(x+1024,width);
      const run=I.prefix(Array.from(counts.subarray(offset+x,offset+end)),active);
      active=run.active;
      run.values.forEach((n,i)=>visit(x+i,n));
    }
  }

  function texelMask(triangles, width, height, {sampled=false} = {}) {
    const stride = width+1, counts = new Int32Array(stride*height);
    const crop = {x:0,y:0,width,height}, work = {rows:0,limit:4000000};
    const scan = sampled ? scanSampled : scanTriangle;
    for (const tri of triangles) if (!scan(tri,crop,work,(row,left,right)=>{
      counts[row*stride+left]++;
      counts[row*stride+right+1]--;
    })) throw new RangeError(sampled ? 'Face fill UV footprint exceeds its scanline budget.' :
      'UV guide fill exceeds its scanline budget. Choose fewer charts or a smaller canvas.');
    const mask = new Uint8Array(width*height);
    for (let y=0;y<height;y++) {
      countsAt(counts,y*stride,width,(x,n)=>{mask[y*width+x]=n>0;});
    }
    return {mask,scanlines:work.rows};
  }

  function sampleCoverage(faces, crop, image, maxRows = 4000000) {
    const {x,y,width,height} = crop, stride = width+1;
    const counts = new Int32Array(stride*height), perFace = [];
    const work = {rows:0,limit:maxRows};
    let complete = true;
    for (const triangles of faces) {
      const spans = new Map();
      let faceComplete = complete;
      if (complete) for (const tri of triangles) {
        if (!scanTriangle(tri,crop,work,(r,l,right)=>{
          if (!spans.has(r)) spans.set(r,[]);
          spans.get(r).push([l,right]);
        })) {
          complete = faceComplete = false;
          break;
        }
      }
      let texels = 0;
      for (const [r,ranges] of spans) {
        ranges.sort((a,b)=>a[0]-b[0]);
        const offset = (r-y)*stride;
        let [left,right] = ranges[0];
        const mark = ()=>{
          counts[offset+left]++;
          counts[offset+right+1]--;
          texels += right-left+1;
        };
        for (const [l,b] of ranges.slice(1)) {
          if (l<=right+1) right = Math.max(right,b);
          else { mark(); left = l; right = b; }
        }
        mark();
      }
      perFace.push({texels,complete:faceComplete});
    }
    let covered = 0, shared = 0, transparent = 0, translucent = 0;
    for (let r=0;r<height;r++) {
      countsAt(counts,r*stride,width,(c,active)=>{
        if (!active) return;
        covered++;
        if (active>1) shared++;
        const alpha = image.pixels[((r+y)*image.width+x+c)*4+3];
        if (alpha===0) transparent++;
        else if (alpha<255) translucent++;
      });
    }
    return {texels:width*height,covered,shared,transparent,translucent,opaque:covered-transparent-translucent,
      fraction:covered/(width*height),complete,scanlines:work.rows,perFace};
  }

  return {validate,topology,metrics,overlaps,scanOverlaps,changedOverlaps,inspect,scanSampled,texelMask,sampleCoverage};
}
