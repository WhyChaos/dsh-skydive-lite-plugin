import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import test from 'node:test'
import vm from 'node:vm'

const source=readFileSync(new URL('../client.js',import.meta.url),'utf8')
const slot='sidebar.footer.action'
const label='显示或隐藏 Skydive Lite Plugin 悬浮栏'

// A single isolated footer with React's ref-before-layout-effect ordering.
// The mock supplies no document or global selectors, only this sidebar's slots.
function fixture(fetch,watch=false) {
  let definition, component, dispose, launcher, index, commit
  const hooks=[], observers=new Set()
  const scheduled=new Set()
  const React={
    useEffect(run){
      const cell=hooks[index++] ??= {}
      if(watch && !cell.cleanup)cell.cleanup=run()
    },
    createElement:(type,props,...children)=>({type,props,children}),
    useRef(current){return hooks[index++] ??= {current}},
    useState(initial){
      const cell=hooks[index++] ??= {value:initial}
      return [cell.value,v=>{cell.value=v}]
    },
    useLayoutEffect(apply,[wide]){
      const cell=hooks[index++] ??= {}
      if(cell.wide!==wide) commit=()=>{
        cell.cleanup?.()
        cell.cleanup=apply()
        cell.wide=wide
      }
    }
  }
  class MutationObserver {
    constructor(callback){this.callback=callback}
    observe(node,opts){
      assert.equal(node,footer)
      assert.ok(opts.childList && opts.subtree)
      observers.add(this)
    }
    disconnect(){observers.delete(this)}
  }
  const footer={
    ownerDocument:{defaultView:{MutationObserver}},
    querySelector(selector){
      assert.equal(selector,'[data-slot="sidebar.settings"] [data-slot="settings.launcher"]')
      return launcher
    }
  }
  const anchor={closest(selector){
    assert.equal(selector,'[data-slot="'+slot+'"]')
    return {parentElement:{parentElement:footer}}
  }}
  const modules={react:React,'react-dom':{createPortal:(button,row)=>({button,row})}}
  vm.runInNewContext(source,{window:{__ModuleLoader__:{load(mod){definition=mod}}},fetch,AbortController,
    setTimeout(fn){scheduled.add(fn);return fn},
    clearTimeout(fn){scheduled.delete(fn)}})
  const plugin=definition.factory(name=>modules[name])
  plugin.apply({slots:{
    inject(name,apply){assert.equal(name,slot);dispose=apply()},
    register(opts,fn){
      assert.equal(opts.name,slot)
      assert.equal(opts.id,'skydive-lite-plugin')
      component=fn
      return ()=>{ for(const h of hooks) h.cleanup?.() }
    }
  }})
  function render(wide=true){
    index=0
    commit=null
    const span=component({wide})
    assert.equal(span.props.style.display,'contents')
    span.props.ref.current=anchor
    if(commit) {commit(); return render(wide)}
    const [child]=span.children
    return child.row ? child : {button:child}
  }
  return {
    render,dispose,observers,scheduled,
    async tick(){
      await new Promise(r=>setImmediate(r))
      for(const fn of [...scheduled]) { scheduled.delete(fn);fn() }
      await new Promise(r=>setImmediate(r))
    },
    setRow(row){
      launcher=row && {parentElement:row}
      for(const observer of observers) observer.callback()
    }
  }
}

test('wide account row gets one compact gray icon without modifying existing controls',()=>{
  const ui=fixture()
  const row=Object.freeze({children:Object.freeze(['account','connection','update'])})
  ui.setRow(row)
  const {row:target,button}=ui.render()
  assert.equal(target,row)
  assert.equal(button.type,'button')
  assert.equal(button.props['aria-label'],label)
  assert.equal(button.props.title,label)
  assert.equal(button.props.style.width,32)
  assert.equal(button.props.style.flex,'none')
  assert.equal(button.props.style.position,undefined)
  assert.match(button.props.style.color,/label-secondary/)
  assert.deepEqual(button.children.map(c=>c.type),['svg'])
  button.props.onMouseEnter()
  const hover=ui.render().button
  assert.equal(hover.props.style.color,button.props.style.color)
  assert.equal(hover.children[0].children[0].props.fill,'currentColor')
  assert.match(hover.props.style.background,/interactive-bg-hover/)
  ui.dispose()
  assert.equal(ui.observers.size,0)
})

