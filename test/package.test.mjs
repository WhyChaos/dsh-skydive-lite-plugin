import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const read=file=>readFileSync(new URL('../'+file,import.meta.url),'utf8')
const pkg=JSON.parse(read('package.json'))

test('Harness, the sidebar and Cordis all refer to the public package',()=>{
  assert.equal(pkg.name,'dsh-skydive-lite-plugin')
  assert.ok(read('src/index.mjs').includes("export const name='"+pkg.name+"'"))
  assert.ok(read('client.js').includes("id: '"+pkg.name+"'"))
  assert.equal(read('cordis.patch.yml').match(/name:\s+(.+)/)[1],pkg.name)
  assert.equal(pkg.icon,'./icon.svg')
  assert.ok(read(pkg.icon).includes('fill="#fff"'))
})

test('the bundled helper matches the plugin version and the package excludes docs/',()=>{
  const info=read('native/Info.plist')
  assert.equal(read('bin/SkydiveLite.app/Contents/Info.plist'),info)
  assert.ok(info.includes('<key>CFBundleShortVersionString</key><string>'+pkg.version+'</string>'))
  assert.ok(pkg.files.includes('README.md'))
  assert.ok(!pkg.files.some(p=>p==='docs' || p.startsWith('docs/')))
})

test('the project and the plugin package use the MIT license',()=>{
  assert.equal(pkg.license,'MIT')
  assert.ok(pkg.files.includes('LICENSE'))
  assert.match(read('LICENSE'),/^MIT License/)
  assert.ok(read('LICENSE').includes('WhyChaos'))
})
