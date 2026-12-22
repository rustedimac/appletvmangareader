// Tells a CI job that failed because of the Mac or GitHub (a "hiccup")
// from one that failed because of the code. tools/ci_retry.js retries a
// hiccup once; a real failure is never retried.
//
//   const { classify } = require('./tools/ci_infra.js');
//   classify(logText) -> { infra: true|false, reason: '...' }
//
//   node tools/ci_infra.js --self-test   (CI's UI lint job runs it)
//
// A job is a hiccup when nothing in it points at the code:
// - a failing test counts only if every error it printed is one of
//   TEST_HICCUPS (the app never got a process, couldn't be stopped, ...);
// - any other failing test, or a failure with neither tests nor a known
//   hiccup line (a build error, a lint error), is real;
// - with no real failing test, a JOB_HICCUPS line (hang guard, runner
//   lost, artifact upload reset, test runner crash before any test) is a
//   hiccup.
// The patterns come from the failed CI jobs of 2026-12-06 to 12-09.

const TEST_HICCUPS = [
  /does not have a process ID/,
  /Failed to terminate com\.\S+: ?Failed to terminate/,
  /Failed to get background assertion for target app with pid 0/,
  /Failed to launch app with identifier/,
  /Lost connection to the test manager service/,
  /Timed out while (?:enabling automation mode|loading accessibility)/,
];

const NO_RUNNER = 'no runner picked the job up';
const JOB_HICCUPS = [
  [/hung: no output for \d+ min/, 'the test run hung and the hang guard stopped it'],
  [/test runner crashed while preparing to run tests/, 'the test runner crashed before any test ran'],
  [/Test runner exited before starting test execution/, 'the test runner quit before any test ran'],
  [/Early unexpected exit, operation never finished bootstrapping/, 'the test runner quit before any test ran'],
  [/Failed to establish communication with the test runner/, 'the test runner lost its connection before any test ran'],
  [/Failed to (?:Create|Finalize)Artifact: .*(?:ECONNRESET|ETIMEDOUT|socket hang up)/, 'uploading the results to GitHub failed'],
  [/lost communication with the server/, 'the runner lost its connection to GitHub'],
  [/The runner has received a shutdown signal/, 'the runner was shut down'],
  [/Unable to boot (?:the )?(?:Simulator|device)/i, "the simulator wouldn't start"],
  [/was not acquired by Runner of type \S+ even after multiple attempts/, NO_RUNNER],
];

// Strips the timestamp GitHub puts on every log line.
const lines = text => text.split('\n').map(l => l.replace(/^\d{4}-\d\d-\d\dT[\d:.]+Z /, ''));

// Failing tests (that never passed on a retry) and the errors each printed.
function failingTests(text) {
  const state = {};
  const errors = {};
  for (const l of lines(text)) {
    let m = l.match(/Test Case '-\[(\S+) (\S+)\]' (passed|failed)/);
    if (m) {
      const t = `${m[1].split('.').pop()}/${m[2]}`;
      state[t] = (state[t] || '') + m[3];
      continue;
    }
    m = l.match(/error: -\[(\S+) (\S+)\] : (.*)$/);
    if (m) {
      const t = `${m[1].split('.').pop()}/${m[2]}`;
      (errors[t] = errors[t] || []).push(m[3]);
    }
  }
  const out = {};
  for (const [t, s] of Object.entries(state)) if (!s.includes('passed')) out[t] = errors[t] || [];
  return out;
}

function classify(text) {
  const tests = failingTests(text || '');
  const names = Object.keys(tests);
  const real = names.filter(t => !tests[t].length || !tests[t].every(e => TEST_HICCUPS.some(p => p.test(e))));
  if (real.length) return { infra: false, reason: `${real.length} test(s) failed: ${real.slice(0, 3).join(', ')}` };
  for (const [p, why] of JOB_HICCUPS) if (p.test(text || '')) return { infra: true, reason: why };
  if (names.length) return { infra: true, reason: `the app couldn't be started or stopped in ${names.length} test(s)` };
  return { infra: false, reason: 'no hiccup found in the log' };
}

// Whether CI retry may re-run the failed jobs. `verdicts`: classify() of each.
// Every one must be a hiccup. A first attempt always gets one retry; when the
// only trouble is that no runner picked the jobs up (nothing ran), up to
// MAX_NO_RUNNER_RETRIES: on 2026-12-22 GitHub dropped 6 of 9 retried jobs too.
const MAX_NO_RUNNER_RETRIES = 3;
function mayRetry(attempt, verdicts) {
  if (!verdicts.length || !verdicts.every(v => v.infra)) return false;
  return attempt === 1 || (attempt <= MAX_NO_RUNNER_RETRIES && verdicts.every(v => v.reason === NO_RUNNER));
}

module.exports = { classify, failingTests, mayRetry };

