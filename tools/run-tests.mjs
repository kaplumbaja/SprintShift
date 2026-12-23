// SprintShift test suite: runs the app's own JavaScript (extracted from sprintshift.html)
// in a sandbox with a minimal DOM stub, then checks the parser, Zwift Click gestures and
// the binary .FIT export (decoded with Garmin's official FIT SDK).
//
//   cd tools && npm install && npm test
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import vm from 'node:vm';
import { Decoder, Stream } from '@garmin/fitsdk';

const here = path.dirname(fileURLToPath(import.meta.url));
const html = readFileSync(path.join(here, '..', 'sprintshift.html'), 'utf8');
const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map((m) => m[1]);
let appJs = scripts[scripts.length - 1];
const HOOK = '  if (document.readyState';
if (!appJs.includes(HOOK)) throw new Error('Could not find the init hook in sprintshift.html');
appJs = appJs.replace(HOOK, `  globalThis.__app = { state, rideLapsSoFar, surveyBack, resetWorkoutTimer, discardRide, guardLowMacroGears, applyCadence, toggleWorkoutTimer, restoreSession, applyJump, stravaNewPart, lapFromRecords, jumpToBlock, shiftGear, currentTargetRpe, rpeDescription, getRideClockSec, getRideTotalSec, pausedSecondTick, updateCurveCache, getGraphScale, sameLoadGear, rampWattsAt, getActiveErgBlock, rpeNumberColor, toggleSprintMode, resumeErg, toggleErg, workoutSecondTick, getPlanRemainingSec, handleClickButtons, buildBlocksFromText, recordTelemetryTick, virtualSteadySpeedMps, nextVirtualSpeedMps, finalizeCurrentLap, buildFitBinary, upsertWorkout, workoutFileName, workoutNameFromFile, buildWorkoutBackup, parseWorkoutBackup, mergeWorkoutBackup, stravaActivityTitle, rampZoneSlices, guessWorkoutType, surveyFacts, defaultSurveyAnswers, buildSurveyText, sprintFaded, riseLines, lapBlockInfo, effortLength, logRpeRise, stravaDescription, stravaAuthorizeUrl, parseStravaCallback, stravaScopeOk, stravaDuplicateId, validStravaAppDetails, stravaRideUploaded, closeConfirm, startBackgroundInterval, setLinkUi, links, isAboveZone2, isHardNextSoon };\n${HOOK}`);

// --- Sandbox with a tiny DOM stub (every getElementById returns null; the app is null-safe) ---
let nowMs = 1000;
const testEls = {}; // elements a test puts in the page (none by default)
let confirmAnswer = true; // what the stubbed popup answers (OK / Cancel)
const sandbox = {
  console,
  document: { readyState: 'loading', addEventListener() {}, getElementById: (id) => testEls[id] || null, visibilityState: 'visible', body: { classList: { contains: () => false } } },
  navigator: {},
  performance: { now: () => nowMs },
  localStorage: { store: {}, getItem(k) { return k in this.store ? this.store[k] : null; }, setItem(k, v) { this.store[k] = String(v); }, removeItem(k) { delete this.store[k]; } },
  confirm: () => confirmAnswer,
  setTimeout, clearTimeout, setInterval, clearInterval, URLSearchParams, TextEncoder, DataView, ArrayBuffer, Uint8Array, Math, Date, JSON
};
sandbox.window = sandbox;
sandbox.globalThis = sandbox;
vm.createContext(sandbox);
vm.runInContext(appJs, sandbox);
const app = sandbox.__app;
const { state } = app;

