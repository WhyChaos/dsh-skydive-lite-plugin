import * as Bash from '@deepseek-ai/dsh-tool-bash'
import * as Inspect from '@deepseek-ai/dsh-tool-cordis'

// The ptc preset supplies the same definitions as standard for these tools.
// Inherit the providers so route changes (especially search) still take effect.
const inherited = [
  'read', 'read_image', 'write', 'edit', 'apply_patch', 'glob', 'grep',
  'skill', 'get_goal', 'create_goal', 'update_goal', 'ask_user_question',
  'todo_write', 'present', 'web_search', 'web_fetch'
]
const dependencies = 'load_workspace_dependencies'
export const basicNames = Object.freeze([...inherited, dependencies, 'bash', 'cordis_inspect'])

// Called once in Agent setup, after the preset and the local native root.
// A restriction only affects inherited tools. Keep the original Bash masked
// even if the local registration is torn down before the Agent is disposed.
export async function mountBasics(ac) {
  await ac.plugin({
    name: 'skydive-basic-tools',
    inject: ['tools'],
    apply(c) {
      // This desktop-only tool belongs to the Host's unscoped registry.
      const allow = c.tools.get(dependencies) ? [...inherited, dependencies] : inherited
      c.tools.restrict({allow})
    }
  }).await()
  await ac.plugin(Bash, {enableRunInBackground: false, promoteOnTimeout: false}).await()
  await ac.plugin(Inspect).await()
}
