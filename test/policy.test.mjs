import test from 'node:test'
import assert from 'node:assert/strict'
import { OverlayFrame,hostFocus,observation,avoidRegion,pointerRegion,sameFront } from '../src/policy.mjs'
const f={bundleId:'org.example.editor',pid:101,windowId:'12',bounds:{x:-810,y:80,width:800,height:500}}
const p={appHandle:'app_1',windowId:'12'}
const row={windowId:'12',bounds:f.bounds,onCurrentSpace:true,isOnScreen:true}
const state={...p,focusedWindowId:'12',windows:[row]}
const input={method:'getState',params:p}
const moved={...f,bounds:{...f.bounds,x:-700}}
const other={...f,windowId:'13'}

test('activation and focus must come from matching host responses',()=>{
  const response={foreground:{targetPid:101,after:{frontPid:101,focusedWindowId:'12'}}}
  const expected={pid:101,windowId:'12'}
  assert.deepEqual(hostFocus({method:'activate'},JSON.stringify(response)),expected)
  response.foreground.targetPid=999
  assert.equal(hostFocus({method:'activate'},response),undefined)
  assert.deepEqual(hostFocus(input,state,f),expected)
  assert.equal(hostFocus(input,{...state,focusedWindowId:'23'},f),undefined)
  assert.equal(hostFocus(input,state,other),undefined)
  assert.equal(hostFocus(input,{...state,appHandle:'unexpected'},f),undefined)
  assert.equal(hostFocus(input,{...state,windows:[{...row,isOnScreen:false}]},f),undefined)
})
test('an off-screen, background or stale result is never a drawing target',()=>{
  assert.deepEqual(observation('getState',p,state,f),f)
  assert.deepEqual(observation('screenshot',p,row,f),f)
  for(const front of [null,moved,other,{...f,pid:0}])assert.equal(observation('getState',p,state,front),undefined)
  for(const w of [{...row,onCurrentSpace:false},{...row,isOnScreen:false},{...row,bounds:null}])
    assert.equal(observation('getState',p,{...state,windows:[w]},f),undefined)
  assert.equal(observation('getState',{...p,appHandle:'abc'},state,f),undefined)
  assert.equal(observation('screenshot',p,row,other),undefined)
  assert.equal(observation('click',p,state,f),undefined)
})
test('drawing needs the current foreground geometry and expires on change',()=>{
  const o=new OverlayFrame()
  assert.ok(o.canMark(f))
  for(const next of [null,moved,other,{...f,pid:999},{...f,bundleId:'org.example.app'}]){
    o.remember(f)
    assert.deepEqual(o.frame,{windowId:'12',bounds:f.bounds})
    assert.equal(o.canMark(f),undefined)
    assert.ok(o.canMark(next))
    assert.equal(o.frame,null)
  }
})
test('permission replies are tied to the same focus and bounds',()=>{
  assert.ok(sameFront(f,{...f}))
  for(const front of [null,other,moved,{...f,pid:77}])assert.equal(sameFront(f,front),false)
})
test('avoid the pointer in display points without modifying official arguments',()=>{
  const normalized=Object.freeze({...p,normalized:true,x:250,y:500})
  const pixel={...p,x:400,y:500}
  const image={...p,width:800,height:500,pixelWidth:1600,pixelHeight:1000}
  const expected={x:-620,y:320,width:20,height:20}
  assert.deepEqual(avoidRegion(normalized,f),expected)
  assert.deepEqual(avoidRegion(pixel,f,image),expected)
  assert.equal(avoidRegion(pixel,f),undefined)
  assert.equal(avoidRegion(pixel,other,image),undefined)
  assert.equal(avoidRegion(pixel,f,{...image,appHandle:'invalid'}),undefined)
  assert.deepEqual(avoidRegion({...p,fromX:800,fromY:750,toX:400,toY:500},f,image),
    {...expected,width:220,height:145})
})

test('RC1 normalized input matches screenshot pixels on Retina, including window edges',()=>{
  const front={...f,bounds:{x:0,y:0,width:1200,height:800}}
  const image={...p,width:1200,height:800,pixelWidth:2400,pixelHeight:1600}
  const center={x:590,y:390,width:20,height:20}
  assert.deepEqual(avoidRegion({...p,x:500,y:500,normalized:true},front,image),center)
  assert.deepEqual(avoidRegion({...p,x:1200,y:800},front,image),center)
  assert.deepEqual(avoidRegion({...p,x:999,y:999,normalized:true},f),{x:-21,y:569,width:20,height:20})
  assert.equal(avoidRegion({...p,x:5,y:10,moveBy:true},front,image),undefined)
  assert.equal(avoidRegion({...p,x:-3,y:1,moveBy:true},front,image),undefined)
  assert.equal(avoidRegion({...p,x:1,y:1000,normalized:true},front,image),undefined)
  assert.equal(avoidRegion({...p,x:500,y:500,relative:true},front,image),undefined)
  assert.equal(avoidRegion({...p,x:2400,y:0},front,image),undefined)
})

test('only resolved Host pointer targets reserve space, including reversed drags',()=>{
  const pointer=Object.freeze({type:'pointer',x:190,y:370,gesture:{kind:'drag',toX:90,toY:30}})
  assert.deepEqual(pointerRegion(pointer,f),{x:-730,y:100,width:120,height:360})
  assert.equal(pointerRegion(pointer,null),undefined)
  assert.equal(pointerRegion({type:'text',text:'secret'},f),undefined)
  assert.equal(pointerRegion({type:'key',key:'a'},f),undefined)
  assert.equal(pointerRegion({...pointer,x:NaN},f),undefined)
})