if (require.main === module && process.argv.includes('--self-test')) {
  const assert = require('assert');
  const ts = '2026-12-09T05:01:02.1234567Z ';
  const tc = (c, t, r) => `${ts}Test Case '-[MangaReaderUITests.${c} ${t}]' ${r} (3.1 seconds).`;
  const er = (c, t, msg) => `${ts}/Users/x/App/UITests/${c}.swift:12: error: -[MangaReaderUITests.${c} ${t}] : ${msg}`;
  const cases = [
    ['launch hiccups only', [
      tc('BookReaderUITests', 'testA', 'failed'), er('BookReaderUITests', 'testA', "Application 'com.rustedimac.MangaReader' does not have a process ID"),
      tc('BrowseUITests', 'testB', 'failed'), er('BrowseUITests', 'testB', 'Failed to terminate com.rustedimac.MangaReader:12235: Failed to terminate com.rustedimac.MangaReader:0'),
      tc('BrowseUITests', 'testC', 'failed'), er('BrowseUITests', 'testC', 'Failed to get background assertion for target app with pid 0: No failure details provided'),
      `${ts}##[error]Process completed with exit code 65.`], true],
    ['one real assertion among hiccups', [
      tc('BookReaderUITests', 'testA', 'failed'), er('BookReaderUITests', 'testA', "Application 'com.rustedimac.MangaReader' does not have a process ID"),
      tc('ReaderKeyboardUITests', 'testK', 'failed'), er('ReaderKeyboardUITests', 'testK', 'XCTAssertEqual failed: ("2") is not equal to ("1") - Expected 1 / 6'),
      `${ts}##[error]Process completed with exit code 65.`], false],
    ['speed budget is real', [
      tc('BookOpenSpeedUITests', 'testLong', 'failed'), er('BookOpenSpeedUITests', 'testLong', 'XCTAssertLessThan failed: ("5290.4") is not less than ("1500.0")'),
      `${ts}##[error]Process completed with exit code 65.`], false],
    ['element missing is real', [
      tc('HomeUITests', 'testShelf', 'failed'), er('HomeUITests', 'testShelf', `Failed to get matching snapshot: No matches found for Elements matching predicate '"shelf"'`)], false],
    ['hiccup that passed on its retry is not a failure', [
      tc('BrowseUITests', 'testB', 'failed'), er('BrowseUITests', 'testB', 'XCTAssertTrue failed'), tc('BrowseUITests', 'testB', 'passed'),
      `${ts}##[error]hung: no output for 15 min, so the test run was stopped. Last line: x`], true],
    ['hang guard', [`${ts}##[error]hung: no output for 15 min, so the test run was stopped. Last line: x`, `${ts}##[error]Process completed with exit code 124.`], true],
    ['hang after a real failure is real', [
      tc('HomeUITests', 'testShelf', 'failed'), er('HomeUITests', 'testShelf', 'XCTAssertTrue failed'),
      `${ts}##[error]hung: no output for 15 min, so the test run was stopped. Last line: x`], false],
    ['test runner crash before tests', [
      `${ts}\tMangaReaderiOSUITests-Runner (8223) encountered an error (The test runner crashed while preparing to run tests: MangaReaderiOSUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:])`,
      `${ts}##[error]Process completed with exit code 65.`], true],
    ['test runner disconnected before tests', [
      `${ts}\tMangaReaderiOSUITests-Runner encountered an error (Failed to establish communication with the test runner. (Underlying Error: Channel disconnected))`,
      `${ts}** TEST EXECUTE FAILED **`, `${ts}##[error]Process completed with exit code 65.`], true],
    ['no runner picked the job up', ['The job was not acquired by Runner of type hosted even after multiple attempts'], true],
    ['artifact upload reset', [`${ts}##[error]Failed to CreateArtifact: Unable to make request: ECONNRESET`], true],
    ['artifact upload timed out while finishing', [
      tc('BrowseUITests', 'testB', 'passed'),
      `${ts}##[error]Failed to FinalizeArtifact: Unable to make request: ETIMEDOUT`], true],
    ['artifact upload timeout after a real failure is real', [
      tc('HomeUITests', 'testShelf', 'failed'), er('HomeUITests', 'testShelf', 'XCTAssertTrue failed'),
      `${ts}##[error]Failed to FinalizeArtifact: Unable to make request: ETIMEDOUT`], false],
    ['build error is real', [`${ts}/Users/x/App/Sources/Home.swift:40:9: error: cannot find 'shelf' in scope`, `${ts}** BUILD FAILED **`, `${ts}##[error]Process completed with exit code 65.`], false],
    ['lint error is real', [`${ts}App/Sources/Home.swift:12: pinned header missing`, `${ts}##[error]Process completed with exit code 1.`], false],
    ['failing test with no message is real', [tc('HomeUITests', 'testShelf', 'failed')], false],
    ['empty log is real', [], false],
  ];
  for (const [name, log, want] of cases) {
    const got = classify(log.join('\n'));
    assert.strictEqual(got.infra, want, `${name}: got ${JSON.stringify(got)}`);
  }
  const drop = classify('The job was not acquired by Runner of type hosted even after multiple attempts');
  const hang = classify('hung: no output for 15 min');
  const real = classify('** BUILD FAILED **');
  const retries = [
    [1, [], false], [1, [hang], true], [1, [drop, hang], true], [1, [drop, real], false],
    [2, [drop, drop], true], [2, [hang], false], [2, [drop, hang], false], [2, [drop, real], false],
    [3, [drop], true], [4, [drop], false],
  ];
  for (const [attempt, verdicts, want] of retries) {
    assert.strictEqual(mayRetry(attempt, verdicts), want, `retry after attempt ${attempt}: ${JSON.stringify(verdicts)}`);
  }
  console.log(`ci_infra self-test: ${cases.length + retries.length} cases pass`);
}
