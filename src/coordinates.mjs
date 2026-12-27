// Reuse only geometry already returned by the Host for this exact frame.
// The model chooses the target. These candidate boxes are strictly for drawing.
export function markHint(id,state,front) {
  const header='guide_mark frame='+id+' · box [左,上,右,下]，窗口左上角为原点，宽高各按 1000 换算。'
  if (!front?.bounds || front.windowId!==state?.windowId || typeof state.tree!=='string' ||
      !state.tree.split('\n',1)[0].includes('bounds=global-points')) return header
  const {x,y,width,height}=front.bounds
  if (!(width>0 && height>0)) return header
  const ratios=[]
  const ratio=t=>Math.max(0,Math.min(999,Math.round(1000*t)))
  for (const line of state.tree.split('\n')) {
    const m=/^\s*-?\s*\[(\d+)\]\s+AX(?!Window|Group|Application)\w+\b.*\bbounds=\[([0-9., -]+)\]\s*$/.exec(line)
    if (!m) continue
    const p=m[2].split(',').map(Number)
    if (p.length!==4 || !p.every(Number.isFinite)) continue
    const [left,top,w,h]=p
    if (w<=0 || h<=0 || left<x-2 || top<y-2 || left+w>x+width+2 || top+h>y+height+2) continue
    const box=[ratio((left-x)/width),ratio((top-y)/height),ratio((left+w-x)/width),ratio((top+h-y)/height)]
    if (box[2]<=box[0] || box[3]<=box[1]) continue
    ratios.push('['+m[1]+']='+JSON.stringify(box))
    if (ratios.length>=32) break
  }
  return ratios.length ? header+'\n控件编号 → box  '+ratios.join(' ') : header
}
