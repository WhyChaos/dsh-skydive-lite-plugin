import test from 'node:test'
import assert from 'node:assert/strict'
import { markHint } from '../src/coordinates.mjs'
const front={windowId:'2644',bounds:{x:386,y:244,width:740,height:440}}
const tree='AX scope=window offsets=UTF-16 bounds=global-points\n- [0] AXWindow bounds=[386,244,740,440]\n  - [3] AXButton "格式" actions=["AXPress"] bounds=[682.0,498.0,148.0,62.0]\n - [4] AXButton bounds=[-148,100,148,62]'
test('translate native button geometry to the window frame, with no label or offscreen controls',()=>{
  const hint=markHint('f1',{windowId:'2644',tree},front)
  assert.match(hint,/\[3\]=\[400,577,600,718\]/)
  assert.doesNotMatch(hint,/格式|\[0\]=|\[4\]=/)
})
test('no stale or guessed boxes for another window or a different coordinate system',()=>{
  for (const observation of [{windowId:'2645',tree},{windowId:'2644',tree:tree.replace('global-points','pixels')},null])
    assert.doesNotMatch(markHint('f2',observation,front),/\[3\]=/)
})
