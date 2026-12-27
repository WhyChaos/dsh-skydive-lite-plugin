import { dirname } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createInterface } from 'node:readline'
import { randomUUID } from 'node:crypto'

// Fixed executable and anonymous pipes only. Nothing from the model becomes a path or an argv item.
export function openPanel(subprocess,{headless = false} = {}) {
  const executable = fileURLToPath(new URL('../bin/SkydiveLite.app/Contents/MacOS/SkydiveLite', import.meta.url))
  const child = subprocess.spawn({
    argv:headless ? [executable,'--headless'] : [executable], cwd:dirname(executable),
    stdio:{stdin:'pipe',stdout:'pipe',stderr:'pipe'}, graceMs:1200
  })
  return pipePanel(child)
}

export function pipePanel(child) {
  const waiters = new Map()
  let listener = () => {}, closed = false, ready = false, exited = false
  const lines = createInterface({input:child.stdout, crlfDelay:Infinity})
  function send(message) {
    if (closed || !child.stdin.writable) return false
    child.stdin.write(JSON.stringify(message)+'\n')
    return true
  }
  function request(message) {
    const id = randomUUID()
    return new Promise((resolve,reject) => {
      const timer = setTimeout(() => {
        waiters.delete(id)
        reject(Error('Panel timeout'))
      }, 1800)
      waiters.set(id, {type:({mark:'marked',avoid:'avoided',say:'said'})[message.type] ?? 'front',finish(response) {
        clearTimeout(timer)
        waiters.delete(id)
        if (response) resolve(response)
        else reject(Error('Panel disconnected'))
      }})
      if (!send({...message,id})) waiters.get(id)?.finish()
    })
  }
  function close() {
    if (closed) return
    send({type:'quit'})
    closed = true
    for (const w of waiters.values()) w.finish()
    lines.close()
    child.stdin.end()
    if (!exited) setTimeout(() => {
      if (!exited) child.terminate()
    },1200).unref()
  }
  function disconnect() {
    if (closed) return
    close()
    listener({type:'disconnected',ready})
  }
  const finished=()=>{exited=true;disconnect()}
  child.done.then(finished,finished)
  child.stderr.on('error',disconnect)
  child.stderr.resume()
  child.stdin.on('error',disconnect)
  child.stdout.on('error',disconnect)
  lines.on('line',raw=>{
    if (closed || raw.length>131072) return
    let msg
    try { msg=JSON.parse(raw) } catch { return }
    const w = waiters.get(msg?.id)
    if (w && msg.type===w.type) return w.finish(msg)
    if (msg?.type==='ready') ready=true
    if (['submit','stop','close','decision','marksCleared','ready','visibility'].includes(msg?.type)) listener(msg)
  })
  return {onEvent(fn){listener=fn},request,send,close}
}

// Keep a single set of Harness listeners. The signed UI process is created
// on the first sidebar click, and can be restarted after the menu's Quit.
export function lazyPanel(subprocess) {
  let panel=null, listener=()=>{}, wait=null, closed=false
  const disconnected=()=>Error('Panel disconnected')
  function settle(visible) {
    if (!wait) return
    const {timer,resolve,reject}=wait
    clearTimeout(timer)
    wait=null
    if (typeof visible==='boolean') resolve(visible)
    else reject(disconnected())
  }
  function detach() {
    const previous=panel
    panel=null
    settle()
    previous?.close()
  }
  function toggle() {
    if (closed) return Promise.reject(disconnected())
    if (wait) return wait.promise
    const {promise,resolve,reject}=Promise.withResolvers()
    const timer=setTimeout(()=>{
      detach()
      listener({type:'disconnected',ready:false})
    },6000)
    wait={promise,resolve,reject,timer}
    try {
      if (panel) {
        if (!panel.send({type:'toggle'})) throw disconnected()
      } else {
        const instance=panel=openPanel(subprocess)
        instance.onEvent(event=>{
          if (panel!==instance) return
          if (event.type==='ready') instance.send({type:'show'})
          if (event.type==='visibility') settle(event.visible)
          if (event.type==='close'||event.type==='disconnected') detach()
          listener(event)
        })
      }
    } catch {
      detach()
      listener({type:'disconnected',ready:false})
    }
    return promise
  }
  return {
    onEvent(fn){listener=fn},toggle,
    send(message){return panel?.send(message) ?? false},
    request(message){return panel?.request(message) ?? Promise.reject(disconnected())},
    close(){closed=true;detach()}
  }
}
