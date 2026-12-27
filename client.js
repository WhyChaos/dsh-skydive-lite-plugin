window.__ModuleLoader__.load({
  id: 'dsh-skydive-lite-plugin',
  factory(require) {
    const React = require('react')
    const {createPortal} = require('react-dom')
    const h = React.createElement

    // In rc.5 the official footer list is above the account. In the wide
    // sidebar, share the launcher's flex row with the built-in indicators.
    // React owns both the portal and its removal; no host styles are changed.
    function useAccountRow(anchor,wide) {
      const [row,setRow] = React.useState(null)
      React.useLayoutEffect(()=>{
        if (!wide) { setRow(null); return }
        const slot=anchor.current?.closest('[data-slot="sidebar.footer.action"]')
        const footer=slot?.parentElement?.parentElement
        if (!footer) return
        const refresh=()=>{
          const launcher=footer.querySelector('[data-slot="sidebar.settings"] [data-slot="settings.launcher"]')
          setRow(launcher?.parentElement ?? null)
        }
        refresh()
        // Settings can mount late or be replaced on an account plugin reload.
        const observer=new footer.ownerDocument.defaultView.MutationObserver(refresh)
        observer.observe(footer,{childList:true,subtree:true})
        return ()=>observer.disconnect()
      },[wide])
      return wide ? row : null
    }

    const mode=({visible,busy})=>visible?(busy?'running':'open'):'closed'
    function usePanelState() {
      const [phase,setPhase]=React.useState('closed')
      const generation=React.useRef(0)
      React.useEffect(()=>{
        const controller=new AbortController()
        const signal=controller.signal
        let timer
        const read=async previous=>{
          const tick=generation.current
          try {
            const response=await fetch('api/skydive-lite-plugin.status'+(previous?'?after='+previous:''),{
              method:'GET',cache:'no-store',signal
            })
            if (!response.ok) throw Error('Panel status unavailable')
            const snapshot=await response.json()
            if (signal.aborted) return
            if (typeof snapshot.visible!=='boolean'||typeof snapshot.busy!=='boolean') throw Error('Unknown status')
            const next=mode(snapshot)
            // Reconcile after a concurrent click using a fresh status, never a stale response.
            if (tick===generation.current) setPhase(next)
            timer=setTimeout(()=>read(tick===generation.current ? next : ''),100)
          } catch {
            if (!signal.aborted) timer=setTimeout(()=>read(''),2500)
          }
        }
        read('')
        return ()=>{controller.abort();clearTimeout(timer)}
      },[])
      return [phase,visible=>{
        generation.current++
        setPhase(visible?'open':'closed')
      }]
    }

    const glyph={width:20,height:20,viewBox:'0 0 24 24',fill:'none','aria-hidden':true,style:{display:'block',flex:'none'}}
    function cursor(){
      return h('svg',glyph,h('path',{fill:'currentColor',fillRule:'evenodd',
        d:'M12 2a10 10 0 1 0 0 20 10 10 0 1 0 0-20ZM7.9 7.6c-.3-.9.4-1.6 1.3-1.2l8 3.9c.9.5.8 1.5-.1 1.9L13 13.5l-1.6 4.1c-.4.9-1.5.8-1.8-.1z'}))
    }
    function chevron(){
      return h('svg',glyph,h('path',{d:'M6.5 9.25L12 14.75L17.5 9.25',stroke:'currentColor',strokeWidth:2.4,
        strokeLinecap:'round',strokeLinejoin:'round',opacity:.83}))
    }
    function Launcher({wide}) {
      const anchor=React.useRef(null)
      const row=useAccountRow(anchor,wide)
      const [phase,setVisible]=usePanelState()
      const [pending,setPending] = React.useState(false)
      const [error,setError] = React.useState(false)
      const [hover,highlight] = React.useState(false)
      const lock = React.useRef(false)
      async function toggle() {
        if (lock.current) return
        lock.current=true
        setPending(true)
        setError(false)
        try {
          const r=await fetch('api/skydive-lite-plugin.toggle',{method:'POST',cache:'no-store'})
          const value=r.ok ? await r.json() : null
          if (typeof value?.visible!=='boolean') throw Error('Cannot open panel')
          setVisible(value.visible)
        } catch {
          setError(true)
        } finally {
          lock.current=false
          setPending(false)
        }
      }
      const busy=phase==='running',visible=phase!=='closed'
      const title=error?'悬浮栏启动失败，点按重试':busy?'Skydive Lite Plugin 执行中，点击停止并收起':
        visible?'收起 Skydive Lite Plugin 悬浮栏':'显示或隐藏 Skydive Lite Plugin 悬浮栏'
      const size=wide?32:36
      // Keep the launcher at a single icon width across all phases.
      const button=h('button',{
        type:'button',onClick:toggle,title,'aria-label':title,'aria-busy':pending||busy,
        'aria-expanded':visible,'data-panel-state':phase,
        onMouseEnter:()=>highlight(true),onMouseLeave:()=>highlight(false),
        style:{
          display:'inline-flex',flex:'none',alignSelf:'center',alignItems:'center',justifyContent:'center',
          verticalAlign:'middle',lineHeight:0,margin:0,padding:0,
          width:size,height:size,boxSizing:'border-box',
          borderRadius:'var(--dsw-radius-md,10px)',border:0,cursor:pending?'progress':'pointer',
          background:hover?'var(--dsw-alias-interactive-bg-hover,rgba(127,127,127,.12))':'transparent',
          color:error?'var(--dsw-alias-danger,#cf4940)':
            busy?'var(--dsw-alias-link,#3964fe)':'var(--dsw-alias-label-secondary,#73777f)',
          opacity:pending?0.6:1,WebkitAppRegion:'no-drag'
        }
      },visible?chevron():cursor())
      return h('span',{ref:anchor,style:{display:'contents'}},row?createPortal(button,row):button)
    }
    return {
      inject:['slots'],
      apply(ctx) {
        ctx.slots.inject('sidebar.footer.action',()=>ctx.slots.register({
          name:'sidebar.footer.action',id:'skydive-lite-plugin',order:90,label:'Skydive Lite Plugin'
        }, Launcher))
      }
    }
  }
})
