import test from 'node:test'
import assert from 'node:assert/strict'
import { spawn, spawnSync } from 'node:child_process'
import { openPanel } from '../src/bridge.mjs'

test('signed macOS helper with click-through layout and geometry self-tests',()=>{
  const exe=new URL('../bin/SkydiveLite.app/Contents/MacOS/SkydiveLite',import.meta.url).pathname
  const check=spawnSync('/usr/bin/codesign',['--verify','--strict',decodeURIComponent(exe)])
  assert.equal(check.status,0,String(check.stderr))
  const result=spawnSync(decodeURIComponent(exe),['--self-test'])
  assert.equal(result.status,0,String(result.stderr))
})

test('real helper and JS bridge exchange IDs and fail closed without a display',{timeout:4000},async t=>{
  const ui=openPanel({spawn({argv:[file,...args],cwd}){
    const child=spawn(file,args,{cwd,stdio:'pipe'})
    const done=new Promise(resolve=>{ child.once('exit',resolve); child.once('error',resolve) })
    return {stdin:child.stdin,stdout:child.stdout,stderr:child.stderr,done,terminate:()=>child.kill()}
  }},{headless:true})
  t.after(()=>ui.close())
  const ready=await new Promise(resolve=>ui.onEvent(resolve))
  assert.equal(ready.type,'ready')
  const results=await Promise.all(['front','mark','avoid','front'].map(type=>ui.request({type})))
  assert.deepEqual(results.map(r=>r.type),['front','marked','avoided','front'])
  assert.equal(new Set(results.map(r=>r.id)).size,4)
  assert.equal(results[0].pid,0)
  assert.ok(results[1].ok===false && results[2].ok===false)
  const said=await ui.request({type:'say',text:'hi',final:true})
  assert.equal(said.type,'said')
  assert.equal(said.ok,false)
  const reply=new Promise(resolve=>ui.onEvent(resolve))
  ui.send({type:'permission',id:'test-1',kind:'app',title:'WPS',detail:'Test',allow:'Y',deny:'N'})
  assert.deepEqual(await reply,{type:'decision',id:'test-1',choice:'dismiss'})
  ui.close()
  await assert.rejects(ui.request({type:'front'}),/disconnected/)
})

test('sidebar starts the real helper lazily and alternates show/hide',{timeout:8000},async t=>{
  const {lazyPanel}=await import('../src/bridge.mjs')
  let starts=0
  const ui=lazyPanel({spawn({argv:[file,...args],cwd}){
    starts++
    assert.deepEqual(args,[])
    const child=spawn(file,['--headless'],{cwd,stdio:'pipe'})
    const done=new Promise(resolve=>{child.once('exit',resolve);child.once('error',resolve)})
    return {stdin:child.stdin,stdout:child.stdout,stderr:child.stderr,done,terminate:()=>child.kill()}
  }})
  t.after(()=>ui.close())
  assert.equal(starts,0)
  assert.equal(ui.send({type:'status',busy:false}),false)
  const first=ui.toggle()
  assert.equal(first,ui.toggle())
  assert.equal(await first,true)
  assert.equal(await ui.toggle(),false)
  assert.equal(await ui.toggle(),true)
  assert.equal(starts,1)
  ui.close()
  await assert.rejects(ui.toggle(),/disconnected/)
})
