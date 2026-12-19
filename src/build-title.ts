import type { AnalysisReport } from '../shared/analysis'

export function buildTitle(report: AnalysisReport) {
  const { planner, skill, character } = report
  return planner?.title || `${skill} ${character.ascendancy || character.className} · Level ${character.level}`
}