// --- Tiny test helpers ---
let failures = 0;
let passes = 0;
function check(name, actual, expected) {
  const ok = JSON.stringify(actual) === JSON.stringify(expected);
  if (ok) passes++; else failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `\n      got:  ${JSON.stringify(actual)}\n      want: ${JSON.stringify(expected)}`}`);
}
const total = (blocks) => blocks.reduce((sum, b) => sum + b.duration, 0);
const durations = (blocks) => blocks.map((b) => b.duration);

// =========================== Zwift Click gestures ===========================
function press(plus, minus, dt = 40) { nowMs += dt; app.handleClickButtons(plus, minus); }
function resetGears(g) { Object.assign(state, { gear: g, savedRecoveryGear: g, inSprintMode: false, plusDown: false, minusDown: false, comboTriggered: false, preShiftSnapshot: null, lastPlusTime: 0, lastMinusTime: 0 }); }

resetGears(8);
for (let k = 0; k < 3; k++) {
  press(true, false, 2000); press(true, true, 30); press(false, false, 100);  // + arrives first, then combo
  press(false, true, 2000); press(true, true, 30); press(false, false, 100);  // - arrives first, then combo
}
check('Click: 3 sprint/recovery combos keep recovery gear at 8', [state.gear, state.inSprintMode], [8, false]);

resetGears(8);
press(true, false, 2000); press(false, false, 60); press(true, true, 100); press(false, false, 100);
check('Click: deliberate +1 just before a combo is kept', state.savedRecoveryGear, 9);

resetGears(10);
press(true, false, 2000); press(false, false, 50);
check('Click: single + shifts 1', state.gear, 11);
press(true, false, 2000); press(false, false, 50); press(true, false, 100); press(false, false, 50);
check('Click: double + jumps 5 in total', state.gear, 16);
press(false, true, 2000); press(false, false, 50); press(false, true, 100); press(false, false, 50);
check('Click: double - jumps back 5', state.gear, 11);

// =========================== Coach workout parser ===========================
const FTP = 300;
const defaultWorkout = `WARM-UP (20 min)
5 min light spinning
8 min progressive to Zone 5: gradually increase the effort without sprinting
2 min easy, to recover from the above
2 min including 3 x 6-second sprints (one every 30 seconds)
3 min easy, to recover before starting the main set
MAIN SET
3 x 4 minutes at 90% of maximal aerobic power
Between reps: 6 minutes active rest at RPE 3-4
COOL-DOWN
Easy Zone 2 riding for the rest of the hour.`;
const d = app.buildBlocksFromText(defaultWorkout, FTP);
check('Default workout fills exactly one hour', total(d), 3600);
check('Default workout: warm-up sprints 6/30/6/30/6/42', durations(d.slice(3, 9)), [6, 30, 6, 30, 6, 42]);
check('Default workout: sprints flagged + sprint reference watts', d.filter((b) => b.isSprint).map((b) => b.targetWatts), [840, 840, 840]);
check('Default workout: ramp block detected', [d[1].isRamp, d[1].duration], [true, 480]);
check('Default workout: main set reps interleaved with 6 min rest', d.filter((b) => b.section === 'MAIN SET').map((b) => [b.zone, b.duration]),
  [['hard', 240], ['easy', 360], ['hard', 240], ['easy', 360], ['hard', 240]]);
check('Default workout: 90% MAP (default MAP = 130% of FTP) = 351W', d.find((b) => b.isMainRep).targetWatts, 351);

const sit = app.buildBlocksFromText(`WARM-UP
10 min easy
MAIN SET
6 x 30 sec all-out
Between reps: 4 min easy
COOL-DOWN
10 min easy`, FTP);
check('SIT: 6 x 30s all-out are sprints with 4 min rest between', sit.filter((b) => b.section === 'MAIN SET').map((b) => b.isSprint ? 's' : 'r').join(''), 'srsrsrsrsrs');
check('SIT: total duration', total(sit), 600 + 6 * 30 + 5 * 240 + 600);

const erg = app.buildBlocksFromText('MAIN SET\n4 x 8 min at 105% FTP erg\nBetween sets: 4 minutes easy', FTP);
check('ERG: "erg" steps use ERG with FTP-based watts', erg.filter((b) => b.isErg).map((b) => b.targetWatts), [315, 315, 315, 315]);
check('ERG: rest between sets interleaved (not ERG)', erg.map((b) => b.isErg), [true, false, true, false, true, false, true]);

const units = app.buildBlocksFromText('10 mins easy\n30 secs hard\n2 x 30s all-out\n1 minute easy', FTP);
check('Units: mins / secs / 30s / minute', durations(units), [600, 30, 30, 30, 60]);

const misc = app.buildBlocksFromText('MAIN SET\nMaintain 90 rpm for 5 min\n5 min easy without sprinting\n30 sec sprint', FTP);
check('"Maintain..." is not treated as a MAIN SET header', misc.length, 2);
check('"without sprinting" is easy, "30 sec sprint" is a sprint', misc.map((b) => [b.zone, !!b.isSprint]), [['easy', false], ['sprint', true]]);

const gaps = app.buildBlocksFromText('3 min with 4 x 10 sec sprints, 20s easy between', FTP);
check('Nested sprints: "20s easy between" sets the gap, block length kept', [durations(gaps), total(gaps)], [[10, 20, 10, 20, 10, 20, 10, 80], 180]);
const even = app.buildBlocksFromText('2 min including 3 x 6 sec sprints', FTP);
check('Nested sprints without a gap phrase are spread evenly', [total(even), even[1].duration], [120, 34]);

const custom = app.buildBlocksFromText('3 x 4 min at 90% MAP\n10 sec sprint', FTP, { mapWatts: 400, sprintWatts: 950 });
check('MAP / sprint reference overrides', custom.map((b) => b.targetWatts), [360, 360, 360, 950]);

// --- Input variety: notation, layout and same-line rests ---
const parse = (text) => app.buildBlocksFromText(text, FTP, { mapWatts: 345, sprintWatts: 840 });
const shape = (blocks) => blocks.map((b) => `${b.duration}${b.isSprint ? 's' : b.zone[0]}`).join(' ');

check('Bullets and list numbering are ignored', durations(parse('- 10 min easy\n• 5 min easy\n1. 3 min easy\n2) 2 min easy')), [600, 300, 180, 120]);
check('Notation: 4\', 0:30, 10:00, 1h 30min, 1.5 min, 2½ min, ranges, number words, hours',
  durations(parse('4\' easy\n0:30 hard\n10:00 easy\n1h 30min zone 2\n1.5 min hard\n2½ min easy\n5-10 min easy\nTen minutes easy\n2 hours zone 2\n10\'30" hard')),
  [240, 30, 600, 5400, 90, 150, 600, 600, 7200, 630]);
check('Same-line rest: "8 x 1 min hard, 1 min easy"', shape(parse('8 x 1 min hard, 1 min easy')), '60t 60e 60t 60e 60t 60e 60t 60e 60t 60e 60t 60e 60t 60e 60t');
check('Same-line rest: "6 x 6s sprints with 2 min rest"', shape(parse('6 x 6s sprints with 2 min rest')), '6s 120e 6s 120e 6s 120e 6s 120e 6s 120e 6s');
check('Same-line rest: "w/", "/", "-" and on/off', [
  shape(parse('3x4min @ 90% MAP w/ 3min recovery')),
  shape(parse('4 x 0:30 all out / 4:30 easy')),
  shape(parse('2x4min hard - 3 min easy')),
  shape(parse('3x(30s on / 30s off)'))
], ['240h 180e 240h 180e 240h', '30s 270e 30s 270e 30s 270e 30s', '240t 180e 240t', '30h 30e 30h 30e 30h']);
check('40/20 notation and suffix reps ("4 min @ 110% x3")', [shape(parse('3 x 40/20')), shape(parse('4 min @ 110% x3'))], ['40h 20e 40h 20e 40h', '240h 240h 240h']);
check('Over-unders keep both parts as work', shape(parse('2 x (2 min @ 110%, 1 min @ 120%)')), '120h 60h 120h 60h');
check('Sets with rest between reps and between sets', shape(parse('2 x (3 x 1 min hard, 1 min easy), 5 min rest between sets')),
  '60t 60e 60t 60e 60t 300e 60t 60e 60t 60e 60t');
check('"3 sets of 8 x 40/20" = 24 reps', parse('3 sets of 8 x 40/20').filter((b) => b.setId).length, 24);

check('Headers with the block on the same line', parse('Warm up: 15 min easy\nMain: 3 x 10 min sweet spot, 5 min rest between\nCool down: 10 min easy').map((b) => [b.section, b.duration]),
  [['WARM-UP', 900], ['MAIN SET', 600], ['MAIN SET', 300], ['MAIN SET', 600], ['MAIN SET', 300], ['MAIN SET', 600], ['COOL-DOWN', 600]]);
check('"Warmup 15 min" / "Cooldown 10 min" become blocks', durations(parse('Warmup 15 min\nCooldown 10 min')), [900, 600]);
check('"WARM-UP 20 min" followed by its lines is only a summary', durations(parse('WARM-UP 20 min\n10 min easy\n10 min tempo')), [600, 600]);

check('Rest line without a MAIN SET header still applies', shape(parse('3 x 4 min hard\nBetween reps: 6 min easy')), '240t 360e 240t 360e 240t');
check('Rest line variants', [
  shape(parse('3 x 4 min hard\nRest 6 min between reps')),
  shape(parse('3 x 4 min hard\n6 min easy between each rep')),
  shape(parse('Between reps: 2 min easy\n3 x 4 min hard'))
], ['240t 360e 240t 360e 240t', '240t 360e 240t 360e 240t', '240t 120e 240t 120e 240t']);
check('Each set keeps its own rest line', shape(parse('MAIN SET\n2 x 4 min hard\nBetween reps: 3 min easy\n3 x 1 min @ 120%\nBetween reps: 1 min easy')),
  '240t 180e 240t 60h 60e 60h 60e 60h');

check('Targets: hard, Z2/Z3, sweet spot, RPE 6/10, watts, watt range', parse('1 min hard\n1 min Z2\n1 min Z3\n1 min sweet spot\n1 min at 6/10\n1 min @ 200W\n1 min Z2 (200-220W)').map((b) => [b.zone, b.targetWatts, b.targetRpe]),
  [['tempo', 264, '5'], ['easy', 195, '3-3.5'], ['tempo', 240, '4'], ['tempo', 264, '5'], ['hard', 300, '6'], ['easy', 200, ''], ['easy', 210, '3-3.5']]);
check('ERG reps use the written watts', parse('3x 10min @ 250 watts erg').map((b) => [b.isErg, b.targetWatts]), [[true, 250], [true, 250], [true, 250]]);
check('Ramp with a watt range starts and ends at those watts', ((b) => [b.isRamp, b.rampStartWatts, b.targetWatts])(parse('10 min ramp from 150 to 300W')[0]), [true, 150, 300]);

const skipped = [];
const withNotes = app.buildBlocksFromText('Total: 60 min\nFocus on cadence in the last 2 min\n10 min easy\nMaintain 90 rpm', FTP, { skipped });
check('Lines it cannot use are reported, not guessed', [durations(withNotes), skipped], [[600], ['Focus on cadence in the last 2 min', 'Maintain 90 rpm']]);

// Low-intensity ride written as a heading with coaching notes and an overall length
const litText = `1h total
LIT WARM-UP (10 min)
*Start very easy, RPE 1-2, spinning freely at whatever cadence feels natural. Over 10 minutes, ease up towards RPE 3.
*By the end of the warm-up your breathing should be settled and relaxed. That is your working effort for the rest of the ride.`;
const litSkipped = [];
const lit = app.buildBlocksFromText(litText, FTP, { skipped: litSkipped });
check('LIT ride: 10 min warm-up (RPE 1-2 rising to 3), then the rest of the hour at RPE 3, nothing ignored',
  [lit.map((b) => [b.section, b.duration, b.targetRpe]), litSkipped], [[['WARM-UP', 600, '1-2→3'], ['MAIN SET', 3000, '3']], []]);
const litMain = parse(`${litText}\nmain: RPE 3-4`);
check('LIT ride with "main: RPE 3-4": main set fills the hour at RPE 3-4', litMain.map((b) => [b.section, b.duration, b.targetRpe]),
  [['WARM-UP', 600, '1-2→3'], ['MAIN SET', 3000, '3-4']]);
check('"90 min total" sets the length that open-ended blocks fill', durations(parse('90 min total\n10 min easy\nCOOL-DOWN\nEasy spin for the rest of the ride')), [600, 4800]);

// Sprint workout pasted from a PDF: wrapped lines, an "Effort:" note, rest in watts and RPE
const sprintText = `WARM-UP (20 min)
5 min light spinning
8 min progressive to Zone 5: gradually increase the effort until you reach maximum power output, without sprinting
2 min easy, to recover from the above
2 min including 3 × 6-second sprints (one every
30 seconds within the 2 minutes)
3 min easy, to recover before starting the main set
MAIN SET
2 sets of 4 x 15-second sprints
Effort: maximal, all-out
Between reps: 90 seconds active rest at 50 W
Between sets: 15 minutes active rest, easy (RPE
3)
Cool-down
Easy RPE 3 riding for the rest of the hour.`;
const sprintSkipped = [];
const sw = app.buildBlocksFromText(sprintText, FTP, { skipped: sprintSkipped, mapWatts: 345, sprintWatts: 840 });
check('PDF sprint workout: one hour, nothing ignored, warm-up exactly 20 min', [total(sw), sprintSkipped, total(sw.filter((b) => b.section === 'WARM-UP'))], [3600, [], 1200]);
check('PDF sprint workout: wrapped "(one every / 30 seconds)" keeps 30s gaps', durations(sw.slice(3, 9)), [6, 30, 6, 30, 6, 42]);
check('PDF sprint workout: main set = 2 x 4 sprints, 90s @ 50W between reps, 15 min @ RPE 3 between sets',
  sw.filter((b) => b.section === 'MAIN SET').map((b) => (b.isSprint ? 's' : `${b.duration}/${b.targetWatts}/${b.targetRpe}`)).join(' '),
  's 90/50/2 s 90/50/2 s 90/50/2 s 900/174/3 s 90/50/2 s 90/50/2 s 90/50/2 s');
check('"Effort:" note applies to the set above it', [sw.find((b) => b.isMainRep).description, parse('3 x 10 min\nEffort: RPE 6').map((b) => b.targetRpe)],
  ['Set 1/2 · Sprint 1/4: sprints · maximal, all-out', ['6', '6', '6']]);
const sessSkipped = [];
const sess = app.buildBlocksFromText(`Main Session
- 2 sets of 4 × 30 seconds all-out at maximum sprint effort, with 90 seconds of very easy spinning (50 W or less) after each sprint.
Between sets: 15 minutes steady at VT1, the top of your LIT range (RPE 4).
Cool-down: 10 minutes easy spin`, FTP, { skipped: sessSkipped, mapWatts: 345, sprintWatts: 840 });
check('"Main Session" heading + "90s easy after each sprint": recovery is not a sprint and follows every sprint',
  [sessSkipped, sess.filter((b) => b.section === 'MAIN SET').map((b) => (b.isSprint ? 's' : `${b.duration}/${b.targetWatts}`)).join(' ')],
  [[], 's 90/50 s 90/50 s 90/50 s 90/50 900/240 s 90/50 s 90/50 s 90/50 s 90/50']);
check('Wrapped line ending in a comma is joined', shape(parse('3 x 1 min hard,\n1 min easy')), '60t 60e 60t 60e 60t');
check('Open-ended text no longer swallows numbered lines', total(parse('1. 10 min easy\n2. 4 x 4 min hard')), 600 + 4 * 240);

const rpeOfAll = (t) => app.buildBlocksFromText(t, FTP).map((b) => b.targetRpe);
// Gradual ramps: watts or % with words between the two ends
const rampOf = (t) => { const b = app.buildBlocksFromText(t, FTP)[0]; return [b.isRamp, b.rampStartWatts, b.targetWatts]; };
check('Ramp: "from 150W gradually to 250W"', rampOf('10 min from 150W gradually to 250W'), [true, 150, 250]);
check('Ramp: "starting at 150W and gradually increasing to 250W"', rampOf('10 min starting at 150W and gradually increasing to 250W'), [true, 150, 250]);
check('Ramp: "gradually, start at 60% and finish at 85%"', rampOf('10 min gradually, start at 60% and finish at 85%'), [true, 180, 255]);
check('Ramp: adjacent "gradual 150-250W" still works', rampOf('10 min gradual 150-250W'), [true, 150, 250]);
check('Ramp: "from 50w to rpe 3, erg" goes from the watts up to the RPE', rampOf('3min gradual warm up from 50w to rpe 3, erg'), [true, 50, 174]);
check('Ramp: "from RPE 2 up to 200W" goes from the RPE up to the watts', rampOf('5 min ramp from RPE 2 up to 200W'), [true, 150, 200]);
check('No RPE written: taken from the wording, never from watts (ramp, sprint, steady)', rpeOfAll('10 min gradual 150W to 250W\n4 x 30s sprint, 2 min easy\n10 min tempo'), ['', '10', '2', '10', '2', '10', '2', '10', '4']);
check('Words -> RPE on the rider scale', rpeOfAll(['10 min very easy, nasal breathing', '10 min upper zone 1, full sentences', '10 min upper zone 2', '10 min somewhat hard',
  '10 min high tempo', '10 min at threshold', '10 min very hard, few words', '3 min super hard', '10 min all-out, neuromuscular', '10 min progressive from easy to hard',
  '10 min steady', '4 min at maximal aerobic power'].join('\n')), ['1', '3', '3.5', '4', '5', '6-7', '6-7', '8-9', '10', '2→5', '', '8-9']);
check('Words -> watts on the rider scale (FTP 300, MAP 345)', app.buildBlocksFromText(['10 min very easy', '10 min upper zone 1', '10 min zone 2', '10 min upper zone 2',
  '10 min somewhat hard', '10 min tempo', '10 min high tempo', '10 min hard', '10 min very hard', '10 min threshold', '3 min super hard', '1 min anaerobic', '10 min steady', '10 min neuromuscular'].join('\n'), FTP, { mapWatts: 345, sprintWatts: 840 }).map((b) => b.targetWatts),
  [90, 174, 195, 216, 240, 240, 264, 264, 300, 300, 345, 420, 225, 840]);
check('A written RPE sets the same watts as its words', app.buildBlocksFromText('10 min RPE 1\n10 min RPE 2\n10 min RPE 4\n10 min RPE 5\n10 min RPE 6-7\n10 min RPE 8', FTP, { mapWatts: 345 }).map((b) => b.targetWatts), [90, 150, 240, 264, 300, 345]);
check('"Very easy" is always RPE 1', [rpeOfAll('10 min very easy\n10 min very easy spin, light'), sess.filter((b) => b.restKind === 'rep').map((b) => b.targetRpe)],
  [['1', '1'], ['1', '1', '1', '1', '1', '1', '1', '1']]);
check('A written RPE beats the wording', rpeOfAll('10 min easy RPE 3\n15 min steady at VT1 (RPE 4)'), ['3', '4']);
check('Steady range is not a ramp', rampOf('10 min 180-220W steady'), [false, undefined, 200]);

// Per-interval target RPE
const rpeOf = (t) => app.buildBlocksFromText(t, FTP).map((b) => b.targetRpe);
check('RPE: "RPE of 4", "RPE 4 to 5"', rpeOf('10 min at an RPE of 4\n10 min 200W (rpe 4 to 5)'), ['4', '4-5']);
check('RPE: own line under an interval', rpeOf('4 x 3 min 280W\n- RPE 8\n10 min 200W\n7/10'), ['8', '8', '8', '8', '7']);
check('RPE: nested sprints and their easy riding', rpeOf('2 min including 2 x 6-second sprints (one every 30 seconds) RPE 8, easy RPE 2'), ['8', '2', '8', '2']);
check('RPE: rest between sets', rpeOf('2 sets of 2 x 1 min at 120% RPE 9, 1 min easy RPE 3; 5 min between sets RPE 2').slice(2, 4), ['9', '2']);

// Target RPE by label, written after the intervals
{
  const sk = [];
  const lb = app.buildBlocksFromText(`WARM-UP
10 min from 150W gradually to 250W
MAIN SET
2 sets of 2 x 3 min 300W, 2 min easy; 5 min between sets
10 min tempo
COOL-DOWN
10 min easy
Warm-up: RPE 3 -> 6
Reps: RPE 8
Recovery: RPE 2
Set recovery: RPE 1-2
Tempo: RPE 6
Cool-down: RPE 2
Hill: RPE 9`, FTP, { skipped: sk });
  check('Label RPEs: ramp, reps, recoveries, set rest, by word, by section', [lb.map((b) => b.targetRpe), sk],
    [['3→6', '8', '2', '8', '1-2', '8', '2', '8', '6', '2'], ['Hill: RPE 9']]);
  check('Label RPE: "Main set reps" only touches the main set', rpeOfAll('WARM-UP\n2 x 1 min hard, 1 min easy\nMAIN SET\n2 x 1 min hard, 1 min easy\nMain set reps: RPE 9'),
    ['5', '2', '5', '9', '2', '9']);
}

// ERG by label, or in the note line under an interval
{
  const sk = [];
  const eb = app.buildBlocksFromText(`WARM-UP
