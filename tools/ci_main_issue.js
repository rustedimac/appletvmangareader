// Opens, updates or closes the "CI is red on main" issue (docs/CI.md).
// Called from actions/github-script in ci.yml (main-status, each merge's
// smoke run) and daily.yml (report, the daily full run):
//
//   await require('./tools/ci_main_issue.js')({ github, context, core }, {
//     groups: ['tvOS app build and UI tests', ...],  // job name prefixes it tracks
//     failed: true|false,      // a needed job failed or was skipped
//     ran: true|false,         // any tracked job ran at all
//     what: 'Daily full run',  // how the run is named in the issue
//     tests: true|false,       // list the failing tests and the merges since the last green run
//     workflow: 'daily.yml',   // with tests: the workflow whose last green run counts
//   });
//
// The issue body keeps the groups that are still red in a marker, so a
// green run of one group (an iOS-only merge) can't close an issue another
// group (tvOS) opened. An issue from before the marker counts every group
// as red until each has gone green once.
module.exports = async ({ github, context, core }, opts) => {
  const title = 'CI is red on main';
  const { groups, what } = opts;
  const jobs = await github.paginate(github.rest.actions.listJobsForWorkflowRun,
    { ...context.repo, run_id: context.runId, filter: 'latest', per_page: 100 });
  const of = g => jobs.filter(j => j.name.startsWith(g));
  // A job cancelled after it started ran into its time limit: a running
  // main job is never replaced, only a waiting one. Count a timeout as a
  // failure (audit 2026-12-06: a nightly timed out in both UI jobs and
  // reported nothing).
  const ranThenCancelled = j => j.conclusion === 'cancelled' && !!j.runner_name &&
    (j.steps || []).some(s => s.conclusion === 'success');
  const isRed = j => j.conclusion === 'failure' || ranThenCancelled(j);
  const red = groups.filter(g => of(g).some(isRed));
  const green = groups.filter(g => of(g).length && of(g).every(j => j.conclusion === 'success'));
  const superseded = groups.some(g => of(g).some(j => j.conclusion === 'cancelled' && !ranThenCancelled(j)));
  const failed = opts.failed || red.length > 0;
  if (!failed && superseded) {
    core.info('A newer main run replaced a waiting job here; it reports instead.');
    return;
  }
  if (!failed && !opts.ran) {
    core.info('No macOS job ran for this change; the next run reports.');
    return;
  }
  const url = `${context.serverUrl}/${context.repo.owner}/${context.repo.repo}/actions/runs/${context.runId}`;
  const sha = context.sha.slice(0, 7);

  // Failing tests, read from the red jobs' logs ("Test Case '-[C t]' failed"),
  // leaving out any that passed on a retry.
  const failingTests = async () => {
    const out = new Set();
    for (const j of jobs.filter(isRed)) {
      try {
        const res = await github.rest.actions.downloadJobLogsForWorkflowRun({ ...context.repo, job_id: j.id });
        const text = typeof res.data === 'string' ? res.data : Buffer.from(res.data).toString();
        const state = {};
        for (const m of text.matchAll(/Test Case '-\[(\S+) (\S+)\]' (passed|failed)/g)) {
          const t = `${m[1].split('.').pop()}/${m[2]}`;
          state[t] = (state[t] || '') + m[3];
        }
        for (const [t, s] of Object.entries(state)) if (!s.includes('passed')) out.add(t);
      } catch (e) {
        core.warning(`Couldn't read the log of ${j.name}: ${e.message}`);
      }
    }
    return [...out].sort();
  };
  // Merges since the workflow's last green run on main.
  const mergesSinceGreen = async () => {
    try {
      const { data } = await github.rest.actions.listWorkflowRuns({
        ...context.repo, workflow_id: opts.workflow, branch: 'main', status: 'success', per_page: 1 });
      const last = data.workflow_runs[0];
      if (!last) return 'No earlier green run to compare with.';
      const { data: cmp } = await github.rest.repos.compareCommitsWithBasehead({
        ...context.repo, basehead: `${last.head_sha}...${context.sha}` });
      const lines = cmp.commits.slice(-30).reverse().map(c => `- ${c.sha.slice(0, 7)} ${c.commit.message.split('\n')[0]}`);
      return `Merges since the last green run (${last.head_sha.slice(0, 7)}, ${last.html_url}):\n${lines.join('\n') || '- none'}` +
        (cmp.commits.length > 30 ? `\n- and ${cmp.commits.length - 30} older` : '');
    } catch (e) {
      return `Couldn't list the merges since the last green run (${e.message}).`;
    }
  };

  const { data: open } = await github.rest.issues.listForRepo({
    ...context.repo, state: 'open', creator: 'github-actions[bot]', per_page: 50 });
  const issue = open.find(i => i.title === title);
  const MARK = /<!-- red-jobs: (.*?) -->/;
  const readRed = body => { const m = (body || '').match(MARK); return m ? m[1].split('|').filter(Boolean) : [...groups]; };
  const withRed = (body, list) => {
    const tag = `<!-- red-jobs: ${list.join('|')} -->`;
    return MARK.test(body || '') ? body.replace(MARK, tag) : `${body || ''}\n\n${tag}`;
  };
  const stillRed = list => list.length ? `Still red: ${list.join(', ')}.` : '';
  // Groups this run doesn't track stay as they were.
  const merge = (list, add) => [...new Set([...list.filter(n => !green.includes(n)), ...add])];

  if (failed) {
    const named = red.length ? red : ['(a job this run needed; see the run)'];
    let body = `${what} failed on main at ${sha} (${context.eventName}): ${url}\n\nRed: ${named.join(', ')}.`;
    if (opts.tests) {
      const tests = await failingTests();
      if (tests.length) body += `\n\nFailing tests (${tests.length}):\n` + tests.slice(0, 60).map(t => `- \`${t}\``).join('\n') +
        (tests.length > 60 ? `\n- and ${tests.length - 60} more` : '');
      body += `\n\n${await mergesSinceGreen()}`;
    } else {
      body += '\n\nPRs run only the smoke UI tests; the daily full run checks the rest.';
    }
    if (issue) {
      const list = merge(readRed(issue.body), red);
      await github.rest.issues.update({ ...context.repo, issue_number: issue.number, body: withRed(issue.body, list) });
      await github.rest.issues.createComment({ ...context.repo, issue_number: issue.number, body: `${body}\n\n${stillRed(list)}` });
    } else {
      await github.rest.issues.create({ ...context.repo, title, body: withRed(body, red) });
    }
  } else if (issue) {
    const list = readRed(issue.body).filter(n => !green.includes(n));
    await github.rest.issues.update({ ...context.repo, issue_number: issue.number, body: withRed(issue.body, list) });
    if (list.length) {
      await github.rest.issues.createComment({ ...context.repo, issue_number: issue.number,
        body: `${what} green at ${sha} for ${green.join(', ')}: ${url}\n\n${stillRed(list)} The issue stays open until those pass too.` });
    } else {
      await github.rest.issues.createComment({ ...context.repo, issue_number: issue.number, body: `Green again at ${sha}: ${url}` });
      await github.rest.issues.update({ ...context.repo, issue_number: issue.number, state: 'closed' });
    }
  }
};
