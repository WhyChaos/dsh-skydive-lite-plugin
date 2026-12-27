// This module owns overlay geometry only. Harness owns desktop operations.
const validId = id => typeof id === 'string' && id.length > 0
const boundsOK = b => b && [b.x,b.y,b.width,b.height].every(Number.isFinite) && b.width > 0 && b.height > 0
const sameBounds = (a,b) => boundsOK(a) && boundsOK(b) && ['x','y','width','height'].every(k => Math.abs(a[k]-b[k]) <= 1)
const hasProcess = f => validId(f?.bundleId) && Number.isInteger(f.pid) && f.pid > 0
const visible = f => hasProcess(f) && validId(f.windowId) && boundsOK(f.bounds)
const same = (a,b) => visible(a) && visible(b) && a.bundleId === b.bundleId && a.pid === b.pid && a.windowId === b.windowId
// Only the official host can supply this hint. A model's requested window ID
// alone is never evidence of focus. The native helper independently checks
// the foreground PID and the adjacent title-bar control before using it.
export function hostFocus({method,params}, value, before) {
  if (typeof value==='string') {
    try { value=JSON.parse(value) } catch { return }
  }
  if (method==='activate') {
    const f=value?.foreground, a=f?.after
    if (Number.isInteger(a?.frontPid) && a.frontPid>0 && a.frontPid===f.targetPid && validId(a.focusedWindowId))
      return {pid:a.frontPid,windowId:a.focusedWindowId}
  }
  if (method==='getState' && visible(before) && value?.appHandle===params.appHandle &&
      (params.windowId==null || params.windowId===value.windowId) &&
      (value.windowId===before.windowId || value.windows?.some?.(w=>w?.windowId===before.windowId)) &&
      validId(value.focusedWindowId) && Array.isArray(value.windows) &&
      value.windows.some(w=>w?.windowId===value.focusedWindowId && w.isOnScreen && w.onCurrentSpace))
    return {pid:before.pid,windowId:value.focusedWindowId}
}

export function observation(method, params, result, front) {
  if (!visible(front) || !['getState','screenshot'].includes(method) || !result ||
      result.windowId!==front.windowId || (params.windowId && params.windowId!==result.windowId)) return
  if (method==='getState' && result.appHandle!==params.appHandle) return
  const row=method==='screenshot'?result:result.windows?.find(w=>w?.windowId===result.windowId)
  if (row?.isOnScreen===false || row?.onCurrentSpace===false || !sameBounds(row?.bounds,front.bounds)) return
  return {pid:front.pid,bundleId:front.bundleId,windowId:front.windowId,bounds:{...front.bounds}}
}

export function sameFront(before,now) {
  return !!before && !!now && before.pid===now.pid && before.bundleId===now.bundleId &&
    before.windowId===now.windowId && (before.bounds==null && now.bounds==null || sameBounds(before.bounds,now.bounds))
}

// Data for positioning a click-through drawing is short lived. It is never
// used as a prerequisite for mouse, keyboard, clipboard or other native calls.
export class OverlayFrame {
  #source
  #time
  clear(){this.#source=null}
  remember(source){this.#source=source; this.#time=Date.now()}
  get frame(){
    if (!this.#source || Date.now()-this.#time>60000) return null
    const {windowId,bounds}=this.#source
    return {windowId,bounds:{...bounds}}
  }
  canMark(front){
    if (!this.frame || !same(this.#source,front) || !sameBounds(this.#source.bounds,front?.bounds)) {
      this.clear()
      return '请重新观察要标注的前台窗口。'
    }
  }
}

// CUA has already resolved the coordinates in its prepare event, including
// any pointer reported for moveBy and the center of an AX element.
export function pointerRegion(input,front) {
  if (input?.type!=='pointer' || !visible(front)) return
  const {x,y,gesture}=input
  const drag=gesture?.kind==='drag'
  const right=drag?gesture.toX:x, bottom=drag?gesture.toY:y
  if (![x,y,right,bottom].every(Number.isFinite)) return
  return {x:front.bounds.x+Math.min(x,right)-10,y:front.bounds.y+Math.min(y,bottom)-10,
    width:Math.abs(right-x)+20,height:Math.abs(bottom-y)+20}
}

// Only preflight explicit system input. This never changes the Host request.
// Signed deltas have no known destination until CUA resolves them.
export function avoidRegion(p,front,image) {
  if (!visible(front) || p.windowId!==front.windowId || 'moveBy' in p || 'relative' in p) return
  const {width,height}=front.bounds
  const normalized=p.normalized===true
  if (!normalized && (!image || image.appHandle!==p.appHandle || image.windowId!==front.windowId ||
      image.width!==width || image.height!==height || !(image.pixelWidth>0 && image.pixelHeight>0))) return
  const point=(v,size,pixels)=>{
    if (!Number.isFinite(v) || v<0) return
    if (normalized) return Number.isInteger(v) && v<1000 ? Math.min(v/1000*size,Math.max(0,size-1)) : undefined
    if (v<pixels) return v*size/pixels
  }
  const x=v=>point(v,width,image?.pixelWidth), y=v=>point(v,height,image?.pixelHeight)
  const drag='fromX' in p
  return pointerRegion({type:'pointer',x:x(drag?p.fromX:p.x),y:y(drag?p.fromY:p.y),
    gesture:drag?{kind:'drag',toX:x(p.toX),toY:y(p.toY)}:undefined},front)
}