10 min from 150W gradually to 250W
MAIN SET
2 x 3 min 300W, 2 min easy
10 min tempo
- ERG 240W
2 x 30s sprint, 4 min easy
COOL-DOWN
10 min easy
Warm-up: ERG
Reps: ERG, RPE 8
Recovery - ERG 150W
Cool-down: ERG at 50%
Hill: ERG`, FTP, { skipped: sk });
  check('ERG labels: only the named parts switch to ERG, at the given watts',
    [eb.map((b) => [b.isErg, b.targetWatts, b.targetRpe]), sk],
    [[[true, 250, ''], [true, 300, '8'], [true, 150, '2'], [true, 300, '8'], [true, 240, '4'], [false, 840, '10'], [true, 150, '2'], [false, 840, '10'], [true, 150, '2']], ['Hill: ERG']]);
  check('ERG label keeps a ramp ramping', [eb[0].isRamp, eb[0].rampStartWatts], [true, 150]);
}

// =========================== Workout library ===========================
let lib = app.upsertWorkout([], 'vo2 4x4', 'old', 1);
lib = app.upsertWorkout(lib, 'Sweet spot', 'a', 2);
lib = app.upsertWorkout(lib, 'VO2 4x4', 'new', 3);
check('Library: same name (any case) replaces, list sorted by name', JSON.stringify(lib.map((w) => [w.name, w.text])), JSON.stringify([['Sweet spot', 'a'], ['VO2 4x4', 'new']]));
check('Library: download file names are safe', [app.workoutFileName('VO2: 4x4 / hard?'), app.workoutFileName('  '), app.workoutFileName('Über 40/20')], ['VO2 4x4 hard.txt', 'workout.txt', 'Über 40 20.txt']);
check('Library: upload file name becomes the workout name', [app.workoutNameFromFile('VO2_4x4.txt'), app.workoutNameFromFile('Sweet spot 3x10.md'), app.workoutNameFromFile('.txt')], ['VO2 4x4', 'Sweet spot 3x10', 'Uploaded workout']);

const backupJson = app.buildWorkoutBackup(lib, new Date(Date.UTC(2026, 10, 19)));
check('Backup: round trip keeps every name and text', JSON.stringify(app.parseWorkoutBackup(backupJson).map((w) => [w.name, w.text])), JSON.stringify(lib.map((w) => [w.name, w.text])));
check('Backup: other JSON, broken JSON and plain text are not backups', [app.parseWorkoutBackup('{"workouts":[]}'), app.parseWorkoutBackup('{oops'), app.parseWorkoutBackup('10 min easy')], [null, null, null]);
check('Backup: bad entries and duplicate names are skipped', app.parseWorkoutBackup(JSON.stringify({ type: 'sprintshift-workouts', version: 1,
  workouts: [{ name: 'A', text: 'x\r\ny' }, { name: 'a', text: 'dup' }, { name: '', text: 'z' }, { name: 'B', text: '  ' }, null, { name: 3, text: 'q' }] })).map((w) => [w.name, w.text]), [['A', 'x\ny']]);
const incoming = [{ name: 'sweet spot', text: 'a', savedAt: 5 }, { name: 'VO2 4x4', text: 'changed', savedAt: 5 }, { name: 'Z2 long', text: 'z', savedAt: 5 }];
const keep = app.mergeWorkoutBackup(lib, incoming, false);
check('Backup restore, keep mine: adds new, keeps conflicting, skips identical',
  [keep.added, keep.replaced, keep.kept, keep.unchanged, JSON.stringify(keep.list.map((w) => [w.name, w.text]))],
  [1, 0, 1, 1, JSON.stringify([['Sweet spot', 'a'], ['VO2 4x4', 'new'], ['Z2 long', 'z']])]);
const repl = app.mergeWorkoutBackup(lib, incoming, true);
check('Backup restore, replace: conflicting workout takes the backup text', [repl.replaced, repl.list.find((w) => w.name === 'VO2 4x4').text, repl.list.length], [1, 'changed', 3]);

// =========================== Strava upload helpers ===========================
check('Strava: title uses the workout name', app.stravaActivityTitle('  VO2   4x4 '), 'SprintShift workout: VO2 4x4');
check('Strava: title without a workout name', [app.stravaActivityTitle(''), app.stravaActivityTitle(null)], ['SprintShift workout', 'SprintShift workout']);
const authUrl = new URL(app.stravaAuthorizeUrl('12345', 'http://localhost:8000/sprintshift.html', 'ss-abc123'));
check('Strava: sign-in address', [authUrl.origin + authUrl.pathname, authUrl.searchParams.get('client_id'), authUrl.searchParams.get('redirect_uri'),
  authUrl.searchParams.get('response_type'), authUrl.searchParams.get('scope'), authUrl.searchParams.get('state')],
  ['https://www.strava.com/oauth/authorize', '12345', 'http://localhost:8000/sprintshift.html', 'code', 'activity:write', 'ss-abc123']);
check('Strava: sign-in result is read from the page address', app.parseStravaCallback('?state=ss-0a1b&code=xyz&scope=read,activity:write'),
  { state: 'ss-0a1b', code: 'xyz', scope: 'read,activity:write', error: '' });
check('Strava: denied sign-in is read too', app.parseStravaCallback('?state=ss-ff&error=access_denied').error, 'access_denied');
check('Strava: other query strings are not sign-ins', [app.parseStravaCallback(''), app.parseStravaCallback('?demo'), app.parseStravaCallback('?code=x&state=evil'), app.parseStravaCallback('?state=ss-ab')], [null, null, null, null]);
check('Strava: upload permission in the granted scope', [app.stravaScopeOk('read,activity:write'), app.stravaScopeOk('read'), app.stravaScopeOk('')], [true, false, false]);
check('Strava: duplicate upload errors name the existing activity', [
  app.stravaDuplicateId('sprintshift.fit duplicate of activity 1234567890'),
  app.stravaDuplicateId("sprintshift.fit duplicate of <a href='/activities/987654' target='_blank'>Morning Ride</a>"),
  app.stravaDuplicateId('Improperly formatted data.'), app.stravaDuplicateId(null)], ['1234567890', '987654', null, null]);
check('Strava: app details check', [app.validStravaAppDetails('12345', 'a'.repeat(40)), app.validStravaAppDetails('12a45', 'a'.repeat(40)), app.validStravaAppDetails('12345', 'short'), app.validStravaAppDetails('12345', 'has space'.repeat(5))], [true, false, false, false]);
Object.assign(state, { records: [1, 2, 3], stravaUploadedCount: 3 });
const upNow = app.stravaRideUploaded();
state.records = [1, 2, 3, 4];
check('Strava: ride counts as uploaded only until more seconds are recorded', [upNow, app.stravaRideUploaded()], [true, false]);
state.stravaUploadedCount = 0;

// =========================== .FIT export (Garmin FIT SDK) ===========================
Object.assign(state, {
  parsedBlocks: d, currentBlockIndex: 0, blockElapsed: 0, records: [], laps: [], currentLapRecords: [],
  recordingStartTime: null, currentLapStartMs: null, totalDistanceM: 0, totalWorkJ: 0, liveSpeedTs: 0
});
const t0 = Date.UTC(2026, 10, 19, 17, 0, 0);
state.recordingStartTime = t0;
state.currentLapStartMs = t0;
for (let sec = 1; sec <= 120; sec++) {
  state.liveWatts = sec <= 60 ? 200 : 900;
  state.liveCadence = sec <= 60 ? 90 : 115;
  state.liveHr = 120 + Math.floor(sec / 4);
  state.blockElapsed = sec;
  app.recordTelemetryTick(t0 + sec * 1000);
  if (sec === 60) app.finalizeCurrentLap(t0 + sec * 1000);
}
app.finalizeCurrentLap(t0 + 120 * 1000);
const fitBytes = app.buildFitBinary();

const stream = Stream.fromByteArray(Array.from(fitBytes));
check('FIT: recognised as a FIT file', Decoder.isFIT(stream), true);
const decoder = new Decoder(stream);
check('FIT: header and file CRC valid', decoder.checkIntegrity(), true);
const { messages, errors } = decoder.read();
check('FIT: decodes without errors', errors.map(String), []);
check('FIT: file type activity, sport cycling / indoor', [messages.fileIdMesgs[0].type, messages.sessionMesgs[0].sport, messages.sessionMesgs[0].subSport], ['activity', 'cycling', 'indoorCycling']);
check('FIT: 120 records with power, cadence and HR', [messages.recordMesgs.length, messages.recordMesgs[0].power, messages.recordMesgs[0].cadence, messages.recordMesgs[0].heartRate], [120, 200, 90, 120]);
check('FIT: 2 laps with correct average power', messages.lapMesgs.map((l) => l.avgPower), [200, 900]);
const session = messages.sessionMesgs[0];
check('FIT: session totals (time, work kJ, max power)', [session.totalTimerTime, session.totalWork, session.maxPower, session.avgCadence], [120, 66000, 900, 103]);
check('FIT: distance comes from the virtual speed, not the trainer', Math.round(session.totalDistance) > 1000, true);

// --- Virtual speed: flat road, realistic at easy and hard watts, with momentum ---
{
  const kmh = (w) => Math.round(app.virtualSteadySpeedMps(w) * 3.6);
  check('Virtual speed: 125 / 200 / 300 / 400 W in km/h', [kmh(125), kmh(200), kmh(300), kmh(400)], [25, 32, 41, 47]);
  check('Virtual speed: 0 W stands still', app.virtualSteadySpeedMps(0), 0);
  let up = true;
  for (let w = 10; w <= 1500; w += 10) if (app.virtualSteadySpeedMps(w) <= app.virtualSteadySpeedMps(w - 10)) up = false;
  check('Virtual speed: more watts is always faster', up, true);
  let v = app.virtualSteadySpeedMps(900);
  v = app.nextVirtualSpeedMps(v, 100);
  check('Virtual speed: after a sprint the bike coasts down, it does not drop at once', v * 3.6 > 50, true);
  for (let s = 0; s < 120; s++) v = app.nextVirtualSpeedMps(v, 100);
  check('Virtual speed: then settles at the speed of the new watts', Math.abs(v - app.virtualSteadySpeedMps(100)) < 0.01, true);
  v = 0;
  for (let s = 0; s < 3; s++) v = app.nextVirtualSpeedMps(v, 200);
  check('Virtual speed: speeds up from a standstill without overshooting', v > 0 && v < app.virtualSteadySpeedMps(200), true);
}

// --- Auto sprint gear: every sprint lands on the Sprint gear, whatever was shifted during earlier sprints ---
{
  state.parsedBlocks = sit;
  state.inSprintMode = false;
  state.gear = 8;
  const gears = [];
  sit.forEach((b, i) => {
    app.jumpToBlock(i);
    if (b.isSprint) { gears.push(state.gear); app.shiftGear(-20); } // tired: shift down mid-sprint
  });
  check('Auto sprint: every sprint starts at the sprint gear', gears.length > 0 && gears.every((g) => g === 34), true);
  state.parsedBlocks = [];
}

// --- Short VO2 efforts (RPE 8-9) are not sprints: they get the VO2 macro; all out is a sprint ---
{
  const firstWork = (t) => app.buildBlocksFromText(t, 300).find((b) => !/Recovery/.test(b.description));
  const sh = (t) => { const b = firstWork(t); return [b.duration, !!b.isSprint, !!b.isVo2, b.targetRpe, b.targetWatts]; };
  const vo2Text = 'Main Session\n2 sets of 8 × 40 seconds on at the hardest power you can repeat evenly, RPE 8-9, with 20 seconds of easy spinning after each.';
  check('VO2: 40 s at the hardest power you can repeat, RPE 8-9 is VO2, not a sprint', sh(vo2Text), [40, false, true, '8-9', 390]);
  check('VO2: all 16 efforts get the VO2 macro, none is a sprint', [app.buildBlocksFromText(vo2Text, 300).filter((b) => b.isVo2).length, app.buildBlocksFromText(vo2Text, 300).filter((b) => b.isSprint).length], [16, 0]);
  check('VO2: "hardest you can repeat" without an RPE is RPE 8-9 at MAP', sh('8 x 30 s at the hardest power you can repeat, 30 s easy'), [30, false, true, '8-9', 390]);
  check('VO2: 1 min at RPE 9 gets the VO2 macro, 3 min at RPE 8-9 does not', [sh('6 x 1 min RPE 9, 1 min easy')[2], sh('5 x 3 min RPE 8-9, 3 min easy')[2]], [true, false]);
  check('Sprint: 30 s as hard as you can is an all-out sprint', sh('6 x 30 s as hard as you can, 90 s easy'), [30, true, false, '10', 840]);
  check('Sprint: written watts stay, RPE 10', sh('4 x 20 s at 600W, as hard as possible'), [20, true, false, '10', 600]);
  check('Sprint: a 4 min effort is neither', sh('5 x 4 min as hard as you can, 3 min easy between').slice(1, 3), [false, false]);

  // In the ride: each effort jumps to the VO2 gear, each rest drops back to the recovery gear
  state.parsedBlocks = app.buildBlocksFromText(vo2Text, 300);
  Object.assign(state, { workoutRunning: false, inSprintMode: false, gear: 8, savedRecoveryGear: 8 });
  app.jumpToBlock(0);
  const g1 = [state.gear, state.inSprintMode, state.macroKind];
  app.shiftGear(1);
  app.jumpToBlock(1);
  const r1 = state.gear;
  app.shiftGear(2);
  app.jumpToBlock(2);
  const g2 = state.gear;
  app.jumpToBlock(3);
  check('VO2 macro: effort on the VO2 gear, rest back on the recovery gear (shifts in the rest kept)', [g1, r1, g2, state.gear, state.inSprintMode], [[21, true, 'vo2'], 8, 21, 10, false]);
  state.parsedBlocks = [];
}

// --- Wrapped lines: a line with its own duration after "between" is a new interval ---
{
  const desc = (t) => app.buildBlocksFromText(t, 300).map((b) => `${b.duration} ${b.isRamp ? 'ramp' : ''}`.trim());
  check('Wrapped: "… 3 min easy between" then "10 min ERG ramp" stays two parts', desc('MAIN SET\n3 x 4 minutes at 90% of maximal aerobic power, 3 min easy between\n10 min ERG ramp 150-300W'), ['240', '180', '240', '180', '240', '600 ramp']);
  check('Wrapped: "between" followed by words still joins', desc('3 x 4 min hard, 3 min easy between\nthe reps'), ['240', '180', '240', '180', '240']);
  check('Wrapped: "every" followed by a duration still joins', desc('10 min easy with a 6 s sprint every\n2 minutes'), app.buildBlocksFromText('10 min easy with a 6 s sprint every 2 minutes', 300).map((b) => `${b.duration} ${b.isRamp ? 'ramp' : ''}`.trim()));
}

// --- Ramp RPE: the target climbs from where the ramp starts to where it ends ---
{
  const [ramp] = app.buildBlocksFromText('10 min progressive from zone 2 to MAP', 300);
  const at = (f) => app.currentTargetRpe(ramp, ramp.duration * f);
  check('Ramp RPE: zone 2 to MAP climbs 3 -> 9', [ramp.isRamp, at(0), at(0.5), at(1)], [true, '3', '6', '9']);
  const [, named] = app.buildBlocksFromText('5 min easy\n8 min progressive to Zone 5 · RPE 8-9', 300);
  check('Ramp RPE: no start named starts at the RPE of the interval before', app.currentTargetRpe(named, 0), '2');
  const [steady] = app.buildBlocksFromText('5 min zone 2', 300);
  check('Ramp RPE: a steady block keeps its RPE', app.currentTargetRpe(steady, 120), steady.targetRpe);
}

// --- Opening ramp: a ramp that starts the workout is a warm-up and starts at very easy ---
{
  const [erg] = app.buildBlocksFromText('10 min ERG gradually from Z1 to 204W\n5 min easy', 300);
  check('Warm-up ramp: ERG from Z1 starts at very easy (30% FTP)', [erg.isErg, erg.isRamp, erg.rampStartWatts, erg.targetWatts], [true, true, 90, 204]);
  const [written] = app.buildBlocksFromText('10 min ERG ramp 150-250W', 300);
  check('Warm-up ramp: a start written in watts is kept', written.rampStartWatts, 150);
  const [, later] = app.buildBlocksFromText('5 min easy\n10 min ERG gradually from Z1 to 204W', 300);
  check('Warm-up ramp: a ramp later in the workout starts at the interval before', later.rampStartWatts, 150);
  const [, , afterSprint] = app.buildBlocksFromText('5 min tempo\n10 sec sprint\n5 min ramp to threshold', 300);
  check('Ramp start: a sprint before it is passed over', afterSprint.rampStartWatts, 240);
  const [, down] = app.buildBlocksFromText('5 min threshold\n5 min ramp to tempo', 300);
  check('Ramp start: no start above its end', down.rampStartWatts < down.targetWatts, true);
  const [, fromW] = app.buildBlocksFromText('5 min easy\n5 min ramp from 200W to 300W', 300);
  check('Ramp start: a start written in watts is kept', fromW.rampStartWatts, 200);
  const coach = app.buildBlocksFromText('Warm-up (20 minutes):\n•  5 min light spinning\n•  8 min progressively increasing the effort until reaching maximal aerobic effort, without sprinting (increase effort every minute or so for 7 minutes, and then every 15 seconds over the final minute to hit maximum aerobic effort)', 300, { mapWatts: 345 });
  check('Ramp steps: every minute for 7 min, then every 15 s over the final minute -> two parts',
    coach.map((b) => [b.duration, b.isRamp, b.rampStartWatts || null, b.targetWatts, b.rampStepSec || null]),
    [[300, false, null, 150, null], [420, true, 150, 275, 60], [60, true, 275, 345, 15]]);
  check('Ramp steps: the parts follow on in RPE', [app.currentTargetRpe(coach[1], 0), app.currentTargetRpe(coach[1], 420), app.currentTargetRpe(coach[2], 0), app.currentTargetRpe(coach[2], 60)], ['2', '5.5', '5.5', '9']);
  const zonesOf = (b) => app.rampZoneSlices(b, 300).map((sl) => [sl.style.zone, Math.round(sl.from * b.duration), Math.round(sl.to * b.duration)]);
  check('Ramp colours: RPE 2 -> 5.5 passes Z1, Z2 and Z3 in turn', zonesOf(coach[1]).map((z) => z[0]), ['Z1 Recovery', 'Z2 Endurance', 'Z3 Tempo']);
  check('Ramp colours: slices cover the whole ramp', [zonesOf(coach[1])[0][1], zonesOf(coach[1]).at(-1)[2]], [0, 420]);
  check('Ramp colours: final minute RPE 5.5 -> 9 passes Z3, Z4 and Z5', zonesOf(coach[2]).map((z) => z[0]), ['Z3 Tempo', 'Z4 Threshold', 'Z5 VO2']);
  check('Ramp steps: part labels', [coach[1].description.endsWith('· a step every 1 min'), coach[2].description], [true, 'Final 1:00 of the ramp: a step every 15 s']);
  const [one] = app.buildBlocksFromText('10 min ramp to threshold, step up every 2 minutes', 300);
  check('Ramp steps: one pace sets the gear step for the whole ramp', [one.duration, one.rampStepSec], [600, 120]);
  const [, plain] = app.buildBlocksFromText('5 min easy\n8 min progressive to Zone 5', 300);
  check('Ramp steps: none written keeps 30 s', plain.rampStepSec, undefined);
}

// --- Jump back: the ride clock keeps every second ridden, the total grows, the .FIT holds it all ---
{
  state.parsedBlocks = app.buildBlocksFromText('10 min easy\n10 min tempo', 300);
  Object.assign(state, { records: [], laps: [], currentLapRecords: [], stops: [], stoppedNow: false, totalDistanceM: 0, totalWorkJ: 0, recordingStartTime: null, currentLapStartMs: null, workoutRunning: true });
  app.jumpToBlock(0);
  let t0 = Date.UTC(2026, 11, 16, 7, 0, 0);
  const ride = (sec) => { for (let k = 0; k < sec; k++) { state.blockElapsed++; state.blockTimeLeft--; app.recordTelemetryTick(t0 += 1000); } };
  state.liveWatts = 200;
  app.jumpToBlock(1); ride(300);                  // 5 min into the tempo block...
  app.jumpToBlock(0, undefined, 60); ride(120);   // ...then back to minute 1 of the easy block
  check('Jump back: ride clock counts every second ridden', app.getRideClockSec(), 420);
  check('Jump back: total = ridden + what is left of the plan', app.getRideTotalSec(), 420 + (600 - 180) + 600);
  // Pausing records the break as a stop
  state.workoutRunning = false;
  state.pauseRecording = true; state.pauseSec = 0;
  for (let k = 0; k < 30; k++) app.pausedSecondTick(t0 += 1000);
  check('Pause: the break is recorded (clock and stop)', [app.getRideClockSec(), state.stops.length, state.stops[0].dur], [450, 1, 30]);
  app.finalizeCurrentLap(t0);
  const fit = app.buildFitBinary();
  const { messages } = new Decoder(Stream.fromByteArray(Array.from(fit))).read();
  check('Jump back + pause: the .FIT holds every second', messages.recordMesgs.length, 450);
  check('Jump by hand: each lap ends at its last recorded second, no lap starts after its first second',
    messages.lapMesgs.every((l, i) => i === 0 || l.startTime.getTime() === messages.lapMesgs[i - 1].timestamp.getTime()), true);
  // Graph: the stretch ridden again is drawn in the repeat colour
  const c = app.updateCurveCache(app.getGraphScale());
  const segs = c.segments.concat([{ rep: c.rep }]);
  check('Graph: the first run and the repeat get their own colour', [segs.some((s) => !s.rep), segs.some((s) => s.rep)], [true, true]);
  Object.assign(state, { records: [], laps: [], currentLapRecords: [], stops: [], stoppedNow: false, pauseRecording: false, workoutRunning: false, parsedBlocks: [] });
}

// --- Gear settings: a new model or step keeps the sprint gear's brake load ---
{
  const lin = { model: 'linear', step: 2, geoStep: 3, geoBase: 10 };
  const geo3 = { model: 'geometric', step: 2, geoStep: 3, geoBase: 10 };
  const geo2 = { model: 'geometric', step: 2, geoStep: 2, geoBase: 10 };
  check('Gears: linear sprint gear 35 (70%) is geometric 3% gear 67', app.sameLoadGear(35, lin, geo3), 67);
  check('Gears: geometric 2% -> 3% keeps the load (gear 100 -> 67)', app.sameLoadGear(100, geo2, geo3), 67);
  check('Gears: converting there and back lands on the same gear', app.sameLoadGear(app.sameLoadGear(20, lin, geo3), geo3, lin), 20);
}

// --- Gear ramp: a jump lands on the gear auto ramp would have at that second ---
{
  state.parsedBlocks = app.buildBlocksFromText('5 min easy\n8 min progressive to zone 5\n5 min easy', 300);
  Object.assign(state, { rampBaseGears: {}, inSprintMode: false, workoutRunning: false, gear: 8, savedRecoveryGear: 8 });
  app.jumpToBlock(0);
  app.jumpToBlock(1, undefined, 240);
  check('Gear ramp: jumping 4 min into the ramp adds 8 gears', state.gear, 16);
  state.gear = 22;                                   // rode on to 7 min (+14)
  app.jumpToBlock(1, undefined, 60);
  check('Gear ramp: jumping back to 1 min puts the gear back to +2', state.gear, 10);
  app.jumpToBlock(1);
  check('Gear ramp: back to the ramp start is the entry gear', state.gear, 8);
  check('Ramp watts: the target follows the position in the ramp', [app.rampWattsAt(state.parsedBlocks[1], 0) < app.rampWattsAt(state.parsedBlocks[1], 240), app.rampWattsAt(state.parsedBlocks[1], 480)], [true, state.parsedBlocks[1].targetWatts]);
  state.parsedBlocks = [];
}

// --- ERG: a shift leaves ERG for the interval; Sprint (or the button) turns it back on ---
{
  state.parsedBlocks = app.buildBlocksFromText('5 min easy\n5 min ERG 200W\n5 min ERG 220W', 300);
  Object.assign(state, { rampBaseGears: {}, inSprintMode: false, workoutRunning: true, gear: 8, savedRecoveryGear: 8 });
  app.jumpToBlock(1);
  check('ERG: on in an ERG interval', !!app.getActiveErgBlock(), true);
  app.shiftGear(1);
  check('ERG: a shift leaves ERG and moves the gear', [!!app.getActiveErgBlock(), state.gear], [false, 9]);
  app.toggleSprintMode();
  check('ERG: Sprint turns ERG back on instead of sprinting', [!!app.getActiveErgBlock(), state.inSprintMode], [true, false]);
  app.shiftGear(-1); app.resumeErg();
  check('ERG: the button turns it back on', !!app.getActiveErgBlock(), true);
  app.toggleErg();
  check('ERG: a click on the gear switches to the gears', !!app.getActiveErgBlock(), false);
  app.toggleErg();
  check('ERG: a second click switches back to ERG', !!app.getActiveErgBlock(), true);
  app.shiftGear(1); app.jumpToBlock(2);
  check('ERG: the next ERG interval starts in ERG again', !!app.getActiveErgBlock(), true);
  // Zwift Click: both buttons switch ERG off and on again, whichever button arrives first
  app.jumpToBlock(1); resetGears(8);
  const combo = (first) => { press(first === '+', first === '-', 2000); press(true, true, 30); press(false, false, 100); };
  combo('+');
  check('ERG: Click both buttons switch to the gears (gear kept)', [!!app.getActiveErgBlock(), state.gear, state.inSprintMode], [false, 8, false]);
  combo('-');
  check('ERG: Click both buttons switch back to ERG', [!!app.getActiveErgBlock(), state.gear, state.inSprintMode], [true, 8, false]);
  combo('-'); combo('+');
  check('ERG: Click switches again both ways', !!app.getActiveErgBlock(), true);
  state.inSprintMode = true;
  combo('+');
  check('ERG: a sprint left on still lets Click switch ERG', [!!app.getActiveErgBlock(), state.inSprintMode], [false, false]);
  state.workoutRunning = false; state.parsedBlocks = [];
}

// --- RPE descriptions: a range shows how both ends feel ---
check('RPE text: a single RPE gives one description', app.rpeDescription('5'), 'Hard · stronger breathing');
check('RPE text: a range gives both ends', app.rpeDescription('3-4'), '3: Moderate · full sentences\n4: Somewhat hard · rhythmic breathing');
check('RPE text: a range inside one feel gives it once', app.rpeDescription('6-7'), 'Harder to very hard · few words');

// --- Background timer (Zwift Click keep-alive): a Web Worker keeps the pace in hidden tabs; setInterval without one ---
{
  const sent = [];
  const fakeWorkers = [];
  class FakeWorker { constructor(url) { this.url = url; this.terminated = false; fakeWorkers.push(this); } terminate() { this.terminated = true; } }
  Object.assign(sandbox, { Worker: FakeWorker, Blob: class { constructor(parts) { this.parts = parts; } }, URL: { createObjectURL: (b) => { sent.push(b.parts.join('')); return 'blob:test'; }, revokeObjectURL: () => {} } });
  let calls = 0;
  const stop = app.startBackgroundInterval(25000, () => { calls++; });
  check('Background timer: runs in a Web Worker at the same 25 s pace', [fakeWorkers.length, sent[0]], [1, 'setInterval(function(){postMessage(0);},25000);']);
  fakeWorkers[0].onmessage({}); fakeWorkers[0].onmessage({});
  check('Background timer: each worker message runs the keep-alive once', calls, 2);
  stop();
  check('Background timer: stopping ends the worker', fakeWorkers[0].terminated, true);
  delete sandbox.Worker; delete sandbox.Blob; delete sandbox.URL;
  let fallbackCalls = 0;
  const stopFallback = app.startBackgroundInterval(5, () => { fallbackCalls++; });
  await new Promise((r) => setTimeout(r, 40));
  stopFallback();
  const after = fallbackCalls;
  await new Promise((r) => setTimeout(r, 30));
  check('Background timer: without Web Workers it falls back to setInterval, and stops', [after > 0, fallbackCalls === after], [true, true]);
}

// --- Ride end: a popup; keep riding adds a recorded free ride, finish ends the ride ---
{
  const startRide = () => {
    state.parsedBlocks = app.buildBlocksFromText('1 min easy\n1 min tempo', 300);
    Object.assign(state, { records: [], laps: [], currentLapRecords: [], stops: [], stoppedNow: false, totalDistanceM: 0, totalWorkJ: 0, recordingStartTime: null, currentLapStartMs: null, workoutRunning: true, workoutFinished: false, endPrompt: false, jumpGraceSec: 0, liveWatts: 180, liveCadence: 90, cadenceSeen: true });
    app.jumpToBlock(0);
  };
  let t = Date.UTC(2026, 11, 17, 7, 0, 0);
  const tick = (n) => { for (let k = 0; k < n; k++) app.workoutSecondTick(t += 1000, false); };
  confirmAnswer = false;                         // "Keep riding"
  startRide(); tick(120);
  check('Ride end: keep riding adds a free ride after the plan', [state.parsedBlocks.length, state.parsedBlocks[2].isFree, state.currentBlockIndex, state.workoutFinished], [3, true, 2, false]);
  tick(400);
  check('Ride end: the free ride runs on past its first 5 min, every second recorded', [state.workoutFinished, state.records.length, state.blockElapsed, app.getPlanRemainingSec()], [false, 520, 400, 0]);
  app.finalizeCurrentLap(t);
  const fit = app.buildFitBinary();
  const { messages } = new Decoder(Stream.fromByteArray(Array.from(fit))).read();
  check('Ride end: the .FIT holds the free ride as its own lap', [messages.recordMesgs.length, messages.lapMesgs.length, Math.round(messages.lapMesgs[2].totalTimerTime)], [520, 3, 400]);
  // Starting over: the free ride of the last ride is gone, and the plan end asks again
  const plan = () => [state.parsedBlocks.length, state.parsedBlocks.some((b) => b.isFree), state.currentBlockIndex, app.getPlanRemainingSec()];
  app.resetWorkoutTimer();
  check('Restart after a free ride: the plan is the workout again', plan(), [2, false, 0, 120]);
  startRide(); tick(520);
  app.discardRide();
  check('Discard after a free ride: the plan is the workout again', plan(), [2, false, 0, 120]);
  startRide(); tick(520);
  Object.assign(state, { workoutRunning: false, workoutFinished: true });
  app.toggleWorkoutTimer();
  check('Start again after a finished free ride: the plan is the workout again, the recording goes on', [...plan(), state.records.length], [2, false, 0, 120, 520]);
  tick(120);
  check('Start again: the plan end asks again, one new free ride', [state.parsedBlocks.length, state.currentBlockIndex, state.blockTimeLeft], [3, 2, 300]);
  app.resetWorkoutTimer();
  confirmAnswer = true;                          // "Finish ride"
  startRide(); tick(120);
  check('Ride end: finish ends the ride at the plan end', [state.workoutFinished, state.records.length, state.parsedBlocks.length], [true, 120, 2]);
  state.workoutRunning = false; state.workoutFinished = false; state.parsedBlocks = [];

  // The ride ends when the End question opens: the time spent on it and the survey is not recorded
  const cls = { toggle() {}, add() {}, remove() {}, contains: () => false };
  testEls.confirmDialog = { open: false, classList: cls, showModal() { this.open = true; }, close() { this.open = false; }, addEventListener() {} };
  startRide(); state.rpeRises = []; tick(120);
  check('Ride end mark: the question opens at the plan end', [testEls.confirmDialog.open, state.endPrompt, state.records.length], [true, true, 120]);
  tick(90);                                      // reading the question
  app.closeConfirm(true);                        // End ride: on to the survey
  tick(200);                                     // filling in the survey
  check('Ride end mark: the survey sees the ride as it ended', [state.records.length, app.getRideClockSec()], [120, 120]);
  app.closeConfirm(true);                        // survey saved
  const lapSec = state.laps.reduce((sum, l) => sum + (l.timestampMs - l.startTimeMs) / 1000, 0);
  check('Ride end mark: 120 s plan is a 120 s ride (records, laps, distance)', [state.workoutFinished, state.records.length, lapSec, state.totalDistanceM === state.records[119].distanceM, state.endMark], [true, 120, 120, true, null]);
  startRide(); state.rpeRises = []; tick(120);
  tick(30);                                      // thinking, then Continue free ride
  app.closeConfirm(false);
  tick(10);
  check('Ride end mark: Continue keeps every second', [state.workoutFinished, state.records.length, state.endMark, state.currentBlockIndex], [false, 160, null, 2]);
  const lapsNow = () => app.rideLapsSoFar().map((l) => [l.firstRec, l.timerSec, l.block.isFree]);
  check('Continue: the last interval ends at the plan end, the question counts as free ride', lapsNow(), [[0, 60, false], [60, 60, false], [120, 40, true]]);
  app.finalizeCurrentLap(t);
  const fitLaps = new Decoder(Stream.fromByteArray(Array.from(app.buildFitBinary()))).read().messages.lapMesgs;
  check('Continue: the .FIT laps are as long as the intervals', fitLaps.map((l) => Math.round(l.totalTimerTime)), [60, 60, 40]);

  // The same sprints give the same survey numbers, ended at the plan end or ridden on
  const sprintRide = (after) => {
    startRide(); state.rpeRises = [];
    state.parsedBlocks = app.buildBlocksFromText('1 min easy\n30 sec sprint\n1 min easy\n30 sec sprint', 300);
    app.jumpToBlock(0);
    for (let k = 0; k < 180; k++) { state.liveWatts = state.parsedBlocks[state.currentBlockIndex].isSprint ? 900 : 150; tick(1); }
    after();
    const f = app.surveyFacts(app.rideLapsSoFar(), state.records, [], state.parsedBlocks);
    return [f.sprintSets.map((s) => [s.stats.power.avg, s.sprints.map((x) => x.faded)]), state.records.length];
  };
  check('Survey: sprints ended at the plan end', sprintRide(() => app.closeConfirm(true)), [[[900, [false, false]]], 180]);
  app.closeConfirm(true);
  check('Survey: the question and the free ride change nothing in the last sprint', sprintRide(() => { state.liveWatts = 100; tick(20); app.closeConfirm(false); tick(300); }), [[[900, [false, false]]], 500]);
  check('Survey: also by way of Back', sprintRide(() => { state.liveWatts = 100; tick(20); app.closeConfirm(true); app.surveyBack(); app.closeConfirm(false); tick(300); }), [[[900, [false, false]]], 480]);
  delete testEls.confirmDialog;
  state.workoutRunning = false; state.workoutFinished = false; state.parsedBlocks = [];
}

// --- Low sprint / VO2 gears from saved settings are reset to the defaults' load ---
{
  const ids = { sprintGearInput: { value: '22' }, vo2GearInput: { value: '21' } };
  sandbox.document.getElementById = (id) => ids[id] || null;
  app.guardLowMacroGears();
  check('Gear guard: sprint 22 (44%) resets to 34; VO2 21 (42%) stays', [ids.sprintGearInput.value, ids.vo2GearInput.value], ['34', '21']);
  Object.assign(ids, { sprintGearInput: { value: '36' }, vo2GearInput: { value: '10' } });
  app.guardLowMacroGears();
  check('Gear guard: sprint 36 stays; VO2 10 (20%) resets to 21', [ids.sprintGearInput.value, ids.vo2GearInput.value], ['36', '21']);
  sandbox.document.getElementById = (id) => testEls[id] || null;
}

// --- Ride data keeps the gear each second, "erg" in ERG, and an active sprint / VO2 macro ---
{
  state.parsedBlocks = app.buildBlocksFromText('1 min easy\n10 sec sprint\n1 min easy', 300);
  Object.assign(state, { records: [], laps: [], currentLapRecords: [], stops: [], stoppedNow: false, totalDistanceM: 0, totalWorkJ: 0, recordingStartTime: null, currentLapStartMs: null, workoutRunning: true, workoutFinished: false, endPrompt: false, jumpGraceSec: 0, inSprintMode: false, gear: 8, savedRecoveryGear: 8, liveWatts: 200, liveCadence: 90, cadenceSeen: true });
  app.jumpToBlock(0);
  let t = Date.UTC(2026, 11, 18, 9, 0, 0);
  for (let k = 0; k < 75; k++) app.workoutSecondTick(t += 1000, false);
  const r = state.records;
  check('Ride data: gear per second, sprint macro marked', [r[10].gear, r[10].macro, r[63].gear, r[63].macro], [8, undefined, 34, 'sprint']);
  state.workoutRunning = false; state.parsedBlocks = [];
}

// --- Pedal to start: 3 s of pedalling starts a loaded workout that hasn't started yet ---
{
  state.parsedBlocks = app.buildBlocksFromText('1 min easy\n1 min tempo', 300);
  Object.assign(state, { workoutRunning: false, pauseRecording: false, workoutFinished: false, recordingStartTime: null, records: [], laps: [], currentLapRecords: [], stops: [] });
  app.jumpToBlock(0);
  const pedal = (rpm, dt) => { nowMs += dt; app.applyCadence(rpm); };
  pedal(85, 0); pedal(85, 1000); pedal(0, 1000); pedal(85, 1000); pedal(85, 1000); pedal(85, 1000);
  check('Pedal start: a pause in pedalling restarts the 3 s count', state.workoutRunning, false);
  pedal(85, 1000);
  check('Pedal start: 3 s of pedalling starts the workout', state.workoutRunning, true);
  app.toggleWorkoutTimer(); // pause while still pedalling
  pedal(85, 1000); pedal(85, 2000); pedal(85, 2000);
  check('Pedal start: a pause while still pedalling stays paused', state.workoutRunning, false);
  pedal(0, 1000); pedal(85, 1000); pedal(85, 1000); pedal(85, 1000); pedal(85, 1000);
  check('Pedal start: stopped, then 3 s of pedalling resumes a paused ride', state.workoutRunning, true);
  // A restored ride never runs on by pedalling; a finished one stays finished
  const saved = (finished) => JSON.stringify({ savedAt: 1, recordingStartTime: 1, records: [{ timestampMs: 1, power: 100 }], currentBlockIndex: 1, blockElapsed: 10, blockTimeLeft: 50, coachText: 'MAIN SET\n5 min RPE 3\n5 min RPE 4', finished });
  testEls.coachInput = { value: 'MAIN SET\n5 min RPE 3\n5 min RPE 4', classList: { add() {}, remove() {}, toggle() {} }, style: {}, dataset: {} };
  for (const finished of [false, true]) {
    app.toggleWorkoutTimer(); // pause the running ride first
    sandbox.localStorage.setItem('sprintshift.session.v1', saved(finished));
    app.restoreSession();
    pedal(0, 1000); pedal(85, 1000); pedal(85, 1000); pedal(85, 1000); pedal(85, 1000); pedal(85, 1000);
    check(`Pedal start: pedalling does not run a restored ${finished ? 'finished' : 'unfinished'} ride`, [state.workoutRunning, state.workoutFinished], [false, finished]);
    app.applyJump({ index: 0, offset: 30 });
    check(`Restore: a graph jump moves a restored ${finished ? 'finished' : 'unfinished'} ride but does not run it`, [state.workoutRunning, state.currentBlockIndex, state.blockElapsed], [false, 0, 30]);
    state.workoutRunning = true;
  }
  app.toggleWorkoutTimer(); // pause
  sandbox.localStorage.setItem('sprintshift.session.v1', JSON.stringify({ ...JSON.parse(saved(undefined)), blockTimeLeft: 0 }));
  app.restoreSession();
  check('Restore: an older save at the very end of its plan comes back finished', state.workoutFinished, true);
  state.workoutRunning = false; state.workoutFinished = false; state.records = [];
  sandbox.localStorage.removeItem('sprintshift.session.v1');
  delete testEls.coachInput;
  Object.assign(state, { workoutRunning: false, pauseRecording: false, recordingStartTime: null, parsedBlocks: [] });
}

// --- Riding on after an upload: only the new part goes to Strava, as a new activity ---
{
  const saved = { records: state.records, laps: state.laps, stravaUploadedCount: state.stravaUploadedCount, rpeRises: state.rpeRises };
  const T0 = Date.UTC(2026, 11, 18, 12);
  const recs = Array.from({ length: 10 }, (_, k) => ({ timestampMs: T0 + 1000 * (k < 6 ? k : k + 100), power: 100 + k, hr: 140, cadence: 90, speedMps: 8, distanceM: 8 * (k + 1) }));
  const lapA = app.lapFromRecords(recs.slice(0, 4), T0, T0 + 4000, null, 0);
  const lapB = app.lapFromRecords(recs.slice(4, 8), T0 + 4000, T0 + 108000, null, 4); // straddles the upload
  const lapC = app.lapFromRecords(recs.slice(8), T0 + 108000, T0 + 110000, null, 8);
  Object.assign(state, { records: recs, laps: [lapA, lapB, lapC], stravaUploadedCount: 0, rpeRises: [2, 7] });
  check('Strava part: nothing uploaded yet means the whole ride', app.stravaNewPart(), null);
  state.stravaUploadedCount = 10;
  check('Strava part: all of it uploaded means nothing new', app.stravaNewPart(), null);
  state.stravaUploadedCount = 6;
  const part = app.stravaNewPart();
  check('Strava part: the seconds after the upload, distance from 0', [part.records.length, part.records[0].power, part.records[0].distanceM, part.totalDistanceM, part.recordingStartTime - T0], [4, 106, 8, 32, 106000]);
  check('Strava part: laps before it dropped, the split lap cut at the upload, later laps re-indexed', part.laps.map((l) => [l.firstRec, l.timerSec, l.startTimeMs - T0]), [[0, 2, 106000], [2, 2, 108000]]);
  check('Strava part: work and RPE rises of the new part only', [part.totalWorkJ, part.rpeRises], [106 + 107 + 108 + 109, [1]]);
  const fit = app.buildFitBinary(part);
  check('Strava part: the .FIT of the part is smaller than the whole ride', fit.length < app.buildFitBinary().length, true);
  const partDec = new Decoder(Stream.fromByteArray(fit));
  const { messages: pm, errors: pe } = partDec.read();
  check('Strava part: Garmin reads its .FIT without errors, 4 records from the part start, 2 laps', [pe.length, pm.recordMesgs.length, pm.lapMesgs.length, pm.recordMesgs[0].timestamp.getTime() - T0, pm.sessionMesgs[0].startTime.getTime() - T0], [0, 4, 2, 106000, 106000]);
  state.surveyText = 'Old survey';
  state.surveyAtSec = 6;
  check('Strava part: a survey written before the earlier upload is not sent again', app.stravaDescription() !== 'Old survey', true);
  state.surveyAtSec = 10;
  check('Strava part: a survey written after riding on is the new part\'s text', app.stravaDescription(), 'Old survey');
  Object.assign(state, saved, { surveyText: null, surveyAtSec: 0 });
}

// --- Post-ride survey: workout type, numbers from the ride, Strava text ---
// The set lines carry thin Unicode spaces for alignment on Strava; plain() drops them
const plain = (lines) => lines.map((l) => l.replace(/[\u2002-\u200A\u202F]/g, ''));
// Where each column (before " · ") ends in Strava's font, in em: digits, the alignment spaces and
// the font's kerning around digits (measured); everything else is the same text in every set line
const STRAVA_W = { 0: 0.626, 1: 0.526, 2: 0.575, 3: 0.57, 4: 0.552, 5: 0.562, 6: 0.563, 7: 0.494, 8: 0.588, 9: 0.563,
  '\u2007': 0.6, '\u2002': 0.5, '\u2004': 0.333, '\u2008': 0.257, '\u2005': 0.25, '\u2006': 0.167, '\u2009': 0.125, '\u202F': 0.111, '\u200A': 0.042 };
const KERN_DD = ['3,-2,-3,-4,2,0,1,-19,6,-2', '-23,30,2,3,-21,1,-3,-27,-3,-46', '-7,17,3,0,-24,0,-4,0,1,-5', '0,0,-9,6,12,0,6,0,3,-15',
  '7,-20,-23,25,45,8,37,-34,22,-28', '-5,-5,-8,15,15,0,10,1,1,-15', '-2,-7,-20,7,24,5,17,-36,3,-17', '-12,0,1,13,-45,-12,-33,46,0,0',
  '6,3,0,7,12,0,5,-6,16,-1', '1,9,-1,-10,-6,-5,0,0,6,17'].map((r) => r.split(',').map(Number));
const KERN_PRE = { '(': [-46, -3, -4, -2, -36, -10, -32, 0, -21, -30], '#': [-2, 5, -2, -7, -3, -3, -4, -13, -1, 13] };
const KERN_POST = { ')': [-46, -4, -6, -6, -28, -3, -32, -1, -21, -26], ':': [-9, 1, -2, -20, -19, -16, -14, -30, -8, 0] };
const isDigit = (c) => c >= '0' && c <= '9';
const columnsEm = (line) => {
  const ends = [];
  let em = 0;
  [...line].forEach((c, i, all) => {
    if (line.startsWith(' · ', i)) ends.push(em);
    em += STRAVA_W[c] || 0;
    const p = all[i - 1];
    if (p !== undefined && isDigit(c) && isDigit(p)) em += KERN_DD[p][c] / 1000;
    else if (isDigit(c) && KERN_PRE[p]) em += KERN_PRE[p][c] / 1000;
    else if (isDigit(p) && KERN_POST[c]) em += KERN_POST[c][p] / 1000;
  });
  return [...ends, em];
};
const misalignEm = (a, b) => Math.max(...columnsEm(a).map((x, i) => Math.abs(x - columnsEm(b)[i])));
{
  const T = (name, text) => app.guessWorkoutType(name, text ? app.buildBlocksFromText(text, 300) : [], 300);
  check('Survey type: title words win, the first one in the title counts', [T('LIT 3h'), T('Zone 2 endurance'), T('SIT 2x4x30s'), T('VO2 40/20'), T('HIIT + sprints'), T('Sprints then VO2'), T('Hello')], ['LIT', 'LIT', 'SIT', 'HIT', 'HIT', 'SIT', null]);
  check('Survey type: without title words, the main set decides', [
    T('', 'MAIN SET\n6 x 15 sec sprint, 3 min easy between'),
    T('', 'MAIN SET\n5 x 3 min RPE 8, 3 min easy between'),
    T('', 'MAIN SET\n90 min RPE 3'),
    T('', 'MAIN SET\n20 min RPE 6')], ['SIT', 'HIT', 'LIT', null]);
  check('Survey: effort lengths as written', ['40', '240', '90', '150'].map((v) => app.effortLength(Number(v))), ['40 s', '4 min', '90 s', '2:30 min']);
  check('Survey: a sprint fades when its middle or last third drops under 75%', [
    app.sprintFaded([900, 900, 900, 880, 860, 850, 820, 800, 790]),
    app.sprintFaded([1000, 1000, 1000, 600, 600, 600, 600, 600, 600]),
    app.sprintFaded([900, 900, 900, 850, 850, 850, 500, 500, 500]),
    app.sprintFaded([900, 900])], [false, true, true, false]);

  // A ride: 2 sets of 3 x 20 s sprints (rides set 2's sprint 3 faded), then one 4 min HIT-type rep
  state.parsedBlocks = app.buildBlocksFromText('MAIN SET\n2 sets of 3 x 20 sec sprint, 1 min easy between, 2 min between sets', 300);
  Object.assign(state, { records: [], laps: [], currentLapRecords: [], stops: [], stoppedNow: false, totalDistanceM: 0, totalWorkJ: 0, recordingStartTime: null, currentLapStartMs: null, workoutRunning: true, workoutFinished: false, endPrompt: false, jumpGraceSec: 0, cadenceSeen: true, rpeRises: [], surveyText: null });
  app.jumpToBlock(0);
  let t = Date.UTC(2026, 11, 18, 8, 0, 0);
  for (const b of state.parsedBlocks) {
    for (let k = 0; k < b.duration; k++) {
      const faded = /Set 2\/2 · Sprint 3\//.test(b.description) && k >= 7;
      Object.assign(state, { liveWatts: b.isSprint ? (faded ? 500 : 900) : 150, liveCadence: b.isSprint ? 120 : 85, liveHr: b.isSprint ? 160 : 130 });
      app.workoutSecondTick(t += 1000, false);
    }
  }
  app.finalizeCurrentLap(t);
  const facts = app.surveyFacts(state.laps, state.records, [], state.parsedBlocks);
  const early = app.surveyFacts(state.laps.slice(0, 2), state.records, [], state.parsedBlocks);
  check('Survey facts: a ride ended in set 1 still has both planned sets', [early.sprintSets.length, early.sprintSets[1].sprints.length], [2, 0]);
  const early2 = app.defaultSurveyAnswers('SIT', early, null);
  early2.rpe = [8, 9];
  check('Survey facts: the unridden set has RPE but no numbers', plain(app.buildSurveyText(early2, early).split('\n').slice(1, 3)), ['Set 1: RPE 8 · 900 W (900) · 160 bpm (160) · 120 rpm (120)', 'Set 2: RPE 9']);
  const plan = (text) => app.surveyFacts([], [], [], app.buildBlocksFromText(text, 300));
  check('Survey facts: sets written on their own lines count as sets', plan('MAIN SET\nSet 1: 4 x 30 s all-out, 4 min easy between\n10 min easy\nSet 2: 4 x 30 s all-out, 4 min easy between').sprintSets.length, 2);
  check('Survey facts: "2 x (5 x 40 s / 20 s)" is two sets of efforts', plan('MAIN SET\n2 x (5 x 40 s RPE 9 / 20 s easy), 5 min easy between sets').effortSets.length, 2);
  check('Survey facts: warm-up openers are not a set', plan('WARM-UP\n2 min including 3 x 6-second sprints (one every 30 seconds)\nMAIN SET\n2 sets of 4 x 30 sec sprint, 4 min easy between, 10 min between sets').sprintSets.length, 2);
  check('Survey facts: sprints grouped into 2 sets of 3', facts.sprintSets.map((s) => s.sprints.length), [3, 3]);
  check('Survey facts: only the fading sprint is pre-marked', facts.sprintSets.map((s) => s.sprints.map((x) => x.faded)), [[false, false, false], [false, false, true]]);
  check('Survey facts: set 1 power, HR and cadence over the sprints only', facts.sprintSets[0].stats, { power: { avg: 900, max: 900 }, hr: { avg: 160, max: 160 }, cad: { avg: 120, max: 120 } });

  const a = app.defaultSurveyAnswers('SIT', facts, null);
  check('Survey SIT: nothing answered gives the type and the ride numbers', plain(app.buildSurveyText(a, facts).split('\n')), [
    'SIT · sprint average (peak)', 'Set 1: 900 W (900) · 160 bpm (160) · 120 rpm (120)',
    `Set 2: ${facts.sprintSets[1].stats.power.avg} W (900) · 160 bpm (160) · 120 rpm (120) · #3 faded`]);
  Object.assign(a, { rpe: [9, null], fuel: 90, next: '  longer warm-up ' });
  a.data.hr = false; a.data.cad = false; a.faded = {};
  check('Survey SIT: answers in, switched-off and unanswered parts left out', plain(app.buildSurveyText(a, facts).split('\n')), [
    'SIT · sprint average (peak)', 'Set 1: RPE 9 · 900 W (900)',
    `Set 2: ${facts.sprintSets[1].stats.power.avg} W (900)`, 'Carbs: 90 g', 'Next: longer warm-up']);

  // RPE rises: averages from the start of the main set (or interval) to the first press, then from press to press
  const recs = Array.from({ length: 6000 }, (_, k) => ({ power: k < 3900 ? 212 : 200, hr: k < 3900 ? (k < 60 ? null : 141) : 146, cadence: 90 }));
  const litFacts = app.surveyFacts([], recs, [3899, 3899, 5399], []);
  const lit = app.defaultSurveyAnswers('LIT', litFacts, null);
  Object.assign(lit, { rpe: [3], talk: 'yes', fuel: 130 });
  check('Survey LIT: each RPE rise has the time and averages since the start or the press before (no laps)', app.buildSurveyText(lit, litFacts).split('\n'), [
    'LIT', 'RPE: 3 · talk: yes',
    'RPE rise 1: after 65 min · avg 212 W · avg 141 bpm', 'RPE rise 2: 25 min later · avg 200 W · avg 146 bpm', 'Carbs: 130 g']);
  const riseText = (records, idx, removed = [], laps = []) => app.riseLines(app.surveyFacts(laps, records, idx, []).rises, removed).map((l) => l && `${l.label}: ${l.text}`);
  check('Survey RPE rise: three presses, each counted from the one before', riseText(recs, [599, 1199, 1799]).map((t) => t.split(' · ')[0]), ['RPE rise 1: after 10 min', 'RPE rise 2: 10 min later', 'RPE rise 3: 10 min later']);
  check('Survey RPE rise: no heart rate leaves bpm out, under a minute in seconds', riseText(recs.map((r) => ({ ...r, hr: null })), [29]), ['RPE rise 1: after 30 s · avg 212 W']);
  check('Survey RPE rise: leaving one out counts its stretch towards the next', riseText(recs, [3899, 5399], [true, false]), [null, 'RPE rise 1: after 90 min · avg 209 W · avg 142 bpm']);
  // 10 min warm-up at 120 W, then 212 W, from 75 min on 200 W
  const warm = recs.map((r, k) => ({ ...r, power: k < 600 ? 120 : k < 4500 ? 212 : 200, hr: k < 600 ? 110 : 141 }));
  const lapsOf = (...l) => l.map(([section, firstRec, timerSec]) => ({ firstRec, timerSec, block: { section } }));
  const planned = lapsOf(['WARM-UP', 0, 600], ['MAIN SET', 600, 5400]);
  check('Survey RPE rise: the warm-up does not count for the first press', riseText(warm, [4499, 5399], [], planned), ['RPE rise 1: after 65 min · avg 212 W · avg 141 bpm', 'RPE rise 2: 15 min later · avg 200 W · avg 141 bpm']);
  check('Survey RPE rise: no headings, counts from the start of the interval ridden', riseText(warm, [4499], [], lapsOf(['WARM-UP', 0, 600], ['WARM-UP', 600, 5400])), ['RPE rise 1: after 65 min · avg 212 W · avg 141 bpm']);
  check('Survey RPE rise: a main set of several intervals counts from its first', riseText(warm, [4499], [], lapsOf(['WARM-UP', 0, 600], ['MAIN SET', 600, 1800], ['MAIN SET', 2400, 3600])), ['RPE rise 1: after 65 min · avg 212 W · avg 141 bpm']);
  check('Survey RPE rise: after a press in the warm-up, the next leaves the warm-up out', riseText(warm, [299, 4499], [], planned), ['RPE rise 1: after 5 min · avg 120 W · avg 110 bpm', 'RPE rise 2: after 65 min · avg 212 W · avg 141 bpm']);
  check('Survey RPE rise: a removed warm-up press does not bring the warm-up back', riseText(warm, [299, 4499], [true, false], planned), [null, 'RPE rise 1: after 65 min · avg 212 W · avg 141 bpm']);
  // Opening ramps, from real workout texts: each interval ridden in full, R pressed at 75 min (warm-up 10 min)
  const lapsFrom = (text) => { let at = 0; return app.buildBlocksFromText(text, 300).map((b) => { const l = { firstRec: at, timerSec: b.duration, block: app.lapBlockInfo(b) }; at += b.duration; return l; }); };
  const firstMin = (text, idx = [4499]) => riseText(warm, idx, [], lapsFrom(text)).map((t) => t.split(' · ')[0].replace(/^.*: /, ''));
  check('Survey RPE rise: an opening ramp to RPE 3 under "Main set" is a warm-up', firstMin('MAIN SET\n10 min build from RPE 1 to RPE 3\n90 min RPE 3'), ['after 65 min']);
  check('Survey RPE rise: opening ramp, no headings, several LIT intervals: counts from the ramp\'s end', firstMin('10 min ramp to RPE 3-4\n30 min RPE 3\n60 min RPE 3'), ['after 65 min']);
  check('Survey RPE rise: an opening ramp in watts is judged from the FTP', firstMin('MAIN SET\n10 min ramp from 100W to 200W\n90 min 200W'), ['after 65 min']);
  check('Survey RPE rise: a stepped opening ramp is left out whole', firstMin('MAIN SET\n10 min ramp to RPE 4, every minute for 9 min, then every 15 s over the final minute\n90 min RPE 3'), ['after 65 min']);
  check('Survey RPE rise: an opening ramp to threshold is not a warm-up, also when it is stepped', [
    firstMin('MAIN SET\n10 min ramp to threshold\n90 min RPE 3'), firstMin('MAIN SET\n10 min ramp to threshold, every minute for 9 min, then every 15 s over the final minute\n90 min RPE 3')], [['after 75 min'], ['after 75 min']]);
  check('Survey RPE rise: a ramp later in the main set counts', firstMin('MAIN SET\n30 min RPE 3\n10 min ramp from RPE 2 to RPE 4\n60 min RPE 3'), ['after 75 min']);
  check('Survey RPE rise: after a press inside the opening ramp, the next counts from the ramp\'s end', firstMin('MAIN SET\n10 min build from RPE 1 to RPE 3\n90 min RPE 3', [299, 4499]), ['after 5 min', 'after 65 min']);
  lit.removed[0] = true; lit.removed[1] = true; lit.rpe = []; lit.talk = 'no';
  check('Survey LIT: removed rises are left out, talk test alone', app.buildSurveyText(lit, litFacts).split('\n'), ['LIT', 'Talk: no', 'Carbs: 130 g']);

  const hitFacts = { sprintSets: [], effortSets: [{ stats: { power: { avg: 345, max: 400 }, hr: { avg: 162, max: 170 }, cad: { avg: 96, max: 100 } } }, { stats: { power: { avg: 338, max: 390 }, hr: { avg: 166, max: 172 }, cad: { avg: 93, max: 99 } } }], effortLabel: '40 s', ride: { power: null, hr: null, cad: null }, rises: { records: [], laps: [], at: [] } };
  const hit = app.defaultSurveyAnswers('HIT', hitFacts, null);
  hit.rpe = [8, 9];
  check('Survey HIT: RPE, effort power, HR and cadence per set', plain(app.buildSurveyText(hit, hitFacts).split('\n')), [
    'HIT · 40 s efforts', 'Set 1: RPE 8 · 345 W · 162 bpm · 96 rpm', 'Set 2: RPE 9 · 338 W · 166 bpm · 93 rpm']);

  const rideFacts = { ...hitFacts, ride: { power: { avg: 212, max: 486 }, hr: { avg: 141, max: 166 }, cad: null } };
  const other = app.defaultSurveyAnswers(null, rideFacts, null);
  check('Survey unspecified: first use ticks RPE and Next time only', Object.keys(other.ticks).filter((k) => other.ticks[k]), ['felt', 'next']);
  Object.assign(other, { rpe: [6, 7], next: 'shorter recoveries' });
  Object.assign(other.ticks, { power: true, hr: true, cad: true, fuel: true });
  check('Survey unspecified: only ticked parts, whole-ride numbers', plain(app.buildSurveyText(other, rideFacts).split('\n')), [
    'Ride', 'Set 1: RPE 6', 'Set 2: RPE 7', 'Power: 212 W (peak 486 W)', 'HR: 141 bpm (max 166 bpm)', 'Next: shorter recoveries']);
  const one = app.defaultSurveyAnswers('HIT', { ...hitFacts, effortSets: hitFacts.effortSets.slice(0, 1) }, null);
  Object.assign(one, { rpe: [9], fuel: 60, next: 'go 10 W up' });
  check('Survey HIT: one set has no "Set 1:" label; carbs come right before Next', app.buildSurveyText(one, { ...hitFacts, effortSets: hitFacts.effortSets.slice(0, 1) }).split('\n'), [
    'HIT · 40 s efforts', 'RPE 9 · 345 W · 162 bpm · 96 rpm', 'Carbs: 60 g', 'Next: go 10 W up']);
  const padFacts = { ...hitFacts, sprintSets: [{ stats: { power: { avg: 936, max: 1080 }, hr: { avg: 160, max: 169 }, cad: { avg: 106, max: 115 } }, sprints: [] }, { stats: { power: { avg: 1007, max: 1051 }, hr: { avg: 99, max: 169 }, cad: { avg: 96, max: 105 } }, sprints: [] }] };
  const pad = app.defaultSurveyAnswers('SIT', padFacts, null);
  pad.rpe = [9, 10];
  const padLines = app.buildSurveyText(pad, padFacts).split('\n').slice(1);
  check('Survey: the set lines read the same without their alignment spaces', plain(padLines), [
    'Set 1: RPE 9 · 936 W (1080) · 160 bpm (169) · 106 rpm (115)',
    'Set 2: RPE 10 · 1007 W (1051) · 99 bpm (169) · 96 rpm (105)']);
  check('Survey: in Strava\'s font every column ends within 0.03 em (about 0.5 px) across sets', misalignEm(padLines[0], padLines[1]) < 0.03, true);
  check('Survey: the same lines without alignment spaces would be far off (more than 0.4 em)', misalignEm(...plain(padLines)) > 0.4, true);
  const hitLines = app.buildSurveyText(hit, hitFacts).split('\n').slice(1);
  let worst = 0;
  let seed = 7;
  const rnd = (lo, hi) => { seed = (seed * 16807) % 2147483647; return lo + (seed % (hi - lo + 1)); };
  for (let k = 0; k < 300; k++) {
    const st = () => { const w = rnd(80, 1400); return { power: { avg: w, max: w + rnd(0, 300) }, hr: { avg: rnd(60, 199), max: rnd(150, 210) }, cad: { avg: rnd(60, 140), max: rnd(90, 180) } }; };
    const f = { ...hitFacts, sprintSets: [{ stats: st(), sprints: [] }, { stats: st(), sprints: [] }, { stats: st(), sprints: [] }] };
    const ans = app.defaultSurveyAnswers('SIT', f, null);
    ans.rpe = [rnd(1, 10), rnd(1, 10), rnd(1, 10)];
    const ls = app.buildSurveyText(ans, f).split('\n').slice(1, 4);
    worst = Math.max(worst, misalignEm(ls[0], ls[1]), misalignEm(ls[0], ls[2]));
  }
  check('Survey: 300 random 3-set SIT texts all line up in Strava\'s font (within 0.045 em, under 1 px)', worst < 0.045, true);
  check('Survey HIT: set lines line up in Strava\'s font', misalignEm(hitLines[0], hitLines[1]) < 0.03, true);
  const kept = app.defaultSurveyAnswers(null, rideFacts, { felt: true, hr: true });
  check('Survey unspecified: remembered ticks are used', Object.keys(kept.ticks).filter((k) => kept.ticks[k]), ['felt', 'hr']);

  state.surveyText = 'SIT\nRPE set 1: 10';
  check('Survey: the saved text is the Strava description', app.stravaDescription(), 'SIT\nRPE set 1: 10');
  state.surveyText = null;
  check('Survey: without a survey Strava gets the ride numbers', app.stravaDescription().split('\n')[0], 'SIT · sprint average (peak)');

  // RPE rise logging: only while riding, only in LIT or unspecified workouts
  state.workoutRunning = true;
  app.logRpeRise();
  check('RPE rise: not logged in a SIT workout', state.rpeRises.length, 0);
  state.parsedBlocks = app.buildBlocksFromText('MAIN SET\n60 min RPE 3', 300);
  app.logRpeRise();
  check('RPE rise: logged in a LIT workout at the latest sample', state.rpeRises, [state.records.length - 1]);
  state.workoutRunning = false;
  app.logRpeRise();
  check('RPE rise: not logged while paused', state.rpeRises.length, 1);
  state.parsedBlocks = []; state.laps = []; state.records = []; state.rpeRises = [];
}

