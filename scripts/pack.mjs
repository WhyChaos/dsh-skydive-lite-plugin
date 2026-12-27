import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {cpSync,mkdirSync,mkdtempSync,readFileSync,rmSync,writeFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'

const root=fileURLToPath(new URL('..',import.meta.url))
const pkg=JSON.parse(readFileSync(join(root,'package.json'),'utf8'))
const out=resolve(root,'dist')
const stage=mkdtempSync(join(tmpdir(),'skydive-pack-'))
try {
  mkdirSync(out,{recursive:true})
  // Harness shows the package description above the installed README.
  for(const name of ['package.json',...pkg.files]){
    if(name==='README.md'){
      writeFileSync(join(stage,name),`详细信息请参阅 [GitHub 仓库](${pkg.homepage})。\n`)
      continue
    }
    cpSync(join(root,name),join(stage,name),{recursive:true})
  }
  const [pack]=JSON.parse(execFileSync('npm',['pack','--offline','--ignore-scripts','--json','--pack-destination',out],{cwd:stage,encoding:'utf8'}))
  if(pack.files.some(f=>/^(releases|docs\/demo)\//.test(f.path))) throw Error('Unexpected media in package')
  for(const required of ['LICENSE','bin/SkydiveLite.app/Contents/MacOS/SkydiveLite','src/index.mjs','README.md']){
    if(!pack.files.some(f=>f.path===required)) throw Error('Missing in package: '+required)
  }
  const path=join(out,pack.filename)
  const digest=createHash('sha256').update(readFileSync(path)).digest('hex')
  writeFileSync(path+'.sha256',digest+'  '+pack.filename+'\n')
  console.log(pack.filename,pack.size+' bytes',digest)
} finally {
  rmSync(stage,{recursive:true,force:true})
}
