import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, ThemeSetArgs } from 'claude-code'

import type { Status } from '../types'
import { makeColors } from './make-colors.js'

// Dracula spec palette (draculatheme.com), shared with ghostty/config and tmux/.tmux.conf.
const C = {
  bg: '#282a36',
  comment: '#6272a4',
  fg: '#f8f8f2',
  green: '#50fa7b',
  orange: '#ffb86c',
  pink: '#ff79c6',
  purple: '#bd93f9',
  red: '#ff5555',
  yellow: '#f1fa8c',
} as const

const { theme, problems } = makeColors({
  label: 'Dracula',
  only: 'dark',
  roles: { accent: C.purple, danger: C.red, success: C.green, warning: C.orange, pro: C.pink },
  dark: {
    gray: {
      anchors: {
        'surface-0': '#21222c',
        'surface-1': C.bg,
        'surface-2': '#2d2f3d',
        'surface-3': '#343746',
        'text-primary': C.fg,
        'text-secondary': '#d6d6e0',
        'text-muted': '#9aa5ce',
      },
    },
    git: { added: C.green, removed: C.red, modified: C.orange, merged: C.purple, conflicting: C.pink },
  },
  codeTheme: { dark: 'dracula' },
})

// No `style`: a monospace body was tried and read worse than the app's own sans.
const LOOK: ThemeSetArgs = { colors: theme }

const applyLook = async ($: EngineInterface) => {
  const unpainted = problems.find(line => line.startsWith("Desktop won't paint"))
  if (unpainted !== undefined) {
    $.ui.toast(unpainted)
  }
  const set = await $.theme.set(LOOK)
  if (!set.isDrawn) {
    $.ui.status(set.reason)
  }
}

const LIMIT_LABELS: Record<string, string> = { five_hour: '5h', seven_day: '7d' }

const parseGit = (porcelain: string) => {
  const lines = porcelain.split('\n')
  const head = lines.find(l => l.startsWith('# branch.head '))?.slice('# branch.head '.length) ?? null
  return { branch: head === '(detached)' ? 'detached' : head, isDirty: lines.some(l => l !== '' && !l.startsWith('#')) }
}

const readStatus = async ($: EngineInterface): Promise<Status> => {
  const [model, usage, repo] = await Promise.all([$.session.model(), $.session.usage(), $.session.repo()])
  const git = repo === null ? null : await $.process.run(['git', '-C', repo.root, 'status', '--porcelain=v2', '--branch'])
  const { branch, isDirty } = git !== null && git.exitCode === 0 ? parseGit(git.stdout) : { branch: null, isDirty: false }
  return {
    model: model.replace(/^claude-/, '').replace(/\[.*\]$/, ''),
    branch,
    isDirty,
    contextPercent: usage.context.percent ?? null,
    limits: usage.rateLimits.map(l => ({ label: LIMIT_LABELS[l.kind] ?? l.kind, percent: Math.round(l.percentUsed) })),
    usd: usage.cost.usd,
  }
}

const status = atom({ plugin: 'dracula', key: 'status' } as const, null)

const refresh = async ($: EngineInterface) => {
  const fresh = await readStatus($)
  await update($, status, () => fresh)
}

const levelColor = (percent: number) => (percent >= 80 ? C.red : percent >= 50 ? C.yellow : C.green)

const gauge = (percent: number, width = 8) => {
  const filled = Math.round((Math.min(percent, 100) / 100) * width)
  return '▰'.repeat(filled) + '▱'.repeat(width - filled)
}

async function draw($: EngineInterface, e: Parameters<EngineInterface['ui']['resolve']>[0], isWorking: boolean) {
  const s = await read($, status)
  if (s === null) {
    return null
  }
  const { Box, Text } = $.ui.resolve(e)
  return (
    <Box flexDirection="row" gap={1}>
      <Text color={C.bg} backgroundColor={isWorking ? C.green : C.purple} bold>{` ${s.model} `}</Text>
      {s.branch !== null && <Text color={C.pink}>{` ${s.branch}${s.isDirty ? '*' : ''}`}</Text>}
      {s.contextPercent !== null && (
        <Text color={levelColor(s.contextPercent)}>{`${gauge(s.contextPercent)} ${Math.round(s.contextPercent)}%`}</Text>
      )}
      {s.limits.map(l => (
        <Text key={l.label} color={levelColor(l.percent)}>{`${l.label} ${l.percent}%`}</Text>
      ))}
      <Text color={C.comment}>{`$${s.usd.toFixed(2)}`}</Text>
    </Box>
  )
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await applyLook($)
    await refresh($)
    $.clock.every(30_000, () => refresh($))
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    await refresh($)
    return result
  })

  on('ui.render', { component: 'StatusLine' }, async ($, e, next) => (await draw($, e, false)) ?? next(e))

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.surface === 'terminal' || e.props.hasSurvey) {
      return next(e)
    }
    return (await draw($, e, e.props.isWorking)) ?? next(e)
  })
}