// --- Next bar: pink for the last 15 s before a sprint or anything harder than zone 2 ---
{
  const pink = (b) => app.isAboveZone2({ duration: 300, targetWatts: 200, targetRpe: '', ...b });
  check('Next bar pink: by RPE from 4.5 up', ['2', '3-4', '4', '4-5', '5', '6-7', '8-9'].map((targetRpe) => pink({ targetRpe })), [false, false, false, true, true, true, true]);
  check('Next bar pink: sprints always', pink({ isSprint: true, targetRpe: '10', targetWatts: 840 }), true);
  check('Next bar pink: ERG and no RPE go by watts (from 76% of 300 W FTP)',
    [[true, 225], [true, 228], [false, 225], [false, 228]].map(([isErg, targetWatts]) => pink({ isErg, targetWatts })), [false, true, false, true]);
  check('Next bar pink: a ramp counts when any part is above zone 2',
    [[150, 210], [150, 270], [270, 150]].map(([rampStartWatts, targetWatts]) => pink({ isRamp: true, isErg: true, rampStartWatts, targetWatts })), [false, true, true]);
  const left = state.blockTimeLeft;
  const soon = (sec, b) => { state.blockTimeLeft = sec; return app.isHardNextSoon({ duration: 300, targetWatts: 200, ...b }); };
  check('Next bar pink: only the last 15 s before a hard interval', [300, 16, 15, 1].map((sec) => soon(sec, { targetRpe: '8' })), [false, false, true, true]);
  check('Next bar pink: only the last 15 s before a sprint', [16, 15].map((sec) => soon(sec, { isSprint: true, targetRpe: '10' })), [false, true]);
  check('Next bar pink: never before an easy interval', soon(5, { targetRpe: '2' }), false);
  state.blockTimeLeft = left;
  check('Next bar pink: a free ride is not', pink({ isFree: true, targetRpe: '2', targetWatts: 150 }), false);
}

