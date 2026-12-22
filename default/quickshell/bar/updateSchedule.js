.pragma library

// When the bar asks hyprsimple-update --check again, kept free of QML so
// test/update-check-retry-test.sh can run it under node.
//
// A check that could not reach origin, most often a network that is not up yet
// at login, is tried again soon and then less and less often, until one gets an
// answer. Without this a boot whose Wi-Fi took longer than a minute showed no
// update for six hours. Each check is one ls-remote that fails at the name
// lookup when offline, so the retries cost next to nothing.

const HOURS = 60 * 60 * 1000
const MINUTES = 60 * 1000

// After the first failure, the second, the third, and every one after.
const RETRY_MINUTES = [2, 5, 10, 30]

// How long to wait before the next check, given how many checks in a row
// failed. 0 means the last one got an answer.
function nextCheckMs(failures) {
    if (!(failures > 0)) return 6 * HOURS
    return RETRY_MINUTES[Math.min(failures, RETRY_MINUTES.length) - 1] * MINUTES
}
