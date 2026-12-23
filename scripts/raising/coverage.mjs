import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {audit} from '@ink/web-compiler/typed/coverage';
export {measureSource} from '@ink/web-compiler/typed/coverage';

if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url))
  console.log(JSON.stringify(await audit(process.argv.slice(2))));