// --- Zone colours: RPE 3, 4 and 3-4 share Z2 green; RPE 5 is Z3 ---
{
  const blk = { targetRpe: '3', targetWatts: 200 };
  check('Colours: RPE 3, 4 and 3-4 are all Z2', ['3', '4', '3-4'].map((r) => app.rpeNumberColor(blk, r)), ['#34d399', '#34d399', '#34d399']);
  check('Colours: RPE 5 is Z3, 8-9 Z5, sprint purple', [app.rpeNumberColor(blk, '5'), app.rpeNumberColor(blk, '8-9'), app.rpeNumberColor(blk, '10')], ['#fde047', '#f87171', '#c084fc']);
}

// =========================== Overlay hook ===========================
{
  const ov = sandbox.SprintShiftOverlay;
  const KEYS = ['version', 'phase', 'rideView', 'interval', 'target', 'gear', 'power', 'cadence', 'hr', 'ride', 'next', 'rpeRiseAvailable', 'rpeRiseLoggedAt', 'devices'];
  const snap = () => JSON.parse(JSON.stringify(ov.state())); // plain JSON, as the helper reads it
  // A <dialog> stub, so the End question stays open until it is answered (as in Chrome)
  const dialog = () => ({ open: false, showModal() { this.open = true; }, close() { this.open = false; }, classList: { toggle() {}, add() {}, remove() {} }, style: {}, scrollTop: 0 });
  const rideFields = () => JSON.stringify({ records: state.records, laps: state.laps, currentLapRecords: state.currentLapRecords, stops: state.stops, rpeRises: state.rpeRises, blocks: state.parsedBlocks, i: state.currentBlockIndex, left: state.blockTimeLeft, el: state.blockElapsed, gear: state.gear });
  let t = Date.UTC(2026, 11, 19, 8, 0, 0);
  const tick = (n) => { for (let k = 0; k < n; k++) app.workoutSecondTick(t += 1000, false); };
  const loadRide = (text) => {
    state.parsedBlocks = app.buildBlocksFromText(text, 300);
    Object.assign(state, { records: [], laps: [], currentLapRecords: [], stops: [], rpeRises: [], stoppedNow: false, totalDistanceM: 0, totalWorkJ: 0, recordingStartTime: null, currentLapStartMs: null, workoutRunning: false, pauseRecording: false, workoutFinished: false, endPrompt: false, jumpGraceSec: 0, inSprintMode: false, gear: 8, savedRecoveryGear: 8, liveWatts: 200, liveCadence: 90, liveHr: 140, cadenceSeen: true });
    app.jumpToBlock(0);
  };
  const plainKeys = (o) => o && typeof o === 'object' ? Object.keys(o) : o;

  check('Overlay: the hook is on window with version 1', [typeof ov, ov.version, typeof ov.state, typeof ov.run], ['object', 1, 'function', 'function']);
  check('Overlay: the hook cannot be changed by a page script', Object.isFrozen(ov), true);
  check('Overlay: an unknown command does nothing', [ov.run('nope'), ov.run('toString'), ov.run('__proto__')], [false, false, false]);

  // Ready: no workout loaded yet
  state.parsedBlocks = [];
  Object.assign(state, { records: [], workoutRunning: false, workoutFinished: false, endPrompt: false, liveHr: null, liveCadence: 0 });
  let s = snap();
  check('Overlay ready: every field is there', Object.keys(s), KEYS);
  check('Overlay ready, no workout: phase, interval, target, next', [s.phase, s.interval, s.target, s.next, s.hr, s.cadence], ['ready', null, null, null, null, 0]);
  check('Overlay ready: devices all off', s.devices, { trainer: false, click: false, hr: false });
  const bodyClasses = sandbox.document.body.classList;
  check('Overlay ready: rideView is false in the setup view', s.rideView, false);
  bodyClasses.contains = (c) => c === 'ride-mode';
  check('Overlay ready: rideView is true in the ride view', [snap().phase, snap().rideView], ['ready', true]);
  bodyClasses.contains = () => false;

  // Ready with a workout loaded, then riding
  loadRide('MAIN SET\n2 min RPE 3-4\n10 sec sprint\n1 min easy\n2 min at 105% FTP erg');
  s = snap();
  check('Overlay ready, workout loaded: interval 1 of 4 waits at its start', [s.phase, s.interval], ['ready', { index: 0, count: 4, timeLeftSec: 120, elapsedSec: 0, isFree: false }]);
  check('Overlay: the nested fields have their keys', [plainKeys(s.target), plainKeys(s.ride), plainKeys(s.next)],
    [['kind', 'rpe', 'rpeDescription', 'watts'], ['clockSec', 'totalSec'], ['durationSec', 'kind', 'rpe', 'watts', 'description', 'isSprint', 'isHard']]);
  check('Overlay: an RPE range target with the app\'s own wording', [s.target.kind, s.target.rpe, s.target.rpeDescription, s.target.watts],
    ['rpe', '3-4', app.rpeDescription('3-4'), state.parsedBlocks[0].targetWatts]);
  check('Overlay: next is a sprint', [s.next.isSprint, s.next.isHard, s.next.durationSec, s.next.kind], [true, true, 10, 'rpe']);
  ov.run('pauseToggle'); // start, as the Start / Pause button
  check('Overlay: pauseToggle starts the ride', [state.workoutRunning, snap().phase], [true, 'riding']);
  tick(65);
  s = snap();
  check('Overlay riding: interval, ride clock, gear, cadence, hr', [s.interval.timeLeftSec, s.interval.elapsedSec, s.ride.clockSec, s.ride.totalSec, s.gear, s.cadence, s.hr],
    [55, 65, 65, 310, 8, 90, 140]);
  check('Overlay riding: power is the 3 s average (a number)', typeof s.power, 'number');

  // Stopped pedalling: the interval timer waits
  state.liveCadence = 0;
  tick(3);
  s = snap();
  check('Overlay stopped: phase, interval timer waits, ride clock runs', [s.phase, s.interval.timeLeftSec, s.ride.clockSec, s.cadence], ['stopped', 55, 68, 0]);
  state.liveCadence = 90;
  tick(1);
  check('Overlay: pedalling again is riding', snap().phase, 'riding');

  // Paused
  ov.run('pauseToggle');
  s = snap();
  check('Overlay paused: pauseToggle pauses as the button does', [s.phase, state.workoutRunning, state.pauseRecording], ['paused', false, true]);
  ov.run('pauseToggle');
  check('Overlay: pauseToggle resumes', snap().phase, 'riding');

  // Sprint next, ERG, last interval
  tick(53); // 66 s done: 65 before the stop, 1 after it
  s = snap();
  check('Overlay: the sprint is the next interval for the last seconds', [s.interval.index, s.interval.timeLeftSec, s.next.isSprint], [0, 1, true]);
  tick(1 + 10 + 60);
  s = snap();
  check('Overlay ERG: last interval, target in watts, no RPE', [s.interval.index, s.target.kind, s.target.rpe, s.target.rpeDescription, s.target.watts, s.next],
    [3, 'erg', null, '', 315, null]);

  // Commands have the same effect as the app's own buttons
  {
    const before = state.gear;
    check('Overlay: gearUp / gearDown return true', [ov.run('gearUp'), ov.run('gearUp'), ov.run('gearDown')], [true, true, true]);
    const viaHook = state.gear;
    state.gear = before; app.shiftGear(1); app.shiftGear(1); app.shiftGear(-1);
    check('Overlay: gearUp / gearDown shift as shiftGear does', viaHook, state.gear);
    state.parsedBlocks.length && app.jumpToBlock(2); // a gear interval
    ov.run('sprintToggle');
    const sprintViaHook = [state.inSprintMode, state.gear];
    app.toggleSprintMode(); app.toggleSprintMode();
    check('Overlay: sprintToggle switches as the Sprint button does', [state.inSprintMode, state.gear], sprintViaHook);
    app.toggleSprintMode();
    check('Overlay: sprintToggle back to the recovery gear', state.inSprintMode, false);
  }

  // RPE rise: LIT only, and the latest press's record index
  check('Overlay: RPE rise not offered in a sprint workout', [snap().rpeRiseAvailable, ov.run('rpeRise'), state.rpeRises.length], [false, false, 0]);
  loadRide('MAIN SET\n60 min RPE 3');
  ov.run('pauseToggle');
  tick(30);
  s = snap();
  check('Overlay LIT: RPE rise offered, none logged yet', [s.rpeRiseAvailable, s.rpeRiseLoggedAt], [true, null]);
  check('Overlay: rpeRise logs as the R button does', [ov.run('rpeRise'), state.rpeRises, snap().rpeRiseLoggedAt], [true, [29], 29]);
  tick(5); ov.run('rpeRise');
  check('Overlay: rpeRiseLoggedAt is the latest press', snap().rpeRiseLoggedAt, 34);
  ov.run('pauseToggle');
  check('Overlay: rpeRise does nothing while paused', [ov.run('rpeRise'), state.rpeRises.length], [false, 2]);

  // Devices
  app.setLinkUi(app.links.hr, 'connected');
  app.setLinkUi(app.links.click, 'reconnecting');
  check('Overlay devices: connected, reconnecting (not connected)', snap().devices, { trainer: false, click: false, hr: true });
  app.setLinkUi(app.links.hr, 'disconnected');
  state.demoTimerId = 1; // the demo trainer sends power and HR
  check('Overlay devices: the demo trainer counts as trainer and HR', snap().devices, { trainer: true, click: false, hr: true });
  app.setLinkUi(app.links.hr, 'disconnected');
  state.demoTimerId = null;
  check('Overlay devices: all lost', snap().devices, { trainer: false, click: false, hr: false });

  // End from the bar, with the app's End dialog: pause, save, ask; Cancel changes nothing
  testEls.confirmDialog = dialog();
  loadRide('MAIN SET\n5 min RPE 3\n5 min RPE 4');
  ov.run('pauseToggle');
  tick(90);
  sandbox.localStorage.removeItem('sprintshift.session.v1');
  const recsBefore = state.records.length;
  check('Overlay end: runs while riding', ov.run('end'), true);
  const saved = JSON.parse(sandbox.localStorage.getItem('sprintshift.session.v1') || 'null');
  check('Overlay end: the ride is paused (the break goes on being recorded) and saved with every record',
    [state.workoutRunning, state.pauseRecording, state.workoutFinished, state.records.length, saved && saved.records.length], [false, true, false, recsBefore, recsBefore]);
  check('Overlay end: the app\'s own End dialog is open', [testEls.confirmDialog.open, snap().phase], [true, 'endQuestion']);
  check('Overlay end: pauseToggle waits for the dialog', [ov.run('pauseToggle'), state.workoutRunning], [false, false]);
  check('Overlay end: a second end leaves the open dialog as it is', [ov.run('end'), testEls.confirmDialog.open], [true, true]);
  const kept = rideFields();
  app.closeConfirm(false); // Cancel
  check('Overlay end, Cancel: nothing changed, the ride stays paused', [rideFields() === kept, testEls.confirmDialog.open, snap().phase, state.workoutFinished], [true, false, 'paused', false]);
  for (let k = 0; k < 4; k++) app.pausedSecondTick(t += 1000); // the break is recorded while paused
  ov.run('pauseToggle');
  tick(10);
  check('Overlay end, Cancel: Resume continues the ride with nothing lost', [state.workoutRunning, state.records.length, state.blockElapsed], [true, recsBefore + 4 + 10, 100]);

  // End, then End ride in the dialog: the ride finishes as usual
  ov.run('end');
  app.closeConfirm(true); // End ride -> the survey first
  app.closeConfirm(true); // survey skipped through -> finish
  s = snap();
  check('Overlay end, End ride: the ride is finished with every record', [s.phase, state.workoutFinished, state.records.length], ['finished', true, recsBefore + 14]);
  check('Overlay finished: end and pauseToggle do nothing', [ov.run('end'), ov.run('pauseToggle'), state.workoutFinished], [false, false, true]);

  // Plan done: "Ride complete" question; keepRiding as its Continue button; end re-asks it
  loadRide('1 min easy');
  ov.run('pauseToggle');
  tick(60);
  check('Overlay plan done: phase and the question is open', [snap().phase, state.endPrompt, testEls.confirmDialog.open], ['planDone', true, true]);
  check('Overlay plan done: pauseToggle waits for the question', ov.run('pauseToggle'), false);
  check('Overlay plan done: end leaves the question open', [ov.run('end'), testEls.confirmDialog.open, state.endPrompt], [true, true, true]);
  check('Overlay plan done: keepRiding starts the free ride and closes the question', [ov.run('keepRiding'), testEls.confirmDialog.open, state.endPrompt, state.parsedBlocks.length, state.parsedBlocks[1].isFree, snap().phase],
    [true, false, false, 2, true, 'riding']);
  s = snap();
  check('Overlay free ride: last interval, open ended', [s.interval.isFree, s.next], [true, null]);
  check('Overlay: keepRiding outside plan done does nothing', [ov.run('keepRiding'), state.parsedBlocks.length], [false, 2]);
  state.endPrompt = true; testEls.confirmDialog.open = false; // plan done answered elsewhere (no dialog open)
  check('Overlay plan done, no dialog: keepRiding still keeps riding', [ov.run('keepRiding'), state.endPrompt, state.parsedBlocks.length], [true, false, 3]);

  // End before anything was recorded does nothing
  loadRide('5 min easy');
  check('Overlay end: nothing recorded, nothing to end', [ov.run('end'), testEls.confirmDialog.open], [false, false]);

  delete testEls.confirmDialog;
  sandbox.localStorage.removeItem('sprintshift.session.v1');
  Object.assign(state, { workoutRunning: false, pauseRecording: false, workoutFinished: false, endPrompt: false, records: [], laps: [], currentLapRecords: [], rpeRises: [], parsedBlocks: [], recordingStartTime: null, liveHr: null, liveCadence: 0, liveWatts: 0 });
}

console.log(`\n${passes} passed, ${failures} failed`);
process.exit(failures ? 1 : 0);