test('local slot survives late settings mount, replacement and sidebar collapse',()=>{
  const ui=fixture()
  assert.equal(ui.render().row,undefined)
  assert.equal(ui.observers.size,1)
  const first={}, replacement={}
  ui.setRow(first)
  assert.equal(ui.render().row,first)
  ui.setRow(replacement)
  assert.equal(ui.render().row,replacement)
  const rail=ui.render(false)
  assert.equal(rail.row,undefined)
  assert.equal(rail.button.props.style.width,36)
  assert.equal(rail.button.props['aria-label'],label)
  assert.equal(ui.observers.size,0)
  assert.equal(ui.render().row,replacement)
  assert.equal(ui.observers.size,1)
  ui.setRow(null)
  assert.equal(ui.render().row,undefined)
  ui.dispose()
  assert.equal(ui.observers.size,0)
})

function checkChevron(button,wide,busy){
  const size=wide?32:36
  assert.equal(button.props.style.width,size)
  assert.equal(button.props.style.height,size)
  assert.equal(button.props['aria-expanded'],true)
  assert.equal(button.props['aria-busy'],busy)
  assert.match(button.props.style.color,busy?/dsw-alias-link/:/label-secondary/)
  assert.deepEqual(button.children.map(c=>c.type),['svg'])
  const [svg]=button.children
  assert.deepEqual(svg.children.map(c=>c.type),['path'])
  assert.equal(svg.children[0].props.stroke,'currentColor')
  assert.equal(svg.children[0].props.d,'M6.5 9.25L12 14.75L17.5 9.25')
}

test('the icon retains its POST lock, busy state, accessible error and retry across widths',async()=>{
  const calls=[], request=Promise.withResolvers()
  const ui=fixture((url,init)=>{
    calls.push([url,init.method,init.cache])
    return calls.length===1 ? request.promise : {ok:true,json:async()=>({visible:true})}
  })
  ui.setRow({})
  const pending=ui.render().button.props.onClick()
  assert.equal(ui.render(false).button.props['aria-busy'],true)
  await ui.render(false).button.props.onClick()
  assert.deepEqual(calls,[['api/skydive-lite-plugin.toggle','POST','no-store']])
  request.resolve({ok:false})
  await pending
  const failed=ui.render().button
  assert.equal(failed.props['aria-busy'],false)
  assert.match(failed.props['aria-label'],/重试/)
  await failed.props.onClick()
  assert.equal(calls.length,2)
  const opened=ui.render().button
  assert.match(opened.props['aria-label'],/收起/)
  assert.equal(opened.props['aria-expanded'],true)
  assert.equal(opened.props.style.alignSelf,'center')
  checkChevron(opened,true,false)
  ui.dispose()
})

test('sidebar follows native close, active work and stop, and disposes its status subscription',async()=>{
  let snapshot={visible:true,busy:false}
  const calls=[]
  const ui=fixture(async(url,init)=>{
    assert.equal(init.method,'GET')
    calls.push({url,signal:init.signal})
    return {ok:true,json:async()=>snapshot}
  },true)
  ui.setRow({})
  assert.equal(ui.render().button.props['data-panel-state'],'closed')
  await ui.tick()
  const opened=ui.render().button
  assert.equal(opened.props['data-panel-state'],'open')
  checkChevron(opened,true,false)
  checkChevron(ui.render(false).button,false,false)
  assert.equal(calls.at(-1).url,'api/skydive-lite-plugin.status?after=open')
  snapshot={visible:true,busy:true}
  await ui.tick()
  const working=ui.render().button
  assert.equal(working.props['data-panel-state'],'running')
  assert.equal(working.props['aria-busy'],true)
  assert.match(working.props.title,/停止/)
  checkChevron(working,true,true)
  checkChevron(ui.render(false).button,false,true)
  snapshot={visible:true,busy:false}
  await ui.tick()
  assert.equal(ui.render().button.props['data-panel-state'],'open')
  checkChevron(ui.render().button,true,false)
  snapshot={visible:false,busy:false}
  await ui.tick()
  assert.equal(ui.render().button.props['data-panel-state'],'closed')
  assert.equal(ui.render().button.children.length,1)
  ui.dispose()
  assert.equal(calls.at(-1).signal.aborted,true)
  assert.equal(ui.scheduled.size,0)
})
