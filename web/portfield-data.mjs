// Validate and materialize the finite JSON values accepted by procedural APIs.
export function json(value, path) {
    path = path || '$';
    if (value === null || typeof value === 'string' || typeof value === 'boolean') return value;
    if (typeof value === 'number' && Number.isFinite(value)) return value;
    if (Array.isArray(value)) return Array.from(value, (v, i) => json(v, path + '[' + i + ']'));
    if (
      value &&
      typeof value === 'object' &&
      (Object.getPrototypeOf(value) === Object.prototype || Object.getPrototypeOf(value) === null)
    ) {
      const out = {};
      for (const key of Object.keys(value)) {
        if (['__proto__', 'prototype', 'constructor'].includes(key)) throw new Error(path + ': unsafe key ' + key);
        out[key] = json(value[key], path + '.' + key);
      }
      return out;
    }
    throw new Error(path + ': expected finite JSON data');
  }

export function freeze(value){
  if(value&&typeof value==='object'){
    for(const child of Object.values(value))freeze(child);
    Object.freeze(value);
  }
  return value;
}
