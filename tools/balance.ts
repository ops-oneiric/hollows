// Headless balance simulation.
//
//   node tools/balance.ts              200 seeds per policy
//   node tools/balance.ts --seeds 1000 the full run from the design document
//   node tools/balance.ts --policy comb --seeds 50 --verbose
//
// Reports survival rate, ore banked and run length for each tunnel policy.
// A policy that wins everywhere is a dominant strategy; retune until none is.

import { POLICIES, runBot } from '../src/sim/bots.ts';
import type { BotResult, Policy } from '../src/sim/bots.ts';

const args = process.argv.slice(2);
const flag = (name: string, fallback: string): string => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
};
const seeds = Number(flag('seeds', '200'));
const first = Number(flag('from', '1'));
const only = flag('policy', 'all');
const verbose = args.includes('--verbose');
const policies = POLICIES.filter((p) => only === 'all' || p === only);

const pad = (v: string | number, n: number): string => String(v).padStart(n);
const mean = (xs: number[]): number => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : 0);
const pct = (xs: number[], p: number): number => {
  const s = xs.slice().sort((a, b) => a - b);
  return s.length ? s[Math.min(s.length - 1, Math.floor(s.length * p))] : 0;
};

console.log(`Hollows balance run: ${seeds} seeds x ${policies.length} policies (iron asteroid, prospector rig)\n`);
console.log(`${'policy'.padEnd(8)}${pad('lifted', 8)}${pad('ejected', 9)}${pad('timeout', 9)}${pad('ore avg', 9)}${pad('ore p10', 9)}${pad('ore p90', 9)}${pad('secs', 7)}${pad('waves', 7)}${pad('hull', 6)}${pad('dug', 6)}`);

const started = Date.now();
const summary: { policy: Policy; lifted: number; ore: number }[] = [];
for (const policy of policies) {
  const rows: BotResult[] = [];
  for (let s = 0; s < seeds; s++) {
    const r = runBot(first + s, policy);
    rows.push(r);
    if (verbose) console.log(`  ${policy} seed ${r.seed}: ${r.result} banked ${r.banked} in ${r.seconds}s, waves ${r.waves}, hull ${r.hull}`);
  }
  const count = (res: string): number => rows.filter((r) => r.result === res).length;
  const ore = rows.map((r) => r.banked);
  const lifted = (count('lifted') * 100) / rows.length;
  summary.push({ policy, lifted, ore: mean(ore) });
  console.log(
    `${policy.padEnd(8)}${pad(`${lifted.toFixed(0)}%`, 8)}${pad(`${((count('ejected') * 100) / rows.length).toFixed(0)}%`, 9)}${pad(`${((count('stranded') * 100) / rows.length).toFixed(0)}%`, 9)}` +
    `${pad(mean(ore).toFixed(1), 9)}${pad(pct(ore, 0.1), 9)}${pad(pct(ore, 0.9), 9)}${pad(mean(rows.map((r) => r.seconds)).toFixed(0), 7)}` +
    `${pad(mean(rows.map((r) => r.waves)).toFixed(1), 7)}${pad(mean(rows.map((r) => r.hull)).toFixed(0), 6)}${pad(mean(rows.map((r) => r.dug)).toFixed(0), 6)}`,
  );
}

if (summary.length > 1) {
  const bestOre = summary.reduce((a, b) => (b.ore > a.ore ? b : a));
  const bestLife = summary.reduce((a, b) => (b.lifted > a.lifted ? b : a));
  console.log('');
  if (bestOre.policy === bestLife.policy) {
    const next = summary.filter((s) => s.policy !== bestOre.policy).reduce((a, b) => (b.ore > a.ore ? b : a));
    const lead = next.ore > 0 ? ((bestOre.ore / next.ore - 1) * 100).toFixed(0) : 'n/a';
    console.log(`"${bestOre.policy}" leads on both survival and ore (ore +${lead}% over "${next.policy}"). A large lead here means a dominant layout.`);
  } else {
    console.log(`No single policy leads both columns: "${bestLife.policy}" survives most, "${bestOre.policy}" banks most.`);
  }
}
console.log(`\n${((Date.now() - started) / 1000).toFixed(1)}s`);
