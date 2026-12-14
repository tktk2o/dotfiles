export interface Status {
  model: string
  branch: string | null
  isDirty: boolean
  contextPercent: number | null
  limits: { label: string; percent: number }[]
  usd: number
}

declare module 'claude-code' {
  interface PluginState {
    dracula: {
      status: Status | null
    }
  }
}
