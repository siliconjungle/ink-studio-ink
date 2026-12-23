// SFNT table bounds, endian reads, and lazy font provider. Ink decodes
// coordinate streams and builds the transformed outlines on demand.
export function trueTypeReader(I,font){
  const fail = message => {
    throw new RangeError('TrueType: ' + message);
  };
  function reader(bytes) {
    const d = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    const range = (p, n) => {
      if (!Number.isSafeInteger(p) || p < 0 || p + n > d.byteLength) fail('truncated or invalid table offset');
    };
    return {
      bytes,
      length: bytes.length,
      u8(p) {
        range(p, 1);
        return d.getUint8(p);
      },
      i8(p) {
        range(p, 1);
        return d.getInt8(p);
      },
      u16(p) {
        range(p, 2);
        return d.getUint16(p);
      },
      i16(p) {
        range(p, 2);
        return d.getInt16(p);
      },
      u32(p) {
        range(p, 4);
        return d.getUint32(p);
      },
      slice(p, n) {
        range(p, n);
        return reader(bytes.subarray(p, p + n));
      }
    };
  }
  function tableDirectory(input) {
    const bytes =
      input instanceof ArrayBuffer
        ? new Uint8Array(input)
        : ArrayBuffer.isView(input)
          ? new Uint8Array(input.buffer, input.byteOffset, input.byteLength)
          : null;
    if (!bytes || bytes.length > 64 * 1024 * 1024) fail('expected at most 64 MiB of font bytes');
    const r = reader(bytes),
      signature = r.u32(0);
    if (signature !== 0x00010000 && signature !== 0x74727565)
      fail('expected an uncompressed glyf-based .ttf; CFF, WOFF and collections are unsupported');
    const count = r.u16(4);
    if (count > 256) fail('table budget exceeded');
    const tables = new Map();
    for (let i = 0; i < count; i++) {
      const p = 12 + i * 16,
        tag = String.fromCharCode(r.u8(p), r.u8(p + 1), r.u8(p + 2), r.u8(p + 3));
      if (tables.has(tag)) fail('duplicate table');
      tables.set(tag, r.slice(r.u32(p + 8), r.u32(p + 12)));
    }
    return tables;
  }

  function read(input, createFont, { name = 'TrueType', kerning: overrides = {} } = {}) {
    const tables = tableDirectory(input);
    const table = tag => tables.get(tag) ?? fail('missing ' + tag + ' table'),
      head = table('head'),
      hhea = table('hhea'),
      maxp = table('maxp'),
      loca = table('loca'),
      glyf = table('glyf'),
      hmtx = table('hmtx'),
      cmap = table('cmap');
    const unitsPerEm = head.u16(18),
      numGlyphs = maxp.u16(4),
      metrics = hhea.u16(34),
      longLoc = head.i16(50);
    if (!numGlyphs || !metrics || metrics > numGlyphs || ![0, 1].includes(longLoc)) fail('invalid glyph metrics');
    const locationTable=I.locations(Array.from(loca.bytes.subarray(0,(numGlyphs+1)*(longLoc?4:2))),
      numGlyphs,!!longLoc,glyf.length);
    if(locationTable.error===1)fail('truncated or invalid table offset');
    if(locationTable.error)fail('invalid loca range');
    const locations=locationTable.values;
    hmtx.slice(0, metrics * 4 + (numGlyphs - metrics) * 2);
    const advance = id => hmtx.u16(I.advanceOffset(id,metrics));
    const mappings = [];
    for (let i = 0; i < cmap.u16(2); i++) {
      const p = 4 + i * 8,
        platform = cmap.u16(p),
        encoding = cmap.u16(p + 2),
        offset = cmap.u32(p + 4);
      if (platform !== 0 && !(platform === 3 && (encoding === 1 || encoding === 10))) continue;
      const format = cmap.u16(offset);
      if (format === 4 || format === 12) mappings.push({ format, offset });
    }
    mappings.sort((a, b) => b.format - a.format);
    if (!mappings.length) fail('needs Unicode cmap format 4 or 12');
    const mapping = mappings[0],
      cm = cmap.slice(
        mapping.offset,
        mapping.format === 12 ? cmap.u32(mapping.offset + 4) : cmap.u16(mapping.offset + 2)
      );
    const gid=cp=>{
      if(mapping.format===4){
        const id=I.cmap4(Array.from(cm.bytes),+cp,numGlyphs);
        if(id===-1)fail('truncated or invalid table offset');
        if(id===-2)fail('invalid cmap segments');
        return id;
      }
      const count=cm.u32(12);
      if(count>1000001)fail('cmap group budget exceeded');
      cm.slice(16,count*12);
      let search={lo:0,hi:count-1};
      do{
        const first=I.cmapPage(search.lo,search.hi);
        if(!count)return 0;
        const page=cm.bytes.subarray(16+first*12,16+Math.min(count,first+256)*12);
        search=I.cmap12(Array.from(page),first,+cp,numGlyphs,search.lo,search.hi);
      }while(!search.done);
      return search.id;
    };
    const cache = new Map();
    let totalPoints = 0;
    function glyph(id, stack = []) {
      if (cache.has(id)) return cache.get(id);
      if (id >= numGlyphs || stack.includes(id) || stack.length > 16) fail('invalid or recursive composite glyph');
      const start = locations[id],
        end = locations[id + 1];
      if (start === end) {
        const empty = { contours: [], points: [], advance: advance(id) };
        cache.set(id, empty);
        return empty;
      }
      const g = glyf.slice(start, end - start),
        nc = g.i16(0),
        contours = [],
        points = [];
      let p = 10,
        glyphAdvance = advance(id);
      if (nc >= 0) {
        if (nc > 4096) fail('contour budget exceeded');
        const ends = [];
        for (let i = 0; i < nc; i++) {
          const e = g.u16(p);
          p += 2;
          if (i && e <= ends[i - 1]) fail('invalid contour endpoints');
          ends.push(e);
        }
        const n = nc ? ends.at(-1) + 1 : 0;
        if (n > 65536) fail('point budget exceeded');
        const instructions = g.u16(p);
        p += 2;
        g.slice(p, instructions);
        p += instructions;
        const flags = [];
        while (flags.length < n) {
          const f = g.u8(p++);
          flags.push(f);
          if (f & 8) {
            const repeats = g.u8(p++);
            if (flags.length + repeats > n) fail('invalid repeated flags');
            for (let j = 0; j < repeats; j++) flags.push(f);
          }
        }
        // A coordinate stream has at most four bytes per point, even when padded.
        const decoded=I.decode(flags,Array.from(g.bytes.subarray(p,p+4*n)));
        if(!decoded.valid)fail('truncated or invalid table offset');
        for(const point of decoded.points)points.push(point);
        let from = 0;
        for (const e of ends) {
          contours.push(points.slice(from, e + 1));
          from = e + 1;
        }
      } else {
        if (nc !== -1) fail('invalid composite contour count');
        let flags,
          instructions = false,
          parts = 0;
        do {
          if (++parts > 256) fail('composite component budget exceeded');
          flags = g.u16(p);
          instructions ||= !!(flags & 256);
          const child = g.u16(p + 2);
          p += 4;
          let a, b;
          if (flags & 1) {
            a = flags & 2 ? g.i16(p) : g.u16(p);
            b = flags & 2 ? g.i16(p + 2) : g.u16(p + 2);
            p += 4;
          } else {
            a = flags & 2 ? g.i8(p) : g.u8(p);
            b = flags & 2 ? g.i8(p + 1) : g.u8(p + 1);
            p += 2;
          }
          let xx = 1,
            xy = 0,
            yx = 0,
            yy = 1;
          const fixed = () => {
            const n = g.i16(p) / 16384;
            p += 2;
            return n;
          };
          if (flags & 8) xx = yy = fixed();
          else if (flags & 64) {
            xx = fixed();
            yy = fixed();
          } else if (flags & 128) {
            xx = fixed();
            yx = fixed();
            xy = fixed();
            yy = fixed();
          }
          const raw=glyph(child,[...stack,id]);
          if(flags&512)glyphAdvance=raw.advance;
          if(!(flags&2)&&(!points[a]||!raw.points[b]))fail('invalid composite point attachment');
          const transformed=I.composite(raw.points,{xx,xy,yx,yy},flags,a,b,points[a]??{x:0,y:0,on:false});
          let at = 0;
          for (const contour of raw.contours) {
            contours.push(transformed.slice(at, at + contour.length));
            at += contour.length;
          }
          points.push(...transformed);
          if (points.length > 65536) fail('composite point budget exceeded');
        } while (flags & 32);
        if (instructions) {
          const length = g.u16(p);
          g.slice(p + 2, length);
        }
      }
      totalPoints += points.length;
      if (totalPoints > 2000000) fail('decoded point budget exceeded');
      const result = { contours, points, advance: glyphAdvance };
      cache.set(id, result);
      return result;
    }
    function outline(id) {
      const cs = [];
      for (const raw of glyph(id).contours) {
        if (!raw.length) continue;
        const segments=I.contour(raw);
        const last=segments.at(-1);
        cs.push(last.kind===1?['M',last.x,last.y]:['M',last.u,last.v]);
        for(const {kind,x,y,u,v} of segments)cs.push(kind===1?['L',x,y]:['Q',x,y,u,v]);
        cs.push(['Z']);
      }
      return cs;
    }
    const legacy = new Map(),
      kern = tables.get('kern');
    if (kern && kern.u16(0) === 0) {
      let p = 4;
      for (let t = 0; t < kern.u16(2); t++) {
        const length = kern.u16(p + 2),
          coverage = kern.u16(p + 4),
          s = kern.slice(p, length);
        if (length < 6) fail('invalid kern subtable');
        if ((coverage & 0xff00) === 0 && (coverage & 7) === 1) {
          const n = s.u16(6);
          s.slice(14, n * 6);
          for (let i = 0; i < n; i++) {
            const q = 14 + i * 6,
              key = I.pair(s.u16(q),s.u16(q+2)),
              value = s.i16(q + 4);
            legacy.set(key, (coverage & 8 ? 0 : (legacy.get(key) ?? 0)) + value);
          }
        }
        p += length;
      }
    }
    const pairLookups = positioning(tables.get('GPOS'), tables.get('GDEF'));
    return createFont({
      name,
      unitsPerEm,
      ascender: hhea.i16(4),
      descender: hhea.i16(6),
      lineGap: Math.max(0, hhea.i16(8)),
      fallback: '?',
      glyphs: ch => {
        const id = gid(ch.codePointAt(0));
        if (!id) return null;
        return { id, advance: glyph(id).advance, commands: outline(id) };
      },
      kerning: (a, b) => {
        if (Object.hasOwn(overrides, a + ',' + b)) return overrides[a + ',' + b];
        const x = gid(a.codePointAt(0)),
          y = gid(b.codePointAt(0));
        const values=pairLookups.map(lookup=>lookup(x,y)).filter(value=>value!==null);
        return I.kerning(values,legacy.get(I.pair(x,y))??0);
      }
    });
  }
  function positioning(g, gdef) {
    if (!g) return [];
    const features = g.u16(6),
      lookups = g.u16(8),
      selected = new Set();
    for (let i = 0; i < g.u16(features); i++) {
      const p = features + 2 + i * 6,
        tag = String.fromCharCode(g.u8(p), g.u8(p + 1), g.u8(p + 2), g.u8(p + 3));
      if (tag !== 'kern') continue;
      const f = features + g.u16(p + 4);
      for (let j = 0; j < g.u16(f + 2); j++) selected.add(g.u16(f + 4 + j * 2));
    }
    function lookup(table,base,id,classes){
      const format=table.u16(base);
      const size=format===2?4+table.u16(base+2)*6:
        format===1&&classes?6+table.u16(base+4)*2:classes?2:4+table.u16(base+2)*2;
      const value=I.lookup(Array.from(table.bytes.subarray(base,base+size)),id,classes);
      if(value===-2)fail('truncated or invalid table offset');
      if(value===-3)fail(classes?'unsupported OpenType class definition':'unsupported GPOS coverage');
      return value;
    }
    const coverage=(base,id)=>lookup(g,base,id,false);
    const cls=(table,base,id)=>lookup(table,base,id,true);
    const pair = (p, a, b) => {
      const format = g.u16(p),
        index = coverage(p + g.u16(p + 2), a);
      if (index < 0) return null;
      const f1 = g.u16(p + 4),
        f2 = g.u16(p + 6);
      if (f1 > 255 || f2 > 255) fail('invalid GPOS value format');
      if (format === 1) {
        const n = g.u16(p + 8);
        if (index >= n) fail('invalid GPOS pair coverage');
        let at = p + g.u16(p + 10 + index * 2);
        const count = g.u16(at);
        at += 2;
        const stride=2+I.valueFormat(f1).width+I.valueFormat(f2).width;
        for(let left=count;left>0;left-=256){
          const size=Math.min(256,left);
          const bytes=g.bytes.subarray(at,at+size*stride);
          const result=I.pairSet(Array.from(bytes),b,size,f1,f2);
          if(!result.valid)fail('truncated or invalid table offset');
          if(result.found)return result.value;
          at+=size*stride;
        }
        return null;
      }
      if (format === 2) {
        const c1 = cls(g, p + g.u16(p + 8), a),
          c2 = cls(g, p + g.u16(p + 10), b),
          n1 = g.u16(p + 12),
          n2 = g.u16(p + 14);
        if (c1 >= n1 || c2 >= n2) fail('invalid GPOS class index');
        const pos=I.gpos(p,c1,c2,n2,f1,f2),format=I.valueFormat(f1);
        if(format.width)g.slice(pos,format.width);
        return format.hasAdvance?g.i16(pos+format.advance):0;
      }
      return null;
    };
    const result = [];
    for (const index of selected) {
      if (index >= g.u16(lookups)) fail('invalid GPOS lookup index');
      const l = lookups + g.u16(lookups + 2 + index * 2),
        type = g.u16(l),
        flags = g.u16(l + 2);
      // This API measures adjacent glyph pairs. IgnoreMarks can exclude either member using GDEF.
      const glyphClasses = flags === 8 ? gdef?.u16(4) : undefined;
      if (flags !== 0 && !glyphClasses || ![2, 9].includes(type)) continue;
      const subs = [];
      for (let j = 0; j < g.u16(l + 4); j++) {
        let p = l + g.u16(l + 6 + j * 2);
        if (type === 9) {
          if (g.u16(p) !== 1 || g.u16(p + 2) !== 2) continue;
          p += g.u32(p + 4);
        }
        subs.push(p);
      }
      result.push((a, b) => {
        if (glyphClasses && (cls(gdef, glyphClasses, a) === 3 || cls(gdef, glyphClasses, b) === 3)) return null;
        for (const p of subs) {
          const n = pair(p, a, b);
          if (n !== null) return n;
        }
        return null;
      });
    }
    return result;
  }
  return function trueType(bytes,options){return read(bytes,font,options);};
}
