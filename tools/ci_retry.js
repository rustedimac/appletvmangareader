// Runs after every CI and daily full run (.github/workflows/ci-retry.yml):
//
//   await require('./tools/ci_retry.js')({ github, context, core });
//
// 1. Retry: when a run failed and every failed job was a Mac or
//    GitHub hiccup (tools/ci_infra.js), it re-runs the failed jobs
//    once, or up to 3 times when no runner picked them up. A real failure
//    anywhere in the run means no retry, and a run that a newer one of the
//    same branch has replaced is left alone.
// 2. Flaky tests issue: it keeps one open issue, "Flaky tests", listing
//    the tests that passed only on a retry (the "Flaky (passed only on its
//    retry)" warnings tools/ci_run_piece.sh and ci.yml's hosted iOS step
//    print) and the jobs it retried, with how each retry ended. Nothing is
//    skipped or muted: the list is for fixing the tests.
const { classify, mayRetry } = require('./ci_infra.js');

const TITLE = 'Flaky tests';
const DATA = /<!-- flaky-data: (\S*) -->/;
// Test names come from logs, and a fork PR writes its own: keep only
// plain Class/test names.
const SAFE = /^[A-Za-z0-9_]{1,80}\/[A-Za-z0-9_]{1,120}$/;
// Job names come from the workflow a PR ran, so they lose any markdown.
const plain = s => String(s || '').replace(/[^\w ,.:'-]/g, ' ').slice(0, 80);

module.exports = async ({ github, context, core }) => {
  const run = context.payload.workflow_run;
  const repo = context.repo;
  const jobs = await github.paginate(github.rest.actions.listJobsForWorkflowRun,
    { ...repo, run_id: run.id, filter: 'latest', per_page: 100 });
  const annotations = async job => {
    try {
      return (await github.paginate(github.rest.checks.listAnnotations,
        { ...repo, check_run_id: job.id, per_page: 100 })).map(a => a.message || '');
    } catch (e) {
      core.warning(`Couldn't read the annotations of ${job.name}: ${e.message}`);
      return [];
    }
  };
  const log = async job => {
    try {
      const res = await github.rest.actions.downloadJobLogsForWorkflowRun({ ...repo, job_id: job.id });
      return typeof res.data === 'string' ? res.data : Buffer.from(res.data).toString();
    } catch (e) {
      // A runner that vanished leaves no log; its annotations say why.
      core.info(`No log for ${job.name}: ${e.message}`);
      return '';
    }
  };

  const flaky = new Set();
  const retries = [];

  // Jobs of a retry attempt: say how the retry ended. A new attempt lists
  // every job again, the ones it didn't re-run too (they keep their old
  // start time), so only jobs that started in this attempt count. record()
  // keeps only jobs this script retried, not re-runs done by hand.
  if (run.run_attempt > 1) {
    const attemptStart = new Date(run.run_started_at);
    for (const j of jobs.filter(j => j.conclusion !== 'skipped' && j.started_at &&
        new Date(j.started_at) >= attemptStart)) {
      retries.push({ job: j.name, result: j.conclusion, url: j.html_url });
    }
  }

  // Retry a run that failed only because of hiccups (mayRetry). A job that
  // no runner picked up ends cancelled, not failed, so it counts too.
  const failed = [];
  const notes = new Map();
  for (const j of jobs) {
    if (j.conclusion === 'failure') failed.push(j);
    else if (j.conclusion === 'cancelled') {
      const a = await annotations(j);
      if (a.some(m => /was not acquired by Runner/.test(m))) { failed.push(j); notes.set(j.id, a); }
    }
  }
  if (run.conclusion === 'failure' && failed.length) {
    const verdicts = [];
    for (const j of failed) {
      const text = [...(notes.get(j.id) || await annotations(j)), await log(j)].join('\n');
      verdicts.push({ job: j, ...classify(text) });
    }
    for (const v of verdicts) core.info(`${v.job.name}: ${v.infra ? 'hiccup' : 'real'} (${v.reason})`);
    const { data: newer } = await github.rest.actions.listWorkflowRuns({
      ...repo, workflow_id: run.workflow_id, branch: run.head_branch, event: run.event, per_page: 10 });
    const replaced = newer.workflow_runs.some(r => r.id !== run.id &&
      new Date(r.created_at) > new Date(run.created_at) &&
      r.head_repository && run.head_repository && r.head_repository.full_name === run.head_repository.full_name);
    if (run.event === 'pull_request' && run.name === 'Daily full run') {
      core.info("A PR's sample of the daily run is not retried: it would take GitHub's runners from PR checks.");
    } else if (!mayRetry(run.run_attempt, verdicts)) {
      core.info(verdicts.every(v => v.infra) ? 'Its retries are used up.' : 'A job failed for a real reason, so nothing is retried.');
    } else if (replaced) {
      core.info('A newer run of this branch replaced this one, so it is not retried.');
    } else {
      if (failed.length === 1) {
        await github.rest.actions.reRunJobForWorkflowRun({ ...repo, job_id: failed[0].id });
      } else {
        await github.rest.actions.reRunWorkflowFailedJobs({ ...repo, run_id: run.id });
      }
      core.notice(`Retrying ${failed.map(j => j.name).join(', ')}: ${verdicts.map(v => v.reason).join('; ')}.`);
      for (const v of verdicts) retries.push({ job: v.job.name, result: 'retrying', reason: v.reason, url: v.job.html_url });
    }
  }

  // Tests that passed only on a retry inside a job.
  for (const j of jobs.filter(j => j.conclusion === 'success' || j.conclusion === 'failure')) {
    for (const m of await annotations(j)) {
      const f = m.match(/Flaky \(passed only on its retry\): (\S+)/);
      if (f && SAFE.test(f[1])) flaky.add(f[1]);
    }
  }

  if (!flaky.size && !retries.length) return;
  await record(github, repo, run, flaky, retries);
};

async function record(github, repo, run, flaky, retries) {
  const { data: open } = await github.rest.issues.listForRepo({
    ...repo, state: 'open', creator: 'github-actions[bot]', per_page: 50 });
  const issue = open.find(i => i.title === TITLE);
  let data = { tests: {}, retries: [] };
  if (issue) {
    const m = (issue.body || '').match(DATA);
    try { if (m) data = JSON.parse(decodeURIComponent(m[1])); } catch (e) { /* start over */ }
  }
  const when = new Date().toISOString().slice(0, 16).replace('T', ' ');
  const where = `${run.event === 'pull_request' ? 'PR' : run.head_branch} run ${run.id}`;
  for (const t of flaky) {
    const e = data.tests[t] || { n: 0 };
    data.tests[t] = { n: e.n + 1, last: when, url: run.html_url };
  }
  // A retry's result replaces the "retrying" line of the same job and run.
  for (const r of retries) {
    const i = data.retries.findIndex(x => x.run === run.id && x.job === plain(r.job));
    if (r.result !== 'retrying' && i < 0) continue; // not a retry this script started
    const line = { run: run.id, job: plain(r.job), when, where, url: r.url,
      reason: r.reason || (i >= 0 ? data.retries[i].reason : ''), result: r.result };
    if (i >= 0) data.retries[i] = line; else data.retries.push(line);
  }
  data.retries = data.retries.slice(-25);
  const tests = Object.entries(data.tests).sort((a, b) => b[1].n - a[1].n).slice(0, 60);
  data.tests = Object.fromEntries(tests);
  const word = { retrying: 'retrying now', success: 'passed on the retry', failure: 'failed again: look at it',
    cancelled: 'cancelled' };
  const body = [
    'Kept by `tools/ci_retry.js` after each CI and daily full run (docs/CI.md, "Automatic retry"). ' +
    'Tests here passed only on a retry, so they need fixing, not skipping. Close the issue to start the list over.',
    '',
    '### Tests that passed only on a retry',
    tests.length ? '| Test | Times | Last seen |\n|---|---|---|\n' +
      tests.map(([t, e]) => `| \`${t}\` | ${e.n} | [${e.last}](${e.url}) |`).join('\n') : 'None yet.',
    '',
    '### Jobs retried after a Mac or GitHub hiccup',
    data.retries.length ? [...data.retries].reverse().map(r =>
      `- ${r.when} [${r.job}](${r.url}) (${r.where}): ${r.reason}; ${word[r.result] || r.result}`).join('\n') : 'None yet.',
    '',
    `<!-- flaky-data: ${encodeURIComponent(JSON.stringify(data))} -->`,
  ].join('\n');
  if (issue) {
    await github.rest.issues.update({ ...repo, issue_number: issue.number, body });
  } else {
    await github.rest.issues.create({ ...repo, title: TITLE, body });
  }
}
